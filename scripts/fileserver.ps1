param(
    [int]$Port = 8090,
    [string]$RootDir = (Split-Path -Parent $PSScriptRoot)
)

$ErrorActionPreference = "Stop"

$AppsDir = Join-Path $RootDir "apps"
$ScriptsDir = Join-Path $RootDir "scripts"
$LogsDir = Join-Path $RootDir "logs"
if (-not (Test-Path -LiteralPath $LogsDir)) { New-Item -ItemType Directory -Path $LogsDir | Out-Null }
$LogFile = Join-Path $LogsDir "fileserver.log"

function Write-ServerLog {
    param(
        [string]$Message,
        [string]$Level = "INFO"
    )
    $ts = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $line = "[$ts] [$Level] $Message"
    Add-Content -LiteralPath $LogFile -Value $line -Encoding UTF8 -ErrorAction SilentlyContinue
}

Write-ServerLog "=== File server starting on 127.0.0.1:$Port (RootDir: $RootDir) ==="
try {
    $Listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, $Port)
    $Listener.Start()
    Write-ServerLog "Listening on 127.0.0.1:$Port"
}
catch {
    Write-ServerLog "Failed to start TcpListener on port ${Port}: $($_.Exception.Message)" "ERROR"
    throw
}

function Send-Response {
    param(
        [System.Net.Sockets.NetworkStream]$Stream,
        [int]$StatusCode,
        [string]$StatusText,
        [string]$ContentType,
        [byte[]]$BodyBytes
    )
    $header = "HTTP/1.1 $StatusCode $StatusText`r`n" +
              "Content-Type: $ContentType`r`n" +
              "Content-Length: $($BodyBytes.Length)`r`n" +
              "Connection: close`r`n`r`n"
    $headerBytes = [System.Text.Encoding]::ASCII.GetBytes($header)
    $Stream.Write($headerBytes, 0, $headerBytes.Length)
    if ($BodyBytes.Length -gt 0) {
        $Stream.Write($BodyBytes, 0, $BodyBytes.Length)
    }
}

function Send-FileStream {
    param(
        [System.Net.Sockets.NetworkStream]$Stream,
        [string]$FilePath
    )
    $fileInfo = Get-Item -LiteralPath $FilePath
    $header = "HTTP/1.1 200 OK`r`n" +
              "Content-Type: application/octet-stream`r`n" +
              "Content-Length: $($fileInfo.Length)`r`n" +
              "Connection: close`r`n`r`n"
    $headerBytes = [System.Text.Encoding]::ASCII.GetBytes($header)
    $Stream.Write($headerBytes, 0, $headerBytes.Length)

    $buffer = New-Object byte[] 65536
    $fs = [System.IO.File]::OpenRead($FilePath)
    try {
        while (($read = $fs.Read($buffer, 0, $buffer.Length)) -gt 0) {
            $Stream.Write($buffer, 0, $read)
        }
    }
    finally {
        $fs.Dispose()
    }
}

try {
    while ($true) {
        $client = $Listener.AcceptTcpClient()
        try {
            $stream = $client.GetStream()
            $reader = New-Object System.IO.StreamReader($stream, [System.Text.Encoding]::ASCII, $false, 1024, $true)
            $requestLine = $reader.ReadLine()
            if ([string]::IsNullOrWhiteSpace($requestLine)) {
                continue
            }
            # Drain remaining headers
            while ($true) {
                $line = $reader.ReadLine()
                if ([string]::IsNullOrEmpty($line)) { break }
            }

            $parts = $requestLine.Split(' ')
            if ($parts.Length -lt 2) { continue }
            $rawPath = $parts[1].Split('?')[0]
            $decodedPath = [System.Uri]::UnescapeDataString($rawPath)
            Write-ServerLog "Request: $requestLine"

            if ($decodedPath -eq "/provision.sh" -or $decodedPath -eq "/provision-minimal.sh" -or $decodedPath -eq "/appbox-run.sh" -or $decodedPath -eq "/appbox-apps-gui.sh") {
                $scriptName = switch ($decodedPath) {
                    "/provision.sh"         { "alpine-provision.sh" }
                    "/provision-minimal.sh" { "alpine-provision-minimal.sh" }
                    default                 { $decodedPath.TrimStart('/') }
                }
                $scriptPath = Join-Path $ScriptsDir $scriptName
                if (Test-Path -LiteralPath $scriptPath) {
                    # Normalize CRLF to LF so Alpine sh executes cleanly
                    $text = [System.IO.File]::ReadAllText($scriptPath) -replace "`r`n", "`n"
                    $bytes = [System.Text.Encoding]::UTF8.GetBytes($text)
                    Send-Response -Stream $stream -StatusCode 200 -StatusText "OK" -ContentType "text/plain; charset=utf-8" -BodyBytes $bytes
                    Write-ServerLog "200 OK -> $scriptName ($($bytes.Length) bytes)"
                } else {
                    $bytes = [System.Text.Encoding]::UTF8.GetBytes("Not found")
                    Send-Response -Stream $stream -StatusCode 404 -StatusText "Not Found" -ContentType "text/plain" -BodyBytes $bytes
                    Write-ServerLog "404 Not Found -> $scriptName" "WARN"
                }
            }
            elseif ($decodedPath -eq "/apps" -or $decodedPath -eq "/apps/") {
                if (Test-Path -LiteralPath $AppsDir) {
                    $files = Get-ChildItem -LiteralPath $AppsDir -File |
                             Where-Object { $_.Name -ne "PUT_APPIMAGES_HERE.txt" } |
                             Select-Object -ExpandProperty Name
                    $listing = ($files -join "`n")
                    if ($listing.Length -gt 0) { $listing += "`n" }
                    $bytes = [System.Text.Encoding]::UTF8.GetBytes($listing)
                    Send-Response -Stream $stream -StatusCode 200 -StatusText "OK" -ContentType "text/plain; charset=utf-8" -BodyBytes $bytes
                    Write-ServerLog "200 OK -> /apps/ ($(@($files).Count) files)"
                } else {
                    Send-Response -Stream $stream -StatusCode 200 -StatusText "OK" -ContentType "text/plain" -BodyBytes @()
                    Write-ServerLog "200 OK -> /apps/ (apps dir missing)" "WARN"
                }
            }
            elseif ($decodedPath.StartsWith("/apps/")) {
                $fileName = $decodedPath.Substring(6)
                # Prevent path traversal
                if ($fileName.Contains("..") -or $fileName.Contains("/") -or $fileName.Contains("\")) {
                    $bytes = [System.Text.Encoding]::UTF8.GetBytes("Forbidden")
                    Send-Response -Stream $stream -StatusCode 403 -StatusText "Forbidden" -ContentType "text/plain" -BodyBytes $bytes
                    Write-ServerLog "403 Forbidden -> $decodedPath" "WARN"
                } else {
                    $target = Join-Path $AppsDir $fileName
                    if (Test-Path -LiteralPath $target -PathType Leaf) {
                        Send-FileStream -Stream $stream -FilePath $target
                        Write-ServerLog "200 OK -> /apps/$fileName"
                    } else {
                        $bytes = [System.Text.Encoding]::UTF8.GetBytes("Not found")
                        Send-Response -Stream $stream -StatusCode 404 -StatusText "Not Found" -ContentType "text/plain" -BodyBytes $bytes
                        Write-ServerLog "404 Not Found -> /apps/$fileName" "WARN"
                    }
                }
            }
            else {
                $bytes = [System.Text.Encoding]::UTF8.GetBytes("AppBox Host Share Active")
                Send-Response -Stream $stream -StatusCode 200 -StatusText "OK" -ContentType "text/plain" -BodyBytes $bytes
                Write-ServerLog "200 OK -> $decodedPath"
            }
        }
        catch {
            Write-ServerLog "Connection error: $($_.Exception.Message)" "ERROR"
        }
        finally {
            $client.Close()
        }
    }
}
finally {
    Write-ServerLog "File server stopping."
    if ($Listener) { $Listener.Stop() }
}

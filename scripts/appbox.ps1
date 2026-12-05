param(
    [ValidateSet("setup", "install", "start", "ssh")]
    [string]$Action = "start"
)

$ErrorActionPreference = "Stop"

$RootDir = Split-Path -Parent $PSScriptRoot
$QemuDir = Join-Path $RootDir "qemu"
$IsoDir = Join-Path $RootDir "iso"
$DiskDir = Join-Path $RootDir "disk"
$AppsDir = Join-Path $RootDir "apps"
$LogsDir = Join-Path $RootDir "logs"
$ConfigPath = Join-Path $RootDir "config.ini"

if (-not (Test-Path -LiteralPath $LogsDir)) { New-Item -ItemType Directory -Path $LogsDir | Out-Null }
$AppLog = Join-Path $LogsDir "appbox.log"
$QemuOutLog = Join-Path $LogsDir "qemu-stdout.log"
$QemuErrLog = Join-Path $LogsDir "qemu-stderr.log"

$QemuExe = Join-Path $QemuDir "qemu-system-x86_64.exe"
$QemuImg = Join-Path $QemuDir "qemu-img.exe"
$DiskPath = Join-Path $DiskDir "appbox.qcow2"

function Write-Log {
    param(
        [string]$Message,
        [ValidateSet("INFO", "OK", "WARN", "ERROR")]
        [string]$Level = "INFO",
        [switch]$NoConsole
    )
    $ts = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $line = "[$ts] [$Level] $Message"
    Add-Content -LiteralPath $AppLog -Value $line -Encoding UTF8 -ErrorAction SilentlyContinue
    if (-not $NoConsole) {
        $color = switch ($Level) {
            "OK"    { "Green" }
            "WARN"  { "Yellow" }
            "ERROR" { "Red" }
            default { "Cyan" }
        }
        Write-Host "[$Level] $Message" -ForegroundColor $color
    }
}

Write-Log "==========================================" -NoConsole
Write-Log "Session started (Action=$Action, PS=$($PSVersionTable.PSVersion), OS=$([Environment]::OSVersion.VersionString))" -NoConsole

function Read-Config {
    $cfg = @{
        Memory     = "4096M"
        Cores      = "4"
        DiskSize   = "20G"
        Accel      = "auto"
        Display    = "sdl"
        Fullscreen = "true"
        Vga        = "virtio"
        SshPort    = "2222"
        SharePort  = "8090"
    }
    if (Test-Path -LiteralPath $ConfigPath) {
        foreach ($line in Get-Content -LiteralPath $ConfigPath) {
            $trimmed = $line.Trim()
            if ($trimmed -eq "" -or $trimmed.StartsWith("#") -or $trimmed.StartsWith("[")) { continue }
            $kv = $trimmed -split "=", 2
            if ($kv.Count -eq 2) {
                $key = $kv[0].Trim()
                $val = $kv[1].Trim()
                if ($cfg.ContainsKey($key) -and $val -ne "") {
                    $cfg[$key] = $val
                }
            }
        }
    }
    $summary = ($cfg.GetEnumerator() | Sort-Object Name | ForEach-Object { "$($_.Name)=$($_.Value)" }) -join ", "
    Write-Log "Loaded config: $summary" -NoConsole
    return $cfg
}

function Ensure-QemuPresent {
    if (-not (Test-Path -LiteralPath $QemuExe) -or -not (Test-Path -LiteralPath $QemuImg)) {
        Write-Log "Portable QEMU not found in: $QemuDir" "ERROR"
        Write-Host "Please download QEMU from https://qemu.weilnetz.de/w64/" -ForegroundColor Yellow
        Write-Host "Extract the setup .exe (e.g. with 7-Zip) into: $QemuDir" -ForegroundColor Yellow
        Write-Host "Make sure qemu-system-x86_64.exe and qemu-img.exe are directly inside $QemuDir" -ForegroundColor Yellow
        exit 1
    }
    Write-Log "Verified QEMU binaries in $QemuDir" -NoConsole
}

function Add-QemuToUserPath {
    $userPath = [Environment]::GetEnvironmentVariable("Path", "User")
    if ($null -eq $userPath) { $userPath = "" }
    $entries = $userPath -split ";" | Where-Object { $_ -ne "" }
    $already = $entries | Where-Object { $_.TrimEnd("\") -ieq $QemuDir.TrimEnd("\") }
    if (-not $already) {
        $newPath = if ($userPath -eq "") { $QemuDir } else { "$($userPath.TrimEnd(';'));$QemuDir" }
        [Environment]::SetEnvironmentVariable("Path", $newPath, "User")
        Write-Log "Added portable QEMU to User PATH: $QemuDir" "OK"
    } else {
        Write-Log "Portable QEMU is already in User PATH." "OK"
    }
    if (-not ($env:Path -split ";" | Where-Object { $_.TrimEnd("\") -ieq $QemuDir.TrimEnd("\") })) {
        $env:Path = "$QemuDir;$env:Path"
    }
}

function Find-AlpineIso {
    if (-not (Test-Path -LiteralPath $IsoDir)) { return $null }
    $isos = Get-ChildItem -LiteralPath $IsoDir -Filter "*.iso" -File | Sort-Object Name -Descending
    if ($isos.Count -gt 0) { return $isos[0].FullName }
    return $null
}

function Test-QemuAccel {
    param([string]$AccelName)
    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $QemuExe
        $psi.Arguments = "-accel $AccelName -display none -m 64 -nodefaults -nographic -serial none -monitor none"
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        $psi.RedirectStandardError = $true
        $psi.RedirectStandardOutput = $true
        $proc = [System.Diagnostics.Process]::Start($psi)
        $exited = $proc.WaitForExit(700)
        if (-not $exited) {
            $proc.Kill()
            Write-Log "Accelerator probe '$AccelName': SUCCEEDED" -NoConsole
            return $true
        }
        $stderr = $proc.StandardError.ReadToEnd().Trim()
        Write-Log "Accelerator probe '$AccelName' exited ($($proc.ExitCode)): $stderr" -NoConsole
        return ($proc.ExitCode -eq 0)
    }
    catch {
        Write-Log "Accelerator probe '$AccelName' threw exception: $($_.Exception.Message)" "WARN" -NoConsole
        return $false
    }
}

function Resolve-Accel {
    param([string]$Configured)
    if ($Configured -ne "auto") {
        Write-Log "Using configured accelerator: $Configured"
        return $Configured
    }
    Write-Log "Detecting fastest CPU accelerator..."
    if (Test-QemuAccel "whpx") {
        Write-Log "Using WHPX (Windows Hypervisor Platform) acceleration." "OK"
        return "whpx,kernel-irqchip=off"
    }
    if (Test-QemuAccel "hax") {
        Write-Log "Using HAXM acceleration." "OK"
        return "hax"
    }
    Write-Log "Hardware virtualization unavailable; using multi-threaded TCG (512MB JIT cache)." "WARN"
    Write-Host "    [TIP] For 10x+ faster speed, enable 'Windows Hypervisor Platform' in Windows Features." -ForegroundColor Yellow
    return "tcg,thread=multi,tb-size=512"
}

try {
    $cfg = Read-Config

    if ($Action -eq "setup") {
        Write-Host "=== AppBox Setup ===" -ForegroundColor Cyan
        Ensure-QemuPresent
        Add-QemuToUserPath

        if (-not (Test-Path -LiteralPath $DiskDir)) { New-Item -ItemType Directory -Path $DiskDir | Out-Null }
        if (-not (Test-Path -LiteralPath $AppsDir)) { New-Item -ItemType Directory -Path $AppsDir | Out-Null }
        if (-not (Test-Path -LiteralPath $IsoDir))  { New-Item -ItemType Directory -Path $IsoDir  | Out-Null }

        if (-not (Test-Path -LiteralPath $DiskPath)) {
            Write-Log "Creating persistent virtual disk ($($cfg.DiskSize) dynamic qcow2)..."
            $imgOut = & $QemuImg create -f qcow2 $DiskPath $cfg.DiskSize 2>&1
            Write-Log "qemu-img output: $($imgOut -join ' | ')" -NoConsole
            if ($LASTEXITCODE -ne 0) {
                Write-Log "Failed to create virtual disk (exit code $LASTEXITCODE)." "ERROR"
                exit 1
            }
            Write-Log "Created virtual disk: $DiskPath" "OK"
        } else {
            Write-Log "Virtual disk already exists: $DiskPath" "OK"
        }

        $iso = Find-AlpineIso
        if ($iso) {
            Write-Log "Found Alpine ISO: $iso" "OK"
        } else {
            Write-Log "No .iso file found in $IsoDir yet." "WARN"
            Write-Host "    Place your Alpine Linux x86_64 ISO in $IsoDir before running Install." -ForegroundColor Yellow
        }

        Write-Host ""
        Write-Host "Setup complete! Logs saved to: $AppLog" -ForegroundColor Green
        Write-Host "Next steps:" -ForegroundColor Green
        Write-Host "  1. Run AppBox.bat -> option 2 (Install Alpine Linux) on first use."
        Write-Host "  2. Once installed, run start.bat (or AppBox.bat -> option 3) anytime."
        exit 0
    }

    if ($Action -eq "ssh") {
        $sshExe = Get-Command ssh.exe -ErrorAction SilentlyContinue
        if (-not $sshExe) {
            Write-Log "ssh.exe not found on Windows PATH." "ERROR"
            exit 1
        }
        Write-Log "Connecting via SSH to appbox@localhost:$($cfg.SshPort) (default password: appbox)..." "OK"
        & $sshExe.Source -p $cfg.SshPort appbox@localhost
        exit $LASTEXITCODE
    }

    # Start or Install
    Ensure-QemuPresent

    if (-not (Test-Path -LiteralPath $DiskPath)) {
        Write-Log "Virtual disk not found. Running setup first..." "WARN"
        & $PSCommandPath -Action setup
        if ($LASTEXITCODE -ne 0) { exit 1 }
    }

    $isoPath = $null
    if ($Action -eq "install") {
        $isoPath = Find-AlpineIso
        if (-not $isoPath) {
            Write-Log "No .iso file found in $IsoDir." "ERROR"
            Write-Host "Download Alpine Linux (Standard x86_64) from https://alpinelinux.org/downloads/ and place it in $IsoDir." -ForegroundColor Yellow
            exit 1
        }
        Write-Log "Using Alpine ISO: $isoPath"
    }

    $accelArg = Resolve-Accel -Configured $cfg.Accel
    $cpuArg = if ($accelArg.StartsWith("whpx")) { "max,-invtsc" } else { "max" }

    # Start local host file server (127.0.0.1 only, no admin/firewall prompt)
    $serverScript = Join-Path $PSScriptRoot "fileserver.ps1"
    $serverProc = Start-Process -FilePath "powershell.exe" `
        -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$serverScript`" -Port $($cfg.SharePort) -RootDir `"$RootDir`"" `
        -PassThru -WindowStyle Hidden

    Write-Log "Host file share started (PID=$($serverProc.Id)) on 127.0.0.1:$($cfg.SharePort) (Guest: http://10.0.2.2:$($cfg.SharePort))"

    $vgaArgs = if ($cfg.Vga -eq "virtio") { @("-device", "virtio-vga,xres=1280,yres=720") } else { @("-vga", $cfg.Vga) }
    $displayArg = "$($cfg.Display),show-cursor=on"
    if ($cfg.Fullscreen -eq "true" -or $cfg.Fullscreen -eq "1") {
        $displayArg += ",full-screen=on"
    }

    $qemuArgs = @(
        "-name", "AppBox",
        "-machine", "q35",
        "-accel", $accelArg,
        "-cpu", $cpuArg,
        "-m", $cfg.Memory,
        "-smp", $cfg.Cores,
        "-rtc", "base=utc,clock=host",
        "-drive", "file=`"$DiskPath`",if=virtio,cache=writeback,aio=threads,discard=unmap",
        "-display", $displayArg,
        "-usb",
        "-device", "usb-tablet",
        "-device", "virtio-balloon-pci",
        "-netdev", "user,id=net0,hostfwd=tcp::$($cfg.SshPort)-:22",
        "-device", "virtio-net-pci,netdev=net0",
        "-audiodev", "dsound,id=snd0",
        "-device", "ich9-intel-hda",
        "-device", "hda-duplex,audiodev=snd0"
    ) + $vgaArgs

    if ($Action -eq "install" -and $isoPath) {
        $qemuArgs += @("-cdrom", "`"$isoPath`"", "-boot", "d")
        Write-Host ""
        Write-Host "=== Installing Alpine Linux ===" -ForegroundColor Green
        Write-Host "Inside the Alpine terminal:"
        Write-Host "  1. Log in as 'root' (no password)."
        Write-Host "  2. Run: setup-alpine   (choose 'vda' as disk and 'sys' mode when asked)"
        Write-Host "  3. After install finishes, run: poweroff"
        Write-Host "  4. Next, start AppBox normally (start.bat), log in, and run one of:"
        Write-Host "     Full XFCE4 Desktop:  wget -O - http://10.0.2.2:$($cfg.SharePort)/provision.sh | sh" -ForegroundColor Yellow
        Write-Host "     Minimal GUI + SSH:   wget -O - http://10.0.2.2:$($cfg.SharePort)/provision-minimal.sh | sh" -ForegroundColor Yellow
        Write-Host ""
    } else {
        $qemuArgs += @("-boot", "c")
        Write-Log "Starting AppBox..." "OK"
        Write-Host "    Tip (first boot only) - run one of these inside Alpine:" -ForegroundColor Cyan
        Write-Host "      Full XFCE4 Desktop: wget -O - http://10.0.2.2:$($cfg.SharePort)/provision.sh | sh" -ForegroundColor Yellow
        Write-Host "      Minimal GUI + SSH:  wget -O - http://10.0.2.2:$($cfg.SharePort)/provision-minimal.sh | sh" -ForegroundColor Yellow
    }

    Write-Log "Launching QEMU: $QemuExe $($qemuArgs -join ' ')" -NoConsole
    Write-Log "QEMU stdout/stderr logs: $QemuOutLog | $QemuErrLog" -NoConsole

    try {
        $proc = Start-Process -FilePath $QemuExe `
            -ArgumentList $qemuArgs `
            -RedirectStandardOutput $QemuOutLog `
            -RedirectStandardError $QemuErrLog `
            -Wait -PassThru

        Write-Log "QEMU exited with code: $($proc.ExitCode)" -NoConsole
        if ($proc.ExitCode -ne 0) {
            Write-Log "QEMU exited with non-zero code ($($proc.ExitCode)). Check $QemuErrLog for details." "ERROR"
            if (Test-Path -LiteralPath $QemuErrLog) {
                $errTail = Get-Content -LiteralPath $QemuErrLog -Tail 15 -ErrorAction SilentlyContinue
                if ($errTail) {
                    Write-Host "--- QEMU Error Output ---" -ForegroundColor Red
                    $errTail | ForEach-Object { Write-Host $_ -ForegroundColor Red }
                }
            }
            exit $proc.ExitCode
        }
    }
    finally {
        if ($serverProc -and -not $serverProc.HasExited) {
            Stop-Process -Id $serverProc.Id -Force -ErrorAction SilentlyContinue
            Write-Log "Stopped host file share (PID=$($serverProc.Id))." -NoConsole
        }
    }
}
catch {
    Write-Log "Unhandled exception: $($_.Exception.ToString())" "ERROR"
    Write-Host "See log file for details: $AppLog" -ForegroundColor Yellow
    exit 1
}

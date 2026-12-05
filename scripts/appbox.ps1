param(
    [ValidateSet("setup", "install", "start")]
    [string]$Action = "start"
)

$ErrorActionPreference = "Stop"

$RootDir = Split-Path -Parent $PSScriptRoot
$QemuDir = Join-Path $RootDir "qemu"
$IsoDir = Join-Path $RootDir "iso"
$DiskDir = Join-Path $RootDir "disk"
$AppsDir = Join-Path $RootDir "apps"
$ConfigPath = Join-Path $RootDir "config.ini"

$QemuExe = Join-Path $QemuDir "qemu-system-x86_64.exe"
$QemuImg = Join-Path $QemuDir "qemu-img.exe"
$DiskPath = Join-Path $DiskDir "appbox.qcow2"

function Read-Config {
    $cfg = @{
        Memory    = "4096M"
        Cores     = "4"
        DiskSize  = "20G"
        Accel     = "auto"
        Display   = "gtk"
        Vga       = "virtio"
        SshPort   = "2222"
        SharePort = "8090"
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
    return $cfg
}

function Ensure-QemuPresent {
    if (-not (Test-Path -LiteralPath $QemuExe) -or -not (Test-Path -LiteralPath $QemuImg)) {
        Write-Host ""
        Write-Host "[ERROR] Portable QEMU not found in: $QemuDir" -ForegroundColor Red
        Write-Host "Please download QEMU from https://qemu.weilnetz.de/w64/" -ForegroundColor Yellow
        Write-Host "Extract the setup .exe (e.g. with 7-Zip) into: $QemuDir" -ForegroundColor Yellow
        Write-Host "Make sure qemu-system-x86_64.exe and qemu-img.exe are directly inside $QemuDir" -ForegroundColor Yellow
        exit 1
    }
}

function Add-QemuToUserPath {
    $userPath = [Environment]::GetEnvironmentVariable("Path", "User")
    if ($null -eq $userPath) { $userPath = "" }
    $entries = $userPath -split ";" | Where-Object { $_ -ne "" }
    $already = $entries | Where-Object { $_.TrimEnd("\") -ieq $QemuDir.TrimEnd("\") }
    if (-not $already) {
        $newPath = if ($userPath -eq "") { $QemuDir } else { "$($userPath.TrimEnd(';'));$QemuDir" }
        [Environment]::SetEnvironmentVariable("Path", $newPath, "User")
        Write-Host "[OK] Added portable QEMU to User PATH: $QemuDir" -ForegroundColor Green
    } else {
        Write-Host "[OK] Portable QEMU is already in User PATH." -ForegroundColor Green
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
        # If accelerator fails, QEMU exits almost immediately with an error.
        # If it stays alive for 700ms, the accelerator initialized successfully.
        $exited = $proc.WaitForExit(700)
        if (-not $exited) {
            $proc.Kill()
            return $true
        }
        return ($proc.ExitCode -eq 0)
    }
    catch {
        return $false
    }
}

function Resolve-Accel {
    param([string]$Configured)
    if ($Configured -ne "auto") {
        return $Configured
    }
    Write-Host "[*] Detecting fastest CPU accelerator..." -ForegroundColor Cyan
    if (Test-QemuAccel "whpx") {
        Write-Host "[OK] Using WHPX (Windows Hypervisor Platform) acceleration." -ForegroundColor Green
        return "whpx,kernel-irqchip=off"
    }
    if (Test-QemuAccel "hax") {
        Write-Host "[OK] Using HAXM acceleration." -ForegroundColor Green
        return "hax"
    }
    Write-Host "[!] Hardware virtualization unavailable; using multi-threaded TCG." -ForegroundColor Yellow
    return "tcg,thread=multi"
}

$cfg = Read-Config

if ($Action -eq "setup") {
    Write-Host "=== AppBox Setup ===" -ForegroundColor Cyan
    Ensure-QemuPresent
    Add-QemuToUserPath

    if (-not (Test-Path -LiteralPath $DiskDir)) { New-Item -ItemType Directory -Path $DiskDir | Out-Null }
    if (-not (Test-Path -LiteralPath $AppsDir)) { New-Item -ItemType Directory -Path $AppsDir | Out-Null }
    if (-not (Test-Path -LiteralPath $IsoDir))  { New-Item -ItemType Directory -Path $IsoDir  | Out-Null }

    if (-not (Test-Path -LiteralPath $DiskPath)) {
        Write-Host "[*] Creating persistent virtual disk ($($cfg.DiskSize) dynamic qcow2)..." -ForegroundColor Cyan
        & $QemuImg create -f qcow2 $DiskPath $cfg.DiskSize
        if ($LASTEXITCODE -ne 0) {
            Write-Host "[ERROR] Failed to create virtual disk." -ForegroundColor Red
            exit 1
        }
        Write-Host "[OK] Created virtual disk: $DiskPath" -ForegroundColor Green
    } else {
        Write-Host "[OK] Virtual disk already exists: $DiskPath" -ForegroundColor Green
    }

    $iso = Find-AlpineIso
    if ($iso) {
        Write-Host "[OK] Found Alpine ISO: $iso" -ForegroundColor Green
    } else {
        Write-Host "[!] No .iso file found in $IsoDir yet." -ForegroundColor Yellow
        Write-Host "    Place your Alpine Linux x86_64 ISO in $IsoDir before running Install." -ForegroundColor Yellow
    }

    Write-Host ""
    Write-Host "Setup complete! Next steps:" -ForegroundColor Green
    Write-Host "  1. Run AppBox.bat -> option 2 (Install Alpine Linux) on first use."
    Write-Host "  2. Once installed, run start.bat (or AppBox.bat -> option 3) anytime."
    exit 0
}

# Start or Install
Ensure-QemuPresent

if (-not (Test-Path -LiteralPath $DiskPath)) {
    Write-Host "[!] Virtual disk not found. Running setup first..." -ForegroundColor Yellow
    & $PSCommandPath -Action setup
    if ($LASTEXITCODE -ne 0) { exit 1 }
}

$isoPath = $null
if ($Action -eq "install") {
    $isoPath = Find-AlpineIso
    if (-not $isoPath) {
        Write-Host "[ERROR] No .iso file found in $IsoDir." -ForegroundColor Red
        Write-Host "Download Alpine Linux (Standard x86_64) from https://alpinelinux.org/downloads/ and place it in $IsoDir." -ForegroundColor Yellow
        exit 1
    }
}

$accelArg = Resolve-Accel -Configured $cfg.Accel
$cpuArg = if ($accelArg.StartsWith("whpx")) { "max,-invtsc" } else { "max" }

# Start local host file server (127.0.0.1 only, no admin/firewall prompt)
$serverScript = Join-Path $PSScriptRoot "fileserver.ps1"
$serverProc = Start-Process -FilePath "powershell.exe" `
    -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$serverScript`" -Port $($cfg.SharePort) -RootDir `"$RootDir`"" `
    -PassThru -WindowStyle Hidden

Write-Host "[*] Host file share running on 127.0.0.1:$($cfg.SharePort) (Guest: http://10.0.2.2:$($cfg.SharePort))" -ForegroundColor Cyan

$qemuArgs = @(
    "-name", "AppBox (Alpine Linux)",
    "-machine", "q35",
    "-accel", $accelArg,
    "-cpu", $cpuArg,
    "-m", $cfg.Memory,
    "-smp", $cfg.Cores,
    "-drive", "file=`"$DiskPath`",if=virtio,cache=writeback,discard=unmap",
    "-vga", $cfg.Vga,
    "-display", "$($cfg.Display),show-cursor=on",
    "-device", "qemu-xhci",
    "-device", "usb-tablet",
    "-netdev", "user,id=net0,hostfwd=tcp::$($cfg.SshPort)-:22",
    "-device", "virtio-net-pci,netdev=net0",
    "-audiodev", "dsound,id=snd0",
    "-device", "ich9-intel-hda",
    "-device", "hda-duplex,audiodev=snd0"
)

if ($Action -eq "install" -and $isoPath) {
    $qemuArgs += @("-cdrom", "`"$isoPath`"", "-boot", "d")
    Write-Host ""
    Write-Host "=== Installing Alpine Linux ===" -ForegroundColor Green
    Write-Host "Inside the Alpine terminal:"
    Write-Host "  1. Log in as 'root' (no password)."
    Write-Host "  2. Run: setup-alpine   (choose 'vda' as disk and 'sys' mode when asked)"
    Write-Host "  3. After install finishes, run: poweroff"
    Write-Host "  4. Next, start AppBox normally (start.bat), log in, and run:"
    Write-Host "     wget -qO- http://10.0.2.2:$($cfg.SharePort)/provision.sh | sh" -ForegroundColor Yellow
    Write-Host ""
} else {
    $qemuArgs += @("-boot", "c")
    Write-Host "[*] Starting AppBox..." -ForegroundColor Green
    Write-Host "    Tip: On your first boot after installing Alpine, run this inside Alpine:" -ForegroundColor Cyan
    Write-Host "    wget -qO- http://10.0.2.2:$($cfg.SharePort)/provision.sh | sh" -ForegroundColor Yellow
}

try {
    $proc = Start-Process -FilePath $QemuExe -ArgumentList $qemuArgs -Wait -PassThru
}
finally {
    if ($serverProc -and -not $serverProc.HasExited) {
        Stop-Process -Id $serverProc.Id -Force -ErrorAction SilentlyContinue
    }
}

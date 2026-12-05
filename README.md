# AppBox

**AppBox** is a zero-admin, portable launcher for running **Alpine Linux** with a lightweight **XFCE4 GUI desktop** and **AppImage** support on Windows using **portable QEMU**.

All OS changes, installed packages, and files are saved to a persistent virtual disk (`disk\appbox.qcow2`) — nothing sits only in RAM.

---

## Features

- **100% No Admin Privileges Required**:
  - Adds portable `qemu\` to your **User** `PATH`.
  - Auto-detects hardware acceleration (**WHPX** / **HAXM**) and falls back cleanly to multi-threaded **TCG** if unavailable.
  - Shares your `apps\` folder with Alpine over a local `127.0.0.1` loopback bridge (no Windows Firewall prompts).
- **Persistent Virtual Drive**: Uses a dynamic `20G` `qcow2` disk image (`disk\appbox.qcow2`) that only consumes space you actually use.
- **Smooth GUI Desktop**: Pre-configures **XFCE4**, **LightDM** (auto-login), **Xorg**, **Mesa**, **PulseAudio** sound, and USB tablet mouse integration.
- **AppImage & Linux App Support**: Installs `gcompat`, `libc6-compat`, `fuse`, and `appbox-run` so you can drop `.AppImage` files into `apps\` on Windows and launch them inside Alpine via the **AppBox Apps** desktop shortcut.
- **Tuned for 16 GB RAM / AMD Integrated Graphics**: Defaults to `4096M` RAM and `4` CPU cores (configurable in `config.ini`).

---

## Folder Structure

```text
AppBox/
├── AppBox.bat          # Interactive launcher menu
├── setup.bat           # First-time setup (adds QEMU to User PATH + creates virtual disk)
├── start.bat           # Directly boot installed Alpine Linux
├── config.ini          # VM settings (RAM, CPU cores, disk size, display, ports)
├── qemu/               # <-- Extract portable QEMU files here
├── iso/                # <-- Place Alpine Linux x86_64 ISO here
├── apps/               # <-- Drop .AppImage / Linux app files here
├── disk/               # Persistent virtual hard drive (appbox.qcow2)
└── scripts/            # Windows & Alpine provisioning/helper scripts
```

---

## Quick Start Guide

### 1. Prepare Portable QEMU & Alpine ISO
1. **QEMU**: Download the Windows 64-bit setup `.exe` from [https://qemu.weilnetz.de/w64/](https://qemu.weilnetz.de/w64/).
   - Extract it without installing (e.g., Right-click with **7-Zip** → *Extract Here*) into the `qemu\` folder so that `qemu-system-x86_64.exe` and `qemu-img.exe` are directly inside `AppBox\qemu\`.
2. **Alpine Linux ISO**: Download the **Standard x86_64** ISO from [https://alpinelinux.org/downloads/](https://alpinelinux.org/downloads/) and place it in `AppBox\iso\`.

### 2. Run First-Time Setup
Double-click **`setup.bat`** (or open **`AppBox.bat`** and choose **1**).
This will:
- Add `AppBox\qemu` to your Windows **User `PATH`**.
- Create `disk\appbox.qcow2` (20 GB dynamic virtual disk).

### 3. Install Alpine Linux to the Virtual Disk
1. Open **`AppBox.bat`** and choose **2 (Install Alpine Linux)**.
2. In the QEMU window that opens:
   - Log in as `root` (no password).
   - Run:
     ```sh
     setup-alpine
     ```
   - Follow the prompts (accept defaults for keyboard/network/timezone; when asked which disk to use, type **`vda`** and choose **`sys`** mode so it installs permanently to the virtual drive).
   - When installation finishes, run:
     ```sh
     poweroff
     ```

### 4. Provision XFCE4 GUI & AppImage Support
1. Double-click **`start.bat`** (or choose **3** in `AppBox.bat`) to boot from the installed virtual disk.
2. Log in as `root` with the password you set during `setup-alpine`.
3. Run this single command to install the XFCE4 desktop, graphics, audio, `gcompat`, `fuse`, and the AppBox Apps launcher:
   ```sh
   wget -qO- http://10.0.2.2:8090/provision.sh | sh
   ```
4. Once complete, Alpine will automatically reboot into the **XFCE4 desktop** (user: `appbox`, password: `appbox`).

---

## Running AppImages & Apps

1. Put any `.AppImage` file (or Linux binary / `.sh` script) into the **`apps\`** folder on Windows.
2. Inside Alpine Linux, double-click **"AppBox Apps"** on the desktop (or run `appbox-apps` in a terminal).
3. Select your app from the list — it will download from your Windows `apps\` folder into `~/Apps/` and launch automatically!

You can also run any AppImage from the Alpine terminal with:
```sh
appbox-run ~/Apps/YourApp.AppImage
```

---

## SSH Access (Optional)

AppBox forwards local port `2222` to Alpine's SSH port `22`:
```powershell
ssh -p 2222 appbox@localhost
```
(Default password: `appbox`)

---

## Tuning Performance (`config.ini`)

Edit `config.ini` to adjust:
- `Memory=4096M` — Increase to `6144M` or `8192M` if running heavy apps.
- `Cores=4` — Match up to half your logical CPU threads.
- `Accel=auto` — Automatically uses `whpx` if Windows Hypervisor Platform is enabled, otherwise `tcg,thread=multi`.
- `Display=gtk` — Switch to `sdl` if preferred.

# AppBox

**AppBox** is a zero-admin, portable launcher for running **Alpine Linux** with a lightweight **XFCE4 GUI desktop** (or **Minimal Display + SSH**) and **AppImage** support on Windows using **portable QEMU**.

All OS changes, installed packages, and files are saved to a persistent virtual disk (`disk\appbox.qcow2`) — nothing sits only in RAM.

---

## Features

- **100% No Admin Privileges Required**:
  - Adds portable `qemu\` to your **User** `PATH`.
  - Auto-detects hardware acceleration (**WHPX** / **HAXM**) and falls back cleanly to multi-threaded **TCG** (`tb-size=512`) if unavailable.
  - Shares your `apps\` folder with Alpine over a local `127.0.0.1` loopback bridge (no Windows Firewall prompts).
- **Persistent Virtual Drive**: Uses a dynamic `20G` `qcow2` disk image (`disk\appbox.qcow2`) that only consumes space you actually use.
- **Smooth GUI Desktop (or Minimal Xorg + SSH)**:
  - **Full XFCE4 Desktop** with LightDM auto-login, Mesa, PulseAudio, and USB tablet mouse integration.
  - **Minimal Display + SSH** (`provision-minimal.sh`) with bare Xorg + Openbox + X11 forwarding over SSH (no desktop environment).
- **AppImage & Linux App Support**: Installs `gcompat`, `libc6-compat`, `fuse`, and `appbox-run` (extract-once cached for fast launches) so you can drop `.AppImage` files into `apps\` on Windows and launch them inside Alpine via **AppBox Apps**.
- **Tuned for 16 GB RAM / AMD Integrated Graphics**: Defaults to `4096M` RAM, `4` CPU cores, `sdl` display, and `Fullscreen=true` (`Ctrl+Alt+F` toggles fullscreen).

---

## Folder Structure

```text
AppBox/
├── AppBox.bat          # Interactive launcher menu
├── setup.bat           # First-time setup (adds QEMU to User PATH + creates virtual disk)
├── start.bat           # Directly boot installed Alpine Linux
├── config.ini          # VM settings (RAM, CPU cores, disk size, display, fullscreen, ports)
├── qemu/               # <-- Extract portable QEMU files here
├── iso/                # <-- Place Alpine Linux x86_64 ISO here
├── apps/               # <-- Drop .AppImage / Linux app files here
├── disk/               # Persistent virtual hard drive (appbox.qcow2)
├── logs/               # Windows, QEMU, and file server logs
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

### 4. Provision GUI & AppImage Support
1. Double-click **`start.bat`** (or choose **3** in `AppBox.bat`) to boot from the installed virtual disk.
2. Log in as `root` with the password you set during `setup-alpine`.
3. Choose **one** of these provisioning modes:
   - **Option A — Full XFCE4 Desktop** (taskbar, file manager, auto-login):
     ```sh
     wget -O - http://10.0.2.2:8090/provision.sh | sh
     ```
     Alpine will automatically reboot into the **XFCE4 desktop** (user: `appbox`, password: `appbox`).
   - **Option B — Minimal Display + SSH (No Desktop Environment)** (bare Xorg + Openbox + X11 forwarding + AppImage libs):
     ```sh
     wget -O - http://10.0.2.2:8090/provision-minimal.sh | sh
     ```
     After reboot, log in as `appbox` (password `appbox`) and run `startx` for a bare display, or connect via SSH (`AppBox.bat` → **Option 4**) with `ssh -Y -p 2222 appbox@localhost` if using an X server on Windows.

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
(Default password: `appbox`, or use **Option 4** in `AppBox.bat`.)

---

## Tuning Performance (`config.ini`)

Edit `config.ini` to adjust:
- `Memory=4096M` — Increase to `6144M` or `8192M` if running heavy apps.
- `Cores=4` — Match up to half your logical CPU threads.
- `Accel=auto` — Automatically uses `whpx` if Windows Hypervisor Platform is enabled, otherwise `tcg,thread=multi,tb-size=512`.
- `Display=sdl` — Uses SDL2 for fast blitting and low cursor latency (or `gtk`).
- `Fullscreen=true` — Launches QEMU in fullscreen mode (press **`Ctrl+Alt+F`** anytime to toggle fullscreen/windowed).

---

## Troubleshooting & Logs

Every component saves timestamped logs so you can easily see what went wrong:

- **Windows (`logs\` folder, or option 7 in `AppBox.bat`)**:
  - `logs\appbox.log` — Setup, User `PATH`, accelerator detection (`whpx`/`hax`/`tcg`), QEMU command line, and exit codes.
  - `logs\qemu-stderr.log` / `logs\qemu-stdout.log` — Raw QEMU console/error output.
  - `logs\fileserver.log` — Host-to-guest HTTP file server requests and errors.
- **Inside Alpine Linux**:
  - `/var/log/appbox-provision.log` — Output from `alpine-provision.sh` / `alpine-provision-minimal.sh`.
  - `~/.local/share/appbox/logs/appbox-run.log` — AppImage launch & extraction logs.
  - `~/.local/share/appbox/logs/appbox-apps.log` — AppBox Apps GUI download & launch logs.

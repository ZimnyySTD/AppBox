#!/bin/sh
# AppBox Minimal GUI + SSH Provisioning Script (No Desktop Environment)
# Installs bare Xorg + Openbox WM + SSH (with X11 Forwarding) + AppImage/GUI libs.
# Run inside Alpine Linux as root after installing to disk:
#   wget -O - http://10.0.2.2:8090/provision-minimal.sh | sh

set -e

HOST_URL="${APPBOX_SHARE_URL:-http://10.0.2.2:8090}"
APPBOX_USER="appbox"
APPBOX_PASS="appbox"
LOG_FILE="/var/log/appbox-provision.log"

if [ "$(id -u)" -ne 0 ]; then
    echo "Please run this script as root."
    exit 1
fi

mkdir -p /var/log
log() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" | tee -a "$LOG_FILE"
}

log "=== AppBox Minimal GUI + SSH Provisioning ==="

# 1. Enable community repository
log "[1/6] Enabling Alpine community repository..."
ALPINE_VER=$(cut -d. -f1,2 /etc/alpine-release 2>/dev/null || echo "latest-stable")
if [ -f /etc/apk/repositories ]; then
    sed -i 's|^#\s*\(https\?://.*/community\)|\1|' /etc/apk/repositories
    if ! grep -q "/community" /etc/apk/repositories; then
        echo "https://dl-cdn.alpinelinux.org/alpine/v${ALPINE_VER}/community" >> /etc/apk/repositories
    fi
fi

apk update

# 2. Install minimal Xorg + Openbox + Audio + OpenSSH (NO desktop environment)
log "[2/6] Installing minimal Xorg display, Openbox WM, audio, and OpenSSH..."
apk add --no-cache \
    xorg-server \
    xinit \
    xauth \
    xf86-video-vesa \
    xf86-video-fbdev \
    xf86-video-modesetting \
    xf86-input-libinput \
    xf86-input-evdev \
    mesa-dri-gallium \
    mesa-gl \
    mesa-egl \
    eudev \
    eudev-openrc \
    dbus \
    dbus-x11 \
    elogind \
    polkit-elogind \
    openbox \
    xterm \
    ttf-dejavu \
    font-noto \
    pulseaudio \
    pulseaudio-alsa \
    alsa-utils \
    openssh

# 3. Install AppImage & GUI app compatibility packages
log "[3/6] Installing AppImage & glibc compatibility layer..."
apk add --no-cache \
    gcompat \
    libc6-compat \
    fuse \
    fuse3 \
    squashfs-tools \
    bash \
    curl \
    wget \
    zenity \
    libstdc++ \
    glib \
    gtk+3.0 \
    nss \
    alsa-lib \
    libx11 \
    libxext \
    libxrender \
    libxtst \
    libxi \
    shared-mime-info \
    desktop-file-utils \
    doas

# Load fuse module on boot
if ! grep -q "^fuse$" /etc/modules 2>/dev/null; then
    echo "fuse" >> /etc/modules
fi
modprobe fuse 2>/dev/null || true

# 4. Create user 'appbox' and configure minimal X11 session
log "[4/6] Setting up user '${APPBOX_USER}' and minimal X11 session..."
if ! id "${APPBOX_USER}" >/dev/null 2>&1; then
    adduser -D -s /bin/bash "${APPBOX_USER}"
    echo "${APPBOX_USER}:${APPBOX_PASS}" | chpasswd
fi
for grp in wheel audio video input plugdev tty; do
    addgroup "${APPBOX_USER}" "${grp}" 2>/dev/null || true
done

mkdir -p /etc/X11
cat <<'EOF' > /etc/X11/Xwrapper.config
allowed_users=anybody
needs_root_rights=yes
EOF

mkdir -p /etc/doas.d /etc/sysctl.d
echo "permit nopass :wheel" > /etc/doas.d/appbox.conf
echo "vm.swappiness=10" > /etc/sysctl.d/99-appbox.conf
sysctl -p /etc/sysctl.d/99-appbox.conf 2>/dev/null || true

if ! grep -q "^tmpfs[[:space:]]\+/tmp" /etc/fstab 2>/dev/null; then
    echo "tmpfs /tmp tmpfs defaults,nosuid,nodev,mode=1777 0 0" >> /etc/fstab
fi

# Configure OpenSSH with X11 Forwarding enabled
if [ -f /etc/ssh/sshd_config ]; then
    sed -i 's|^#\?X11Forwarding .*|X11Forwarding yes|' /etc/ssh/sshd_config
    sed -i 's|^#\?X11DisplayOffset .*|X11DisplayOffset 10|' /etc/ssh/sshd_config
    sed -i 's|^#\?X11UseLocalhost .*|X11UseLocalhost yes|' /etc/ssh/sshd_config
    grep -q "^X11Forwarding yes" /etc/ssh/sshd_config || echo "X11Forwarding yes" >> /etc/ssh/sshd_config
fi

# 5. Install AppBox helper scripts & Openbox minimal config
log "[5/6] Installing AppBox AppImage & Apps launcher..."
wget -qO /usr/local/bin/appbox-run "${HOST_URL}/appbox-run.sh"
chmod +x /usr/local/bin/appbox-run

wget -qO /usr/local/bin/appbox-apps "${HOST_URL}/appbox-apps-gui.sh"
chmod +x /usr/local/bin/appbox-apps

mkdir -p "/home/${APPBOX_USER}/Apps" "/home/${APPBOX_USER}/.config/openbox"

cat <<'EOF' > "/home/${APPBOX_USER}/.xinitrc"
#!/bin/sh
dbus-launch --exit-with-session openbox-session
EOF
chmod +x "/home/${APPBOX_USER}/.xinitrc"

cat <<'EOF' > "/home/${APPBOX_USER}/.config/openbox/autostart"
pulseaudio --start --exit-idle-time=-1 2>/dev/null &
xterm -e "echo 'AppBox Minimal Display Ready. Run: appbox-apps or appbox-run <file>'; exec bash" &
EOF

chown -R "${APPBOX_USER}:${APPBOX_USER}" "/home/${APPBOX_USER}"

# 6. Enable & start system services
log "[6/6] Enabling and starting system services..."
setup-devd udev 2>/dev/null || true
rc-update add udev sysinit 2>/dev/null || true
rc-update add udev-trigger sysinit 2>/dev/null || true
rc-update add udev-settle sysinit 2>/dev/null || true
rc-update add dbus default
rc-update add elogind default
rc-update add sshd default

rc-service udev start 2>/dev/null || true
rc-service udev-trigger start 2>/dev/null || true
rc-service dbus start 2>/dev/null || true
rc-service elogind start 2>/dev/null || true
rc-service sshd start 2>/dev/null || true

echo ""
echo "============================================"
echo "  AppBox Minimal GUI + SSH setup complete!"
echo "  User: ${APPBOX_USER} | Password: ${APPBOX_PASS}"
echo "  Rebooting in 5 seconds so udev/input drivers initialize..."
echo "  After reboot, log in as '${APPBOX_USER}' and run: startx"
echo "  Or SSH from Windows:   ssh -p 2222 ${APPBOX_USER}@localhost"
echo "  (With X11 forwarding:  ssh -Y -p 2222 ${APPBOX_USER}@localhost)"
echo "  Log saved to: ${LOG_FILE}"
echo "============================================"
log "Minimal provisioning completed successfully."
sleep 5
reboot

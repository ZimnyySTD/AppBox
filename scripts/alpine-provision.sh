#!/bin/sh
# AppBox Alpine Linux Provisioning Script
# Run inside Alpine Linux as root after installing to disk:
#   wget -O - http://10.0.2.2:8090/provision.sh | sh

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

log "=== AppBox Alpine Linux Provisioning ==="

# 1. Enable community repository
log "[1/6] Enabling Alpine community repository..."
ALPINE_VER=$(cut -d. -f1,2 /etc/alpine-release 2>/dev/null || echo "latest-stable")
if [ -f /etc/apk/repositories ]; then
    sed -i 's|^#\s*\(https\?://.*/community\)|\1|' /etc/apk/repositories
    if ! grep -q "/community" /etc/apk/repositories; then
        echo "https://dl-cdn.alpinux.org/alpine/v${ALPINE_VER}/community" >> /etc/apk/repositories
    fi
fi

apk update

# 2. Install Xorg, XFCE4, LightDM, Graphics & Audio
log "[2/6] Installing XFCE4 desktop, Xorg, graphics, and audio..."
apk add --no-cache \
    xorg-server \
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
    xfce4 \
    xfce4-terminal \
    xfce4-whiskermenu-plugin \
    thunar \
    thunar-volman \
    gvfs \
    lightdm \
    lightdm-gtk-greeter \
    ttf-dejavu \
    font-noto \
    pulseaudio \
    pulseaudio-alsa \
    pavucontrol \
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

# 4. Create desktop user 'appbox' (password: appbox)
log "[4/6] Setting up desktop user '${APPBOX_USER}'..."
if ! id "${APPBOX_USER}" >/dev/null 2>&1; then
    adduser -D -s /bin/bash "${APPBOX_USER}"
    echo "${APPBOX_USER}:${APPBOX_PASS}" | chpasswd
fi
for grp in wheel audio video input plugdev tty; do
    addgroup "${APPBOX_USER}" "${grp}" 2>/dev/null || true
done

# Allow wheel group to use doas without password & tune VM sysctl/tmpfs
mkdir -p /etc/doas.d /etc/sysctl.d
echo "permit nopass :wheel" > /etc/doas.d/appbox.conf
echo "vm.swappiness=10" > /etc/sysctl.d/99-appbox.conf
sysctl -p /etc/sysctl.d/99-appbox.conf 2>/dev/null || true

if ! grep -q "^tmpfs[[:space:]]\+/tmp" /etc/fstab 2>/dev/null; then
    echo "tmpfs /tmp tmpfs defaults,nosuid,nodev,mode=1777 0 0" >> /etc/fstab
fi

# Disable XFCE4 compositing for snappy window dragging & menus without 3D GPU
mkdir -p "/home/${APPBOX_USER}/.config/xfce4/xfconf/xfce-perchannel-xml"
cat <<'EOF' > "/home/${APPBOX_USER}/.config/xfce4/xfconf/xfce-perchannel-xml/xfwm4.xml"
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xfwm4" version="1.0">
  <property name="general" type="empty">
    <property name="use_compositing" type="bool" value="false"/>
  </property>
</channel>
EOF

# Configure LightDM autologin for smooth desktop startup
if [ -f /etc/lightdm/lightdm.conf ]; then
    sed -i "s|^#autologin-user=.*|autologin-user=${APPBOX_USER}|" /etc/lightdm/lightdm.conf
    sed -i "s|^#autologin-user-timeout=.*|autologin-user-timeout=0|" /etc/lightdm/lightdm.conf
    sed -i "s|^#user-session=.*|user-session=xfce|" /etc/lightdm/lightdm.conf
fi

# 5. Install AppBox helper scripts
log "[5/6] Installing AppBox AppImage & Apps launcher..."
wget -qO /usr/local/bin/appbox-run "${HOST_URL}/appbox-run.sh"
chmod +x /usr/local/bin/appbox-run

wget -qO /usr/local/bin/appbox-apps "${HOST_URL}/appbox-apps-gui.sh"
chmod +x /usr/local/bin/appbox-apps

mkdir -p "/home/${APPBOX_USER}/Apps" "/home/${APPBOX_USER}/Desktop"

cat <<'EOF' > /usr/share/applications/appbox-apps.desktop
[Desktop Entry]
Name=AppBox Apps
Comment=Browse and run AppImages from Windows apps folder
Exec=/usr/local/bin/appbox-apps
Icon=system-software-install
Terminal=false
Type=Application
Categories=Utility;
EOF

cp /usr/share/applications/appbox-apps.desktop "/home/${APPBOX_USER}/Desktop/AppBox-Apps.desktop"
chmod +x "/home/${APPBOX_USER}/Desktop/AppBox-Apps.desktop"
chown -R "${APPBOX_USER}:${APPBOX_USER}" "/home/${APPBOX_USER}"

# 6. Enable system services
log "[6/6] Enabling system services..."
setup-devd udev 2>/dev/null || true
rc-update add udev sysinit 2>/dev/null || true
rc-update add udev-trigger sysinit 2>/dev/null || true
rc-update add udev-settle sysinit 2>/dev/null || true
rc-update add dbus default
rc-update add elogind default
rc-update add sshd default
rc-update add lightdm default

echo ""
echo "============================================"
echo "  AppBox provisioning complete!"
echo "  User: ${APPBOX_USER} | Password: ${APPBOX_PASS}"
echo "  Log saved to: ${LOG_FILE}"
echo "  Rebooting into XFCE desktop in 5 seconds..."
echo "  (Press Ctrl+C to cancel reboot)"
echo "============================================"
log "Provisioning completed successfully."
sleep 5
reboot

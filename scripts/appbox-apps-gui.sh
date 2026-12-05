#!/bin/bash
# AppBox Apps GUI Picker
# Fetches files from Windows host apps\ folder via http://10.0.2.2:8090/apps/

HOST_URL="${APPBOX_SHARE_URL:-http://10.0.2.2:8090}"
LOCAL_APPS_DIR="$HOME/Apps"
LOG_DIR="${HOME}/.local/share/appbox/logs"
mkdir -p "$LOCAL_APPS_DIR" "$LOG_DIR"
LOG_FILE="${LOG_DIR}/appbox-apps.log"

log() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" >> "$LOG_FILE"
}

log "Opening AppBox Apps GUI (HOST_URL=$HOST_URL)"
APPS_LIST=$(wget -qO- "${HOST_URL}/apps/" 2>>"$LOG_FILE" || true)

if [ -z "$APPS_LIST" ]; then
    log "No apps returned from ${HOST_URL}/apps/"
    zenity --info --title="AppBox Apps" --width=420 \
        --text="No apps found in your Windows 'apps\\' folder.\n\nDrop .AppImage or Linux app files into the 'apps' folder on Windows, then open AppBox Apps again."
    exit 0
fi

SELECTED=$(printf '%s\n' "$APPS_LIST" | zenity --list \
    --title="AppBox Apps" \
    --text="Select an app from your Windows 'apps\\' folder to download & run:" \
    --column="Available Apps" \
    --width=480 --height=360)

if [ -z "$SELECTED" ]; then
    log "User cancelled selection."
    exit 0
fi

log "Selected app: $SELECTED"
DEST="$LOCAL_APPS_DIR/$SELECTED"
ENCODED=$(python3 -c "import urllib.parse,sys; print(urllib.parse.quote(sys.argv[1]))" "$SELECTED" 2>/dev/null || printf '%s' "$SELECTED" | sed 's/ /%20/g')

(
    echo "10"
    echo "# Downloading $SELECTED from Windows host..."
    wget -qO "$DEST" "${HOST_URL}/apps/${ENCODED}" 2>>"$LOG_FILE"
    echo "100"
    echo "# Ready!"
) | zenity --progress --title="AppBox" --auto-close --pulsate --width=360

if [ ! -s "$DEST" ]; then
    log "ERROR: Failed to download $SELECTED from ${HOST_URL}/apps/${ENCODED}"
    zenity --error --title="AppBox" --text="Failed to download $SELECTED from host.\nCheck ${LOG_FILE} for details."
    exit 1
fi

log "Downloaded $SELECTED to $DEST; launching via appbox-run..."
chmod +x "$DEST"
/usr/local/bin/appbox-run "$DEST" &

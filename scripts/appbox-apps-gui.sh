#!/bin/bash
# AppBox Apps GUI Picker
# Fetches files from Windows host apps\ folder via http://10.0.2.2:8090/apps/

HOST_URL="${APPBOX_SHARE_URL:-http://10.0.2.2:8090}"
LOCAL_APPS_DIR="$HOME/Apps"
mkdir -p "$LOCAL_APPS_DIR"

APPS_LIST=$(wget -qO- "${HOST_URL}/apps/" 2>/dev/null || true)

if [ -z "$APPS_LIST" ]; then
    zenity --info --title="AppBox Apps" --width=420 \
        --text="No apps found in your Windows 'apps\\' folder.\n\nDrop .AppImage or Linux app files into the 'apps' folder on Windows, then open AppBox Apps again."
    exit 0
fi

# Build zenity list arguments
SELECTED=$(printf '%s\n' "$APPS_LIST" | zenity --list \
    --title="AppBox Apps" \
    --text="Select an app from your Windows 'apps\\' folder to download & run:" \
    --column="Available Apps" \
    --width=480 --height=360)

if [ -z "$SELECTED" ]; then
    exit 0
fi

DEST="$LOCAL_APPS_DIR/$SELECTED"
ENCODED=$(python3 -c "import urllib.parse,sys; print(urllib.parse.quote(sys.argv[1]))" "$SELECTED" 2>/dev/null || printf '%s' "$SELECTED" | sed 's/ /%20/g')

(
    echo "10"
    echo "# Downloading $SELECTED from Windows host..."
    wget -qO "$DEST" "${HOST_URL}/apps/${ENCODED}"
    echo "100"
    echo "# Ready!"
) | zenity --progress --title="AppBox" --auto-close --pulsate --width=360

if [ ! -s "$DEST" ]; then
    zenity --error --title="AppBox" --text="Failed to download $SELECTED from host."
    exit 1
fi

chmod +x "$DEST"
/usr/local/bin/appbox-run "$DEST" &

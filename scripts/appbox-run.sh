#!/bin/bash
# AppBox AppImage & App Runner
# Usage: appbox-run <file> [args...]

set -e

if [ $# -lt 1 ]; then
    echo "Usage: appbox-run <path-to-appimage-or-app> [args...]"
    exit 1
fi

TARGET="$1"
shift

if [ ! -e "$TARGET" ]; then
    echo "[ERROR] File not found: $TARGET"
    exit 1
fi

chmod +x "$TARGET"

case "$TARGET" in
    *.AppImage|*.appimage)
        echo "[AppBox] Launching AppImage: $(basename "$TARGET")"
        export APPIMAGE_EXTRACT_AND_RUN=1
        # Try running directly with APPIMAGE_EXTRACT_AND_RUN=1 first
        if "$TARGET" "$@"; then
            exit 0
        fi

        # Fallback: extract to cache and run AppRun
        NAME="$(basename "$TARGET" | sed 's/[^a-zA-Z0-9._-]/_/g')"
        CACHE_DIR="$HOME/.cache/appbox/$NAME"
        if [ ! -x "$CACHE_DIR/squashfs-root/AppRun" ]; then
            echo "[AppBox] Extracting AppImage to cache..."
            mkdir -p "$CACHE_DIR"
            (cd "$CACHE_DIR" && "$TARGET" --appimage-extract >/dev/null)
        fi
        exec "$CACHE_DIR/squashfs-root/AppRun" "$@"
        ;;
    *.sh)
        exec /bin/bash "$TARGET" "$@"
        ;;
    *)
        exec "$TARGET" "$@"
        ;;
esac

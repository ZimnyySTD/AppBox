#!/bin/bash
# AppBox AppImage & App Runner (Extract-Once Cached for Fast Launches)
# Usage: appbox-run <file> [args...]

set -e

LOG_DIR="${HOME}/.local/share/appbox/logs"
mkdir -p "$LOG_DIR"
LOG_FILE="${LOG_DIR}/appbox-run.log"

log() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" | tee -a "$LOG_FILE" >&2
}

if [ $# -lt 1 ]; then
    echo "Usage: appbox-run <path-to-appimage-or-app> [args...]"
    exit 1
fi

TARGET="$1"
shift

if [ ! -e "$TARGET" ]; then
    log "[ERROR] File not found: $TARGET"
    exit 1
fi

chmod +x "$TARGET"

case "$TARGET" in
    *.AppImage|*.appimage)
        NAME="$(basename "$TARGET" | sed 's/[^a-zA-Z0-9._-]/_/g')"
        CACHE_DIR="$HOME/.cache/appbox/$NAME"
        APPRUN="$CACHE_DIR/squashfs-root/AppRun"

        if [ ! -x "$APPRUN" ]; then
            log "First-time extract of $(basename "$TARGET") to $CACHE_DIR..."
            mkdir -p "$CACHE_DIR"
            if (cd "$CACHE_DIR" && "$TARGET" --appimage-extract >>"$LOG_FILE" 2>&1) && [ -x "$APPRUN" ]; then
                log "Cached successfully: $APPRUN"
            else
                log "Extraction failed; falling back to APPIMAGE_EXTRACT_AND_RUN=1..."
                export APPIMAGE_EXTRACT_AND_RUN=1
                exec "$TARGET" "$@" >>"$LOG_FILE" 2>&1
            fi
        fi

        log "Launching cached AppImage: $APPRUN (args: $*)"
        exec "$APPRUN" "$@" >>"$LOG_FILE" 2>&1
        ;;
    *.sh)
        log "Launching shell script: $TARGET"
        exec /bin/bash "$TARGET" "$@"
        ;;
    *)
        log "Launching binary: $TARGET"
        exec "$TARGET" "$@"
        ;;
esac

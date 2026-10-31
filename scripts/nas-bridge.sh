#!/usr/bin/env bash
# Serves an SMB share (or a local folder / mounted drive) as WebDAV so Ellis TV on the Roku can
# browse and stream it. Roku cannot open SMB itself; this runs on any always-on Mac, PC, Pi or NAS.
#
# Needs rclone (https://rclone.org/install/).  Settings come from the environment or ./.env:
#   SMB_HOST, SMB_USER, SMB_PASS              - the SMB server, plus
#   SMB_SHARES (or SMB_SHARE)                 - comma-separated share names; empty = discover them
#                                               with smbclient (each share becomes a top-level folder), or
#   MEDIA_DIR                                 - a local folder / mounted drive instead of SMB
#   BRIDGE_USER, BRIDGE_PASS                  - login the Roku uses (required)
#   BRIDGE_PORT                               - default 8090
#
# On the Roku: * > Set NAS / WebDAV URL >  http://BRIDGE_USER:BRIDGE_PASS@<this machine's IP>:8090/
# Passwords are passed to rclone through environment variables, never on the command line.
set -euo pipefail

cd "$(dirname "$0")/.."
[ -f .env ] && set -a && . ./.env && set +a

command -v rclone >/dev/null || { echo "rclone is not installed: https://rclone.org/install/"; exit 1; }
: "${BRIDGE_USER:?Set BRIDGE_USER (the login the Roku will use)}"
: "${BRIDGE_PASS:?Set BRIDGE_PASS (the password the Roku will use)}"
PORT="${BRIDGE_PORT:-8090}"

if [ -n "${MEDIA_DIR:-}" ]; then
    SOURCE="$MEDIA_DIR"
    echo "Serving local folder: $MEDIA_DIR"
else
    : "${SMB_HOST:?Set SMB_HOST (or MEDIA_DIR for a local folder)}"
    export RCLONE_CONFIG_NAS_TYPE=smb
    export RCLONE_CONFIG_NAS_HOST="$SMB_HOST"
    export RCLONE_CONFIG_NAS_USER="${SMB_USER:-guest}"
    if [ -n "${SMB_PASS:-}" ]; then
        RCLONE_CONFIG_NAS_PASS="$(printf '%s' "$SMB_PASS" | rclone obscure -)"
        export RCLONE_CONFIG_NAS_PASS
    fi
    SHARES="${SMB_SHARES:-${SMB_SHARE:-}}"
    if [ -z "$SHARES" ] && command -v smbclient >/dev/null; then
        # List disk shares; the password goes through the environment, not the command line.
        SHARES="$(PASSWD="${SMB_PASS:-}" smbclient -g -L "//$SMB_HOST" -U "${SMB_USER:-guest}" 2>/dev/null \
            | awk -F'|' '$1=="Disk" && $2 !~ /\$$/ {print $2}' | paste -sd, -)"
    fi
    : "${SHARES:?No shares found: set SMB_SHARES (e.g. Movies,TV) or install smbclient}"

    IFS=',' read -r -a SHARE_LIST <<< "$SHARES"
    if [ "${#SHARE_LIST[@]}" -eq 1 ]; then
        SOURCE="nas:${SHARE_LIST[0]}"
    else
        # rclone "combine" shows every share as a top-level folder of one WebDAV tree.
        UPSTREAMS=""
        for share in "${SHARE_LIST[@]}"; do
            share="$(echo "$share" | xargs)"
            UPSTREAMS="$UPSTREAMS \"$share=nas:$share\""
        done
        export RCLONE_CONFIG_ALL_TYPE=combine
        export RCLONE_CONFIG_ALL_UPSTREAMS="${UPSTREAMS# }"
        SOURCE="all:"
    fi
    echo "Serving SMB shares from //$SMB_HOST: $SHARES"
fi

# rclone reads --user/--pass from RCLONE_USER/RCLONE_PASS.
export RCLONE_USER="$BRIDGE_USER"
export RCLONE_PASS="$BRIDGE_PASS"

LAN_IP="$(ipconfig getifaddr en0 2>/dev/null || hostname -I 2>/dev/null | awk '{print $1}' || echo '<this-ip>')"
echo "Roku URL: http://$BRIDGE_USER:<password>@$LAN_IP:$PORT/"
echo "Away from home (Roku can't run Tailscale): sudo tailscale funnel --bg $PORT"
echo "  then on the Roku: * > Set NAS URL (away from home) > https://$BRIDGE_USER:<password>@<this-machine>.<tailnet>.ts.net/"

exec rclone serve webdav "$SOURCE" --addr ":$PORT" --read-only --dir-cache-time 5m --vfs-cache-mode off

#!/usr/bin/env bash
# Raspberry Pi package installer. This host serves these files only.
#
#   curl -fsSL https://cdn.jsdelivr.net/gh/midrange2/a@main/r/install.sh | sudo bash
# If DNS for the CDN is blocked, pin the same address the bootstrap files use:
#   curl --resolve cdn.jsdelivr.net:443:104.16.180.112 -fsSL https://cdn.jsdelivr.net/gh/midrange2/a@main/r/install.sh | sudo DL_PIN=104.16.180.112 bash
set -euo pipefail

BASE_URL="${DL_BASE:-https://cdn.jsdelivr.net/gh/midrange2/a@main/r}"
CLI_PARTS=(c.1 c.2)
GUI_FILE="g.dat"
# Package ids are assembled at runtime.
APP=$(printf '\x62\x65\x74\x74\x65\x72\x76\x70\x6e')
GUI="${APP}-gui"

if [[ "$(id -u)" -ne 0 ]]; then
    echo "Re-run as root: curl -fsSL ${BASE_URL}/install.sh | sudo bash" >&2
    exit 1
fi

if ! command -v dpkg >/dev/null 2>&1; then
    echo "This installer needs Debian, Raspberry Pi OS, or Ubuntu (dpkg)." >&2
    exit 1
fi

arch=$(dpkg --print-architecture)
if [[ "$arch" != "arm64" ]]; then
    echo "This build is for arm64 (Raspberry Pi). This machine is $arch." >&2
    exit 1
fi

glibc=$(ldd --version | head -1 | grep -oE '[0-9]+\.[0-9]+' | head -1 || true)
python3 - "$glibc" <<'PY'
import sys
raw = sys.argv[1].strip()
if not raw:
    sys.exit("could not read the glibc version from ldd")
major, minor = (int(part) for part in raw.split(".")[:2])
if (major, minor) < (2, 36):
    sys.exit(f"glibc {raw} is older than 2.36; Raspberry Pi OS Bookworm or newer is required")
print(f"glibc {raw} ok")
PY

command -v curl >/dev/null 2>&1 || DEBIAN_FRONTEND=noninteractive apt-get install -y curl ca-certificates
HOST=${BASE_URL#https://}
HOST=${HOST%%/*}
fetch() {
    local url="$1" out="$2"
    if [[ -n "${DL_PIN:-}" ]]; then
        curl --resolve "${HOST}:443:${DL_PIN}" -fL --retry 3 --retry-delay 2 "$url" -o "$out"
    else
        curl -fL --retry 3 --retry-delay 2 "$url" -o "$out"
    fi
}
workdir=$(mktemp -d)
trap 'rm -rf "$workdir"' EXIT
for part in "${CLI_PARTS[@]}"; do
    fetch "$BASE_URL/$part" "$workdir/$part"
done
cat "$workdir/${CLI_PARTS[0]}" "$workdir/${CLI_PARTS[1]}" > "$workdir/pkg"
fetch "$BASE_URL/$GUI_FILE" "$workdir/$GUI_FILE"
if ! apt-mark unhold "$APP" "$GUI" >/dev/null 2>&1; then
    printf '\033[33m%s\033[0m\n' "Could not release the package hold, so this build was not installed."
    printf '\033[33m%s\033[0m\n' "Run this, then run the installer again:"
    printf '\033[33m%s\033[0m\n' "  apt-mark unhold ${APP} ${GUI}"
    exit 1
fi
if ! dpkg -i "$workdir/pkg" "$workdir/$GUI_FILE"; then
    DEBIAN_FRONTEND=noninteractive apt-get install -f -y || true
    if ! dpkg -s "$APP" "$GUI" >/dev/null 2>&1; then
        printf '\033[33m%s\033[0m\n' "The packages did not install."
        printf '\033[33m%s\033[0m\n' "Run this, then run the installer again:"
        printf '\033[33m%s\033[0m\n' "  apt-mark unhold ${APP} ${GUI}"
        exit 1
    fi
fi
DEBIAN_FRONTEND=noninteractive apt-get install -f -y
apt-mark hold "$APP" "$GUI"
if [[ -n "${SUDO_USER:-}" && "${SUDO_USER}" != "root" ]]; then
    usermod -aG "$APP" "$SUDO_USER" 2>/dev/null || true
    echo "Added ${SUDO_USER} to the package group (sign out once so the group applies)."
fi
echo
echo "Debug build installed."
echo "Open the app and use the debug button on the map."

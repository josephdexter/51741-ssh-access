#!/usr/bin/env bash
# One-command installer for Linux / macOS / WSL.
set -euo pipefail

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
REPO_DIR="$(CDPATH= cd -- "$SCRIPT_DIR/.." && pwd)"
BUNDLE="$REPO_DIR/bundle/dropbear_armhf.tar.gz"
SUMFILE="$REPO_DIR/bundle/SHA256SUMS"
UNIT="$REPO_DIR/systemd/dropbear.service"
SETUP="$REPO_DIR/scripts/device_setup.sh"

SERIAL=""
SKIP_PW=0
REGEN_KEY=0
PASSWORD=""

while [ $# -gt 0 ]; do
  case "$1" in
    --serial)
      SERIAL="$2"
      shift 2
      ;;
    --password)
      PASSWORD="$2"
      shift 2
      ;;
    --skip-password)
      SKIP_PW=1
      shift
      ;;
    --regen-key)
      REGEN_KEY=1
      shift
      ;;
    -h|--help)
      echo "Usage: $0 [--serial ID] [--password PASS] [--skip-password] [--regen-key]"
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      exit 1
      ;;
  esac
done

if ! command -v adb >/dev/null 2>&1; then
  echo "ERROR: adb not found in PATH." >&2
  exit 1
fi

if [ ! -f "$BUNDLE" ]; then
  echo "ERROR: Missing $BUNDLE. Run ./scripts/build_bundle.sh first." >&2
  exit 1
fi

if [ -f "$SUMFILE" ]; then
  if command -v sha256sum >/dev/null 2>&1; then
    (cd "$REPO_DIR/bundle" && sha256sum -c SHA256SUMS)
  elif command -v shasum >/dev/null 2>&1; then
    (cd "$REPO_DIR/bundle" && shasum -a 256 -c SHA256SUMS)
  fi
fi

ADB=(adb)
if [ -n "$SERIAL" ]; then
  ADB+=(-s "$SERIAL")
fi

UID_VAL="$("${ADB[@]}" shell "id -u" | tr -d '\r\n')"
if [ "$UID_VAL" != "0" ]; then
  echo "ERROR: Root ADB shell required (got uid=$UID_VAL)." >&2
  exit 1
fi

if [ "$SKIP_PW" -eq 0 ] && [ -z "$PASSWORD" ]; then
  printf "Enter new root SSH password (leave blank to keep current password): "
  stty -echo
  IFS= read -r PASSWORD
  stty echo
  printf "\n"
fi

echo "=== Pushing files to device ==="
"${ADB[@]}" push "$BUNDLE" /tmp/dropbear_armhf.tar.gz
if [ -f "$UNIT" ]; then
  "${ADB[@]}" push "$UNIT" /tmp/dropbear.service
fi
"${ADB[@]}" push "$SETUP" /tmp/device_setup.sh

TMP_PW=""
cleanup() {
  if [ -n "$TMP_PW" ] && [ -f "$TMP_PW" ]; then
    rm -f "$TMP_PW"
  fi
}
trap cleanup EXIT

if [ -n "$PASSWORD" ]; then
  TMP_PW="$(mktemp)"
  chmod 0600 "$TMP_PW"
  printf "%s" "$PASSWORD" > "$TMP_PW"
  "${ADB[@]}" push "$TMP_PW" /tmp/.ssh_pw_input
  "${ADB[@]}" shell "chmod 0600 /tmp/.ssh_pw_input"
fi

REGEN_ARG=""
if [ "$REGEN_KEY" -eq 1 ]; then
  REGEN_ARG="--regen-key"
fi

echo "=== Running setup on device ==="
"${ADB[@]}" shell "tr -d '\r' < /tmp/device_setup.sh > /tmp/device_setup_lf.sh && sh /tmp/device_setup_lf.sh $REGEN_ARG; RC=\$?; rm -f /tmp/device_setup.sh /tmp/device_setup_lf.sh /tmp/.ssh_pw_input; exit \$RC"

echo ""
echo "Done! Connect with:"
echo "  ssh root@192.168.225.1"
echo "If SSH reports a changed host key, run first:"
echo "  ssh-keygen -R 192.168.225.1"

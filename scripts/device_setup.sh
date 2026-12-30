#!/bin/sh
# Runs directly on the JODU51741 ODU via ADB shell.
# Expects /tmp/dropbear_armhf.tar.gz (and optionally /tmp/dropbear.service and /tmp/.ssh_pw_input).
set -eu

BUNDLE="/tmp/dropbear_armhf.tar.gz"
UNIT_SRC="/tmp/dropbear.service"
UNIT_DST="/etc/systemd/system/dropbear.service"
PW_FILE="/tmp/.ssh_pw_input"
INSTALL_DIR="/foxusr/dropbear"
HOST_KEY="$INSTALL_DIR/dropbear_ed25519_host_key"
REGEN_KEY=0

if [ "${1:-}" = "--regen-key" ]; then
  REGEN_KEY=1
fi

if [ "$(id -u)" -ne 0 ]; then
  echo "ERROR: Root ADB shell required (current uid=$(id -u))." >&2
  exit 1
fi

if [ ! -f "$BUNDLE" ]; then
  echo "ERROR: Missing $BUNDLE" >&2
  exit 1
fi

# Check free space on /foxusr (require at least 2048 KB)
FREE_KB=$(df -k /foxusr | awk 'NR==2 {print $4}')
if [ -n "$FREE_KB" ] && [ "$FREE_KB" -lt 2048 ]; then
  echo "ERROR: Insufficient free space on /foxusr (${FREE_KB} KB free, need >= 2048 KB)." >&2
  exit 1
fi

echo "=== Extracting Dropbear bundle to $INSTALL_DIR ==="
mkdir -p "$INSTALL_DIR"
tar -xzf "$BUNDLE" -C "$INSTALL_DIR"
rm -f "$BUNDLE"
chown -R root:root "$INSTALL_DIR"
chmod 0755 "$INSTALL_DIR/dropbear" "$INSTALL_DIR/dropbearkey" "$INSTALL_DIR/dropbear.bin" "$INSTALL_DIR/dropbearkey.bin"

if [ ! -f "$HOST_KEY" ] || [ "$REGEN_KEY" -eq 1 ]; then
  echo "=== Generating ED25519 host key ==="
  rm -f "$HOST_KEY" "${HOST_KEY}.pub"
  "$INSTALL_DIR/dropbearkey" -t ed25519 -f "$HOST_KEY"
  chmod 0600 "$HOST_KEY"
else
  echo "=== Existing ED25519 host key found, keeping it ==="
  "$INSTALL_DIR/dropbearkey" -y -f "$HOST_KEY" | tail -n 2
fi

if [ ! -f "$UNIT_DST" ] && [ -f "$UNIT_SRC" ]; then
  echo "=== Installing dropbear.service ==="
  cp "$UNIT_SRC" "$UNIT_DST"
  chmod 0644 "$UNIT_DST"
fi
rm -f "$UNIT_SRC"

if [ -f "$PW_FILE" ]; then
  PW=$(cat "$PW_FILE")
  rm -f "$PW_FILE"
  if [ -n "$PW" ]; then
    echo "=== Updating root password in /etc/shadow ==="
    if [ ! -f /etc/shadow.bak ]; then
      cp -p /etc/shadow /etc/shadow.bak
    fi
    HASH=$(busybox cryptpw -m sha512 "$PW")
    case "$HASH" in
      \$6\$*) ;;
      *) echo "ERROR: Unexpected hash output from cryptpw." >&2; exit 1 ;;
    esac
    awk -F: -v OFS=: -v h="$HASH" '$1=="root"{$2=h} {print}' /etc/shadow > /etc/shadow.new
    OLD_LINES=$(wc -l < /etc/shadow)
    NEW_LINES=$(wc -l < /etc/shadow.new)
    if [ "$OLD_LINES" -ne "$NEW_LINES" ]; then
      rm -f /etc/shadow.new
      echo "ERROR: /etc/shadow line count mismatch ($OLD_LINES vs $NEW_LINES)." >&2
      exit 1
    fi
    MODE=$(stat -c '%a' /etc/shadow 2>/dev/null || echo 600)
    OWNER=$(stat -c '%u:%g' /etc/shadow 2>/dev/null || echo 0:0)
    chmod "$MODE" /etc/shadow.new
    chown "$OWNER" /etc/shadow.new
    mv /etc/shadow.new /etc/shadow
    echo "Root password updated (backup saved at /etc/shadow.bak)."
  fi
fi

echo "=== Enabling and restarting dropbear.service ==="
systemctl daemon-reload
systemctl enable dropbear.service
systemctl restart dropbear.service
sleep 2

echo "=== Verification ==="
echo "Service enabled : $(systemctl is-enabled dropbear.service 2>/dev/null || echo unknown)"
echo "Service active  : $(systemctl is-active dropbear.service 2>/dev/null || echo unknown)"
echo "Listening sockets:"
netstat -tln | grep ':22 ' || echo "WARNING: Port 22 not listening!"
df -h /foxusr
echo "=== Setup Complete ==="

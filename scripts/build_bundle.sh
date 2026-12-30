#!/bin/sh
# Reproducibly builds bundle/dropbear_armhf.tar.gz from official Alpine Linux v3.21 armv7 APKs.
set -eu

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
REPO_DIR="$(CDPATH= cd -- "$SCRIPT_DIR/.." && pwd)"
OUT_DIR="$REPO_DIR/bundle"
OUT_TAR="$OUT_DIR/dropbear_armhf.tar.gz"
BASE="https://dl-cdn.alpinelinux.org/alpine/v3.21/main/armv7"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

mkdir -p "$TMP/apks" "$TMP/root" "$TMP/stage/lib" "$OUT_DIR"

echo "=== Fetching Alpine v3.21 armv7 APKINDEX ==="
curl -fsSL "$BASE/APKINDEX.tar.gz" | tar -xzO APKINDEX > "$TMP/APKINDEX"

get_field() {
  pkg="$1"
  fld="$2"
  awk -v p="P:$pkg" -v f="$fld:" '
    $0 == p { inpkg=1; next }
    inpkg && $0 == "" { exit }
    inpkg && index($0, f) == 1 { print substr($0, length(f)+1); exit }
  ' "$TMP/APKINDEX"
}

for pkg in dropbear musl utmps-libs skalibs-libs zlib; do
  ver="$(get_field "$pkg" V)"
  if [ -z "$ver" ]; then
    echo "ERROR: Could not find package '$pkg' in APKINDEX" >&2
    exit 1
  fi
  apkfile="${pkg}-${ver}.apk"
  echo "Downloading $apkfile ..."
  curl -fsSL -o "$TMP/apks/$apkfile" "$BASE/$apkfile"
  tar -xzf "$TMP/apks/$apkfile" -C "$TMP/root" 2>/dev/null || true
done

echo "=== Staging isolated Dropbear bundle ==="
cp -a "$TMP/root/lib/ld-musl-armhf.so.1" "$TMP/stage/lib/"
cp -a "$TMP/root/lib/libc.musl-armv7.so.1" "$TMP/stage/lib/"
cp -a "$TMP/root/usr/lib/libskarnet.so.2.14"* "$TMP/stage/lib/"
cp -a "$TMP/root/usr/lib/libutmps.so.0.1"* "$TMP/stage/lib/"
cp -a "$TMP/root/usr/lib/libz.so.1"* "$TMP/stage/lib/"
cp -a "$TMP/root/usr/sbin/dropbear" "$TMP/stage/dropbear.bin"
cp -a "$TMP/root/usr/bin/dropbearkey" "$TMP/stage/dropbearkey.bin"

cat > "$TMP/stage/dropbear" <<'EOF'
#!/bin/sh
exec /foxusr/dropbear/lib/ld-musl-armhf.so.1 --library-path /foxusr/dropbear/lib /foxusr/dropbear/dropbear.bin "$@"
EOF
chmod 0755 "$TMP/stage/dropbear"

cat > "$TMP/stage/dropbearkey" <<'EOF'
#!/bin/sh
exec /foxusr/dropbear/lib/ld-musl-armhf.so.1 --library-path /foxusr/dropbear/lib /foxusr/dropbear/dropbearkey.bin "$@"
EOF
chmod 0755 "$TMP/stage/dropbearkey"

echo "=== Packing $OUT_TAR ==="
tar -czf "$OUT_TAR" -C "$TMP/stage" .

if command -v sha256sum >/dev/null 2>&1; then
  (cd "$OUT_DIR" && sha256sum dropbear_armhf.tar.gz > SHA256SUMS)
elif command -v shasum >/dev/null 2>&1; then
  (cd "$OUT_DIR" && shasum -a 256 dropbear_armhf.tar.gz > SHA256SUMS)
fi

echo "=== Done ==="
ls -lh "$OUT_TAR"
cat "$OUT_DIR/SHA256SUMS" 2>/dev/null || true

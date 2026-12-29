#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: build-appimage.sh [input.deb] [output.AppImage]

Converts a TurboCPP Linux .deb package into an AppImage.

Defaults:
  input.deb        ./TurboCPP-Linux-x64.deb
  output.AppImage  ./TurboCPP-<version>-<arch>.AppImage

Environment overrides:
  CACHE_DIR        Directory to cache downloaded appimagetool and runtime
                   (default: ${XDG_CACHE_HOME:-$HOME/.cache}/turbocpp-appimage)
EOF
}

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
  usage
  exit 0
fi

if [[ $# -gt 2 ]]; then
  usage >&2
  exit 1
fi

DEB_PATH="${1:-TurboCPP-Linux-x64.deb}"
OUT_PATH="${2:-}"
CACHE_DIR="${CACHE_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/turbocpp-appimage}"

if [[ ! -f "$DEB_PATH" ]]; then
  echo "Error: .deb file not found: $DEB_PATH" >&2
  exit 1
fi

for cmd in ar tar; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "Error: required command not found: $cmd" >&2
    exit 1
  fi
done

DEB_ABS="$(readlink -f "$DEB_PATH")"
WORKDIR="$(mktemp -d)"
trap 'rm -rf "$WORKDIR"' EXIT

echo "Extracting $DEB_PATH..."
mkdir -p "$WORKDIR/deb" "$WORKDIR/control" "$WORKDIR/AppDir"
ar -x --output="$WORKDIR/deb" "$DEB_ABS"

CONTROL_TAR="$(find "$WORKDIR/deb" -maxdepth 1 -name 'control.tar.*' | head -n 1)"
DATA_TAR="$(find "$WORKDIR/deb" -maxdepth 1 -name 'data.tar.*' | head -n 1)"

if [[ -z "$CONTROL_TAR" || -z "$DATA_TAR" ]]; then
  echo "Error: invalid .deb archive (missing control.tar.* or data.tar.*)" >&2
  exit 1
fi

tar -xf "$CONTROL_TAR" -C "$WORKDIR/control"
VERSION="$(awk -F': *' '/^Version:/ {print $2; exit}' "$WORKDIR/control/control" | tr -d '\r')"
DEB_ARCH="$(awk -F': *' '/^Architecture:/ {print $2; exit}' "$WORKDIR/control/control" | tr -d '\r')"

case "$DEB_ARCH" in
  amd64) APP_ARCH="x86_64" ;;
  arm64) APP_ARCH="aarch64" ;;
  *) APP_ARCH="$DEB_ARCH" ;;
esac

if [[ -z "$VERSION" ]]; then
  echo "Error: could not read Version from .deb control file" >&2
  exit 1
fi

if [[ -z "$OUT_PATH" ]]; then
  OUT_PATH="./TurboCPP-${VERSION}-${APP_ARCH}.AppImage"
fi
OUT_ABS="$(readlink -m "$OUT_PATH")"

echo "Unpacking data archive..."
APPDIR="$WORKDIR/AppDir"
tar -xf "$DATA_TAR" -C "$APPDIR"

if [[ ! -f "$APPDIR/opt/turbocpp/turbocpp" ]]; then
  echo "Error: expected binary not found at opt/turbocpp/turbocpp" >&2
  exit 1
fi

echo "Configuring AppDir..."
# Replace absolute /opt/turbocpp symlink with a relative one
rm -f "$APPDIR/usr/bin/turbocpp"
mkdir -p "$APPDIR/usr/bin"
ln -s ../../opt/turbocpp/turbocpp "$APPDIR/usr/bin/turbocpp"

# Ensure primary executables are marked executable
chmod 755 "$APPDIR/opt/turbocpp/turbocpp"
if [[ -f "$APPDIR/opt/turbocpp/runtime/dosbox/dosbox" ]]; then
  chmod 755 "$APPDIR/opt/turbocpp/runtime/dosbox/dosbox"
fi

# Create AppRun launcher
cat > "$APPDIR/AppRun" <<'EOF'
#!/bin/sh
set -eu
HERE="$(dirname "$(readlink -f "$0")")"
exec "$HERE/opt/turbocpp/turbocpp" "$@"
EOF
chmod 755 "$APPDIR/AppRun"

# Patch and install desktop file at AppDir root and usr/share/applications
DESKTOP_SRC="$(find "$APPDIR/usr/share/applications" -maxdepth 1 -name '*.desktop' | head -n 1)"
if [[ -z "$DESKTOP_SRC" ]]; then
  echo "Error: no .desktop file found in usr/share/applications/" >&2
  exit 1
fi
DESKTOP_NAME="$(basename "$DESKTOP_SRC")"
ICON_NAME="$(awk -F= '/^Icon=/ {print $2; exit}' "$DESKTOP_SRC" | tr -d '\r')"

sed \
  -e 's|^Exec=/usr/bin/turbocpp|Exec=turbocpp|' \
  -e '/^TryExec=/d' \
  -e '/^X-AppImage-Version=/d' \
  "$DESKTOP_SRC" > "$APPDIR/$DESKTOP_NAME"
printf 'X-AppImage-Version=%s\n' "$VERSION" >> "$APPDIR/$DESKTOP_NAME"
chmod 644 "$APPDIR/$DESKTOP_NAME"
cp "$APPDIR/$DESKTOP_NAME" "$DESKTOP_SRC"

# Copy icon to AppDir root and link .DirIcon
ICON_SRC="$(find "$APPDIR/usr/share/icons" -type f -name "${ICON_NAME}.png" | sort -V | tail -n 1)"
if [[ -z "$ICON_SRC" && -f "$APPDIR/opt/turbocpp/turbocpp.png" ]]; then
  ICON_SRC="$APPDIR/opt/turbocpp/turbocpp.png"
fi
if [[ -z "$ICON_SRC" ]]; then
  echo "Error: could not find PNG icon for Icon=${ICON_NAME}" >&2
  exit 1
fi

cp "$ICON_SRC" "$APPDIR/${ICON_NAME}.png"
chmod 644 "$APPDIR/${ICON_NAME}.png"
ln -sf "${ICON_NAME}.png" "$APPDIR/.DirIcon"

# Locate or download appimagetool and type2 runtime
APPIMAGETOOL_CMD=()
if command -v appimagetool >/dev/null 2>&1; then
  APPIMAGETOOL_CMD=("$(command -v appimagetool)")
else
  if ! command -v curl >/dev/null 2>&1; then
    echo "Error: appimagetool not found in PATH and curl is unavailable to download it" >&2
    exit 1
  fi

  mkdir -p "$CACHE_DIR"
  APPIMAGETOOL_BIN="$CACHE_DIR/appimagetool-${APP_ARCH}.AppImage"
  RUNTIME_BIN="$CACHE_DIR/runtime-${APP_ARCH}"

  if [[ ! -x "$APPIMAGETOOL_BIN" ]]; then
    echo "Downloading appimagetool (${APP_ARCH})..."
    curl -fSL -o "$APPIMAGETOOL_BIN.tmp" \
      "https://github.com/AppImage/appimagetool/releases/download/continuous/appimagetool-${APP_ARCH}.AppImage"
    chmod 755 "$APPIMAGETOOL_BIN.tmp"
    mv "$APPIMAGETOOL_BIN.tmp" "$APPIMAGETOOL_BIN"
  fi

  if [[ ! -f "$RUNTIME_BIN" ]]; then
    echo "Downloading AppImage runtime (${APP_ARCH})..."
    curl -fSL -o "$RUNTIME_BIN.tmp" \
      "https://github.com/AppImage/type2-runtime/releases/download/continuous/runtime-${APP_ARCH}"
    mv "$RUNTIME_BIN.tmp" "$RUNTIME_BIN"
  fi

  APPIMAGETOOL_CMD=("$APPIMAGETOOL_BIN" --appimage-extract-and-run --runtime-file "$RUNTIME_BIN")
fi

echo "Building $OUT_PATH..."
mkdir -p "$(dirname "$OUT_ABS")"
ARCH="$APP_ARCH" "${APPIMAGETOOL_CMD[@]}" "$APPDIR" "$OUT_ABS"

echo "Done: $OUT_PATH"

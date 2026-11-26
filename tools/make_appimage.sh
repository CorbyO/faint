#!/usr/bin/env bash
# Package the Nuitka standalone build in dist/run_faint.dist as an AppImage.
set -euo pipefail
project_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd -- "$project_dir"

dist_dir="$project_dir/dist/run_faint.dist"
if [[ ! -x "$dist_dir/faint" ]]; then
    echo "Missing $dist_dir/faint. Build the standalone bundle first: ./build.sh standalone" >&2
    exit 1
fi

version="$(sed -n 's/^version = "\(.*\)"/\1/p' "$project_dir/pyproject.toml")"
if [[ -z "$version" ]]; then
    echo "Could not read the version from pyproject.toml" >&2
    exit 1
fi
arch="${APPIMAGE_ARCH:-$(uname -m)}"
appdir="$project_dir/dist/faint.AppDir"
appimage_file="$project_dir/dist/Faint-${version}-${arch}.AppImage"

rm -rf -- "$appdir"
mkdir -p -- "$appdir/usr/lib" "$appdir/usr/share/applications" \
    "$appdir/usr/share/icons/hicolor/scalable/apps" "$appdir/usr/share/mime/packages"
# The bundle keeps the Nuitka tree layout so compiled data-file lookups still work.
cp -a -- "$dist_dir" "$appdir/usr/lib/faint"

cat > "$appdir/AppRun" <<'EOF'
#!/bin/sh
here="$(dirname "$(readlink -f "$0")")"
exec "$here/usr/lib/faint/faint" "$@"
EOF
chmod 755 "$appdir/AppRun"

cp -- "$project_dir/assets/faint.svg" "$appdir/io.github.faint.svg"
# .DirIcon must be a PNG; fall back to the SVG when no converter is available.
png_icon="$appdir/io.github.faint.png"
if command -v rsvg-convert >/dev/null 2>&1; then
    rsvg-convert -w 256 -h 256 "$appdir/io.github.faint.svg" -o "$png_icon" \
        || rm -f -- "$png_icon"
elif command -v magick >/dev/null 2>&1; then
    magick -background none "$appdir/io.github.faint.svg" -resize 256x256 "$png_icon" \
        || rm -f -- "$png_icon"
elif command -v convert >/dev/null 2>&1; then
    convert -background none "$appdir/io.github.faint.svg" -resize 256x256 "$png_icon" \
        || rm -f -- "$png_icon"
fi
if [[ -s "$png_icon" ]]; then
    ln -s io.github.faint.png "$appdir/.DirIcon"
else
    echo "warning: no SVG to PNG converter; .DirIcon will be an SVG" >&2
    rm -f -- "$png_icon"
    ln -s io.github.faint.svg "$appdir/.DirIcon"
fi
cp -- "$project_dir/assets/faint.svg" \
    "$appdir/usr/share/icons/hicolor/scalable/apps/io.github.faint.svg"
cp -- "$project_dir/assets/faint-mime.xml" \
    "$appdir/usr/share/mime/packages/io.github.faint.xml"
desktop_file="$appdir/io.github.faint.desktop"
cat > "$desktop_file" <<'EOF'
[Desktop Entry]
Type=Application
Name=Faint
Comment=Lightweight layered paint editor
Comment[ko]=가벼운 레이어 그림판
Exec=AppRun %F
Icon=io.github.faint
Terminal=false
Categories=Graphics;2DGraphics;RasterGraphics;
MimeType=image/png;image/jpeg;image/webp;image/bmp;image/gif;application/x-faint;
StartupNotify=true
EOF
echo "X-AppImage-Version=$version" >> "$desktop_file"
# appimagetool only looks for *.desktop at the AppDir root.
mkdir -p -- "$appdir/usr/share/applications"
ln -s -- ../../../io.github.faint.desktop "$appdir/usr/share/applications/io.github.faint.desktop"

appimagetool="${APPIMAGETOOL:-$project_dir/.build-tools/appimage/appimagetool-${arch}.AppImage}"
if [[ ! -f "$appimagetool" ]]; then
    mkdir -p -- "$(dirname -- "$appimagetool")"
    url="https://github.com/AppImage/appimagetool/releases/download/continuous/appimagetool-${arch}.AppImage"
    curl -fL --retry 3 -o "$appimagetool" "$url"
    chmod 755 "$appimagetool"
fi
runtime_args=()
if [[ "$appimagetool" == *.AppImage ]] && ! command -v fusermount3 >/dev/null 2>&1 \
    && ! command -v fusermount >/dev/null 2>&1; then
    # Containers without FUSE still work through the self-extraction runtime.
    runtime_args+=(--appimage-extract-and-run)
fi

ARCH="$arch" "$appimagetool" "${runtime_args[@]}" --no-appstream "$appdir" "$appimage_file"
echo "AppImage complete: $appimage_file"

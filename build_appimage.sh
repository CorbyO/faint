#!/usr/bin/env bash
# Convenience script to build Faint as an AppImage.
# Automatically uses generic Linux build (FAINT_KDE=0) since system PySide6
# is often unavailable or managed via Linuxbrew/containers.
set -euo pipefail
project_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
cd -- "$project_dir"

export FAINT_KDE="${FAINT_KDE:-0}"
exec "$project_dir/build.sh" appimage

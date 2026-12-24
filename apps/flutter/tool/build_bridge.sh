#!/bin/sh
set -eu

export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"

go_bin=${LOGFINDER_GO:-go}
if ! command -v "$go_bin" >/dev/null 2>&1; then
  echo "error: Go 1.23+ is required. Add go to PATH or set LOGFINDER_GO." >&2
  exit 1
fi

app_dir=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$app_dir/../.."

output="$TARGET_BUILD_DIR/$EXECUTABLE_FOLDER_PATH/logfinder-bridge"
work_dir=$(mktemp -d "${TEMP_DIR:-/tmp}/logfinder.XXXXXX")
trap 'rm -rf "$work_dir"' EXIT
mkdir -p "$(dirname "$output")"

set --
for arch in $ARCHS; do
  case "$arch" in
    arm64) go_arch=arm64 ;;
    x86_64) go_arch=amd64 ;;
    *) echo "error: unsupported macOS architecture: $arch" >&2; exit 1 ;;
  esac
  binary="$work_dir/$arch"
  GOOS=darwin GOARCH=$go_arch CGO_ENABLED=0 "$go_bin" build -trimpath -o "$binary" ./cmd/logfinder-bridge
  set -- "$@" "$binary"
done

case $# in
  0) echo "error: no target architecture configured" >&2; exit 1 ;;
  1) cp "$1" "$work_dir/logfinder-bridge" ;;
  *) xcrun lipo -create "$@" -output "$work_dir/logfinder-bridge" ;;
esac
codesign --force --sign "${EXPANDED_CODE_SIGN_IDENTITY:--}" --options runtime "$work_dir/logfinder-bridge"
mv -f "$work_dir/logfinder-bridge" "$output"

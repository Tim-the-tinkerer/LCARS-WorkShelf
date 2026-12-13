#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

app="LCARSWorkShelf.app"
configuration="release"
launch=true

for argument in "$@"; do
    case "$argument" in
        --no-launch) launch=false ;;
        --debug) configuration="debug" ;;
        -h|--help)
            echo "Usage: ./build-app.sh [--no-launch] [--debug]"
            exit 0
            ;;
        *)
            echo "Unknown option: $argument" >&2
            exit 2
            ;;
    esac
done

if [[ "$(uname -s)" != Darwin ]]; then
    echo "Build LCARS WorkShelf on a Mac with Xcode installed." >&2
    exit 1
fi

# Prefer the selected Xcode. Use the standard Xcode installation when only
# Command Line Tools are selected and no explicit developer directory is set.
if [[ -z "${DEVELOPER_DIR:-}" && -d /Applications/Xcode.app/Contents/Developer ]]; then
    selected_developer_dir="$(xcode-select -p 2>/dev/null || true)"
    if [[ ! -x "$selected_developer_dir/usr/bin/xcodebuild" ]]; then
        export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
    fi
fi
xcrun --sdk macosx --show-sdk-path >/dev/null

swift_build=(xcrun --sdk macosx swift build --configuration "$configuration")
echo "Building LCARS WorkShelf ($configuration)..."
"${swift_build[@]}" --product LCARSWorkShelf
bin_path="$("${swift_build[@]}" --show-bin-path)"

# Assemble and verify in a temporary directory before replacing a previous build.
staging_dir="$(mktemp -d "$PWD/.workshelf-build.XXXXXX")"
cleanup() {
    if [[ -e "$staging_dir/previous.app" && ! -e "$app" ]]; then
        if ! mv "$staging_dir/previous.app" "$app"; then
            echo "Previous build remains at $staging_dir/previous.app" >&2
            return
        fi
    fi
    rm -rf "$staging_dir"
}
trap cleanup EXIT
bundle="$staging_dir/$app"
resources="$bundle/Contents/Resources"
mkdir -p "$bundle/Contents/MacOS" "$resources"

install -m 755 "$bin_path/LCARSWorkShelf" "$bundle/Contents/MacOS/LCARSWorkShelf"
install -m 644 AppInfo.plist "$bundle/Contents/Info.plist"
install -m 644 Assets/AppIcon.icns "$resources/AppIcon.icns"
install -m 644 Dependencies/SwiftTerm/LICENSE "$resources/SwiftTerm-LICENSE.txt"
for resource_bundle in LCARSWorkShelf_LCARSFileManager SwiftTerm_SwiftTerm; do
    ditto "$bin_path/$resource_bundle.bundle" "$resources/$resource_bundle.bundle"
done

codesign --force --sign - --timestamp=none "$bundle"
codesign --verify --strict "$bundle"

if [[ -e "$app" ]]; then
    mv "$app" "$staging_dir/previous.app"
fi
mv "$bundle" "$app"

echo "Built $app"
if "$launch"; then
    open "$app"
fi

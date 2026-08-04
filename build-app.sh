#!/bin/zsh
set -euo pipefail

SCRIPT_DIR="${0:A:h}"
APP_NAME="Research Workbench"
APP_DIR="$SCRIPT_DIR/dist/$APP_NAME.app"
ZIP_PATH="$SCRIPT_DIR/dist/ResearchWorkbench-v0.2.2-arm64.zip"
CONTENTS="$APP_DIR/Contents"

cd "$SCRIPT_DIR"
swift build -c release --arch arm64

rm -rf "$APP_DIR"
rm -f "$ZIP_PATH"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources"
cp ".build/arm64-apple-macosx/release/ResearchWorkbench" "$CONTENTS/MacOS/ResearchWorkbench"
cp "$SCRIPT_DIR/Info.plist" "$CONTENTS/Info.plist"
cp "$SCRIPT_DIR/Assets/AppIcon.icns" "$CONTENTS/Resources/AppIcon.icns"
for language_dir in "$SCRIPT_DIR/Sources/ResearchWorkbench/Resources"/*.lproj; do
    ditto "$language_dir" "$CONTENTS/Resources/${language_dir:t}"
done
RESOURCE_BUNDLE="$SCRIPT_DIR/.build/arm64-apple-macosx/release/ResearchWorkbench_ResearchWorkbench.bundle"
if [[ -d "$RESOURCE_BUNDLE" ]]; then
    ditto "$RESOURCE_BUNDLE" "$CONTENTS/Resources/${RESOURCE_BUNDLE:t}"
fi
codesign --force --deep --sign - "$APP_DIR"
ditto -c -k --sequesterRsrc --keepParent "$APP_DIR" "$ZIP_PATH"

echo "$APP_DIR"
echo "$ZIP_PATH"

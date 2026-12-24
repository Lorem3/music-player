#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

APP="dist/铃豆.app"
ARCHS=(--arch arm64 --arch x86_64)

echo "==> 编译 release 版本"
swift build -c release "${ARCHS[@]}" --product MusicDownloader
BIN="$(swift build -c release "${ARCHS[@]}" --show-bin-path)/MusicDownloader"
for arch in arm64 x86_64; do
    lipo -archs "$BIN" | grep -qw "$arch" || { echo "缺少架构 $arch" >&2; exit 1; }
done

echo "==> 组装 $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/MusicDownloader"
cp scripts/Info.plist "$APP/Contents/Info.plist"

if [ -f "scripts/AppIcon.icns" ]; then
    cp scripts/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
    /usr/libexec/PlistBuddy -c "Add :CFBundleIconFile string AppIcon" "$APP/Contents/Info.plist" 2>/dev/null || true
fi

echo "==> 临时签名"
codesign --force --sign - "$APP"
codesign --verify --strict --deep "$APP"

echo "==> 完成: $ROOT/$APP"

VERSION=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")
ZIP="LingDou-$VERSION-macOS-universal.zip"
cd dist
ditto -c -k --norsrc --keepParent "铃豆.app" "$ZIP"
shasum -a 256 "$ZIP" > "$ZIP.sha256"
echo "==> $ZIP"

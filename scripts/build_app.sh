#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

# arm64 | x86_64 | universal（默认）。CI 按架构分别调用前两种。
TARGET="${1:-universal}"
case "$TARGET" in
    arm64|x86_64)
        ARCH_FLAGS=(--arch "$TARGET")
        LABEL="$TARGET"
        ;;
    universal)
        ARCH_FLAGS=(--arch arm64 --arch x86_64)
        LABEL="universal"
        ;;
    *)
        echo "用法: $0 [arm64|x86_64|universal]" >&2
        exit 2
        ;;
esac

APP="dist/铃豆.app"

echo "==> 编译 release（${LABEL}）"
swift build -c release "${ARCH_FLAGS[@]}" --product MusicDownloader
BIN="$(swift build -c release "${ARCH_FLAGS[@]}" --show-bin-path)/MusicDownloader"

if [ "$TARGET" = "universal" ]; then
    for arch in arm64 x86_64; do
        lipo -archs "$BIN" | grep -qw "$arch" || { echo "缺少架构 $arch" >&2; exit 1; }
    done
else
    got="$(lipo -archs "$BIN" | tr -s '[:space:]' ' ' | sed 's/^ //;s/ $//')"
    [ "$got" = "$TARGET" ] || { echo "架构不符: 期望 $TARGET，实际 $got" >&2; exit 1; }
fi

echo "==> 组装 $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/MusicDownloader"
cp scripts/Info.plist "$APP/Contents/Info.plist"

# VERSION 来自环境变量时写入包内版本，便于 tag 发布。接受 v1.2.3 或 1.2.3。
if [ -n "${VERSION:-}" ]; then
    VERSION="${VERSION#v}"
    if [[ ! "$VERSION" =~ ^[0-9]+(\.[0-9]+){0,2}$ ]]; then
        echo "VERSION 必须是 1、1.2 或 1.2.3，当前为: $VERSION" >&2
        exit 1
    fi
    /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $VERSION" "$APP/Contents/Info.plist"
fi

if [ -f "scripts/AppIcon.icns" ]; then
    cp scripts/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
    /usr/libexec/PlistBuddy -c "Add :CFBundleIconFile string AppIcon" "$APP/Contents/Info.plist" 2>/dev/null || true
fi

echo "==> 临时签名"
codesign --force --sign - "$APP"
codesign --verify --strict --deep "$APP"

echo "==> 完成: $ROOT/$APP"

VERSION=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")
ZIP="LingDou-$VERSION-macOS-$LABEL.zip"
cd dist
ditto -c -k --norsrc --keepParent "铃豆.app" "$ZIP"
shasum -a 256 "$ZIP" > "$ZIP.sha256"
echo "==> $ROOT/dist/$ZIP"

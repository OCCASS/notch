#!/bin/zsh

set -euo pipefail

PROJECT_ROOT="${0:A:h:h}"
BUILD_ROOT="$PROJECT_ROOT/build"
APP_PATH="$BUILD_ROOT/NotchDrop.app"
CONTENTS_PATH="$APP_PATH/Contents"
MACOS_PATH="$CONTENTS_PATH/MacOS"
RESOURCES_PATH="$CONTENTS_PATH/Resources"
FRAMEWORKS_PATH="$CONTENTS_PATH/Frameworks"
MODULE_CACHE_PATH="$BUILD_ROOT/ModuleCache"

if [[ -d "/Library/Developer/CommandLineTools/SDKs/MacOSX15.4.sdk" ]]; then
    MACOS_SDK="/Library/Developer/CommandLineTools/SDKs/MacOSX15.4.sdk"
else
    MACOS_SDK="$(xcrun --sdk macosx --show-sdk-path)"
fi

MACHINE_ARCH="$(uname -m)"

rm -rf "$APP_PATH"
mkdir -p "$MACOS_PATH" "$RESOURCES_PATH" "$FRAMEWORKS_PATH" "$MODULE_CACHE_PATH"

swiftc \
    -sdk "$MACOS_SDK" \
    -target "$MACHINE_ARCH-apple-macosx14.0" \
    -module-cache-path "$MODULE_CACHE_PATH" \
    -swift-version 5 \
    -O \
    "$PROJECT_ROOT"/Sources/NotchDrop/*.swift \
    -o "$MACOS_PATH/NotchDrop" \
    -framework AppKit \
    -framework SwiftUI \
    -framework Combine \
    -framework CryptoKit \
    -framework Network \
    -framework Security \
    -framework UniformTypeIdentifiers

cp "$PROJECT_ROOT/Packaging/Info.plist" "$CONTENTS_PATH/Info.plist"
cp "$PROJECT_ROOT/Resources/SystemNowPlaying.pl" "$RESOURCES_PATH/SystemNowPlaying.pl"

clang \
    -isysroot "$MACOS_SDK" \
    -target "$MACHINE_ARCH-apple-macosx14.0" \
    -dynamiclib \
    -fobjc-arc \
    -fvisibility=hidden \
    -framework Foundation \
    -install_name "@rpath/NotchDropMediaBridge.dylib" \
    "$PROJECT_ROOT/MediaBridge/NotchDropMediaBridge.m" \
    -o "$FRAMEWORKS_PATH/NotchDropMediaBridge.dylib"

codesign --force --sign - "$FRAMEWORKS_PATH/NotchDropMediaBridge.dylib"

ICON_PNG="$BUILD_ROOT/AppIcon-1024.png"
ICON_TIFFS_PATH="$BUILD_ROOT/AppIcon.tiffs"
ICON_CREATED=false
if command -v rsvg-convert >/dev/null 2>&1; then
    rsvg-convert -w 1024 -h 1024 "$PROJECT_ROOT/Packaging/AppIcon.svg" -o "$ICON_PNG"
    ICON_CREATED=true
elif command -v magick >/dev/null 2>&1; then
    magick -background none "$PROJECT_ROOT/Packaging/AppIcon.svg" -resize 1024x1024 "$ICON_PNG"
    ICON_CREATED=true
elif sips -s format png "$PROJECT_ROOT/Packaging/AppIcon.svg" --out "$ICON_PNG" >/dev/null 2>&1; then
    ICON_CREATED=true
fi

if [[ "$ICON_CREATED" == true ]]; then
    rm -rf "$ICON_TIFFS_PATH"
    mkdir -p "$ICON_TIFFS_PATH"
    for SIZE in 16 32 128 256 512 1024; do
        sips -z "$SIZE" "$SIZE" -s format tiff "$ICON_PNG" --out "$ICON_TIFFS_PATH/icon-$SIZE.tiff" >/dev/null
    done
    tiffutil -catnosizecheck \
        "$ICON_TIFFS_PATH/icon-16.tiff" \
        "$ICON_TIFFS_PATH/icon-32.tiff" \
        "$ICON_TIFFS_PATH/icon-128.tiff" \
        "$ICON_TIFFS_PATH/icon-256.tiff" \
        "$ICON_TIFFS_PATH/icon-512.tiff" \
        "$ICON_TIFFS_PATH/icon-1024.tiff" \
        -out "$ICON_TIFFS_PATH/AppIcon.tiff" >/dev/null
    # tiff2icns can race the final TIFF flush when a fresh app bundle is created.
    sleep 0.3
    if ! tiff2icns "$ICON_TIFFS_PATH/AppIcon.tiff" "$RESOURCES_PATH/AppIcon.icns" 2>/dev/null; then
        sleep 1
        tiff2icns "$ICON_TIFFS_PATH/AppIcon.tiff" "$RESOURCES_PATH/AppIcon.icns"
    fi
fi

codesign \
    --force \
    --deep \
    --sign - \
    --entitlements "$PROJECT_ROOT/Packaging/NotchDrop.entitlements" \
    "$APP_PATH"

echo "$APP_PATH"

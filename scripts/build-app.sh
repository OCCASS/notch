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

cp "$PROJECT_ROOT/Packaging/AppIcon.icns" "$RESOURCES_PATH/AppIcon.icns"

codesign \
    --force \
    --deep \
    --sign - \
    --entitlements "$PROJECT_ROOT/Packaging/NotchDrop.entitlements" \
    "$APP_PATH"

echo "$APP_PATH"

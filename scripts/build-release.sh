#!/usr/bin/env bash
set -euo pipefail

xcodebuild \
    -workspace Tocaia.xcworkspace \
    -onlyUsePackageVersionsFromResolvedFile \
    -scheme Tocaia \
    -configuration Release \
    -destination 'platform=macOS,arch=arm64' \
    -derivedDataPath build/Release \
    ONLY_ACTIVE_ARCH=YES \
    COMPILER_INDEX_STORE_ENABLE=NO \
    CODE_SIGNING_ALLOWED=NO \
    build

app=build/Release/Build/Products/Release/Tocaia.app
plist="$app/Contents/Info.plist"
[[ $(plutil -extract CFBundleIdentifier raw "$plist") == app.tocaia.Tocaia ]]
for key in NSMicrophoneUsageDescription NSAudioCaptureUsageDescription NSScreenCaptureUsageDescription; do
    [[ $(plutil -extract "$key" raw "$plist") =~ [^[:space:]] ]]
done
lipo -verify_arch arm64 "$app/Contents/MacOS/Tocaia"

if [[ -n ${RELEASE_TAG:-} ]]; then
    version=$(plutil -extract CFBundleShortVersionString raw "$plist")
    if [[ ! $RELEASE_TAG =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ || $RELEASE_TAG != "v$version" ]]; then
        echo "Expected tag v$version for this build." >&2
        exit 1
    fi
fi

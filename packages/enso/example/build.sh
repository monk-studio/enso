#!/bin/sh
# Builds the task list as a native app. Usage: example/build.sh mac | mac-test | ios
# mac-test also runs it: operates real controls like a user, and fails if any check does.
set -e
cd "$(dirname "$0")"
PATH=$PWD/../node_modules/.bin:$PATH
tsc -p ..
vite build -c vite.native.ts --logLevel warn

target=$1
flags="-swift-version 5 -O"
case $target in
  mac)      sdk=macosx; triple=arm64-apple-macos14.0 ;;
  mac-test) sdk=macosx; triple=arm64-apple-macos14.0; flags="$flags -D SELFTEST" ;;
  ios)      sdk=iphonesimulator; triple=arm64-apple-ios17.0-simulator ;;
  *) echo "Usage: $0 mac | mac-test | ios"; exit 1 ;;
esac

app=build/$target/Enso.app
rm -rf "$app"
case $target in
  ios) bin=$app; res=$app; plist=$app/Info.plist; mkdir -p "$app" ;;
  *)   bin=$app/Contents/MacOS; res=$app/Contents/Resources; plist=$app/Contents/Info.plist; mkdir -p "$bin" "$res" ;;
esac
cp build/js/app.js "$res/"
cat > "$plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>dev.enso.example.$target</string>
<key>CFBundleName</key><string>Tasks</string>
<key>CFBundleExecutable</key><string>Enso</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>NSHighResolutionCapable</key><true/>
<key>UILaunchScreen</key><dict/>
<key>UIApplicationSceneManifest</key><dict><key>UIApplicationSupportsMultipleScenes</key><false/></dict>
</dict></plist>
P
xcrun --sdk $sdk swiftc $flags -target $triple -o "$bin/Enso" ../native/*.swift main.swift SelfTest.swift
codesign --force --sign - "$app" 2>/dev/null
echo "packages/enso/example/$app"
[ "$target" != mac-test ] || SHOTS=$PWD/build "$bin/Enso" | awk '{ print } /^FAIL/ { bad = 1 } /^pass/ { good++ } END { exit bad || !good }'

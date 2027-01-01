#!/bin/sh
# Builds the task list as a native app. Usage: example/build.sh mac | mac-test | ios | ios-test | tv | tv-test
# mac-test takes orders from tasks.test.ts (see native/Driver.swift).
set -e
cd "$(dirname "$0")"
PATH=$PWD/../node_modules/.bin:$PATH
tsc -p ..
vite build -c vite.native.ts --logLevel warn

target=$1
family="<integer>1</integer><integer>2</integer>"
flags="-swift-version 5 -O -wmo -num-threads 8"
case $target in
  mac)      sdk=macosx; triple=arm64-apple-macos14.0 ;;
  mac-test) sdk=macosx; triple=arm64-apple-macos14.0; flags="$flags -D DRIVER" ;;
  ios)      sdk=iphonesimulator; triple=arm64-apple-ios26.0-simulator ;;
  ios-test) sdk=iphonesimulator; triple=arm64-apple-ios26.0-simulator; flags="$flags -D DRIVER" ;;
  tv)       sdk=appletvsimulator; triple=arm64-apple-tvos26.0-simulator; family="<integer>3</integer>" ;;
  tv-test)  sdk=appletvsimulator; triple=arm64-apple-tvos26.0-simulator; family="<integer>3</integer>"; flags="$flags -D DRIVER" ;;
  *) echo "Usage: $0 mac | mac-test | ios | ios-test | tv | tv-test"; exit 1 ;;
esac

app=build/$target/Enso.app
rm -rf "$app"
case $target in
  ios*|tv*) bin=$app; res=$app; plist=$app/Info.plist; mkdir -p "$app" ;;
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
<key>UIDeviceFamily</key><array>$family</array>
<key>UISupportedInterfaceOrientations~ipad</key><array><string>UIInterfaceOrientationPortrait</string><string>UIInterfaceOrientationPortraitUpsideDown</string><string>UIInterfaceOrientationLandscapeLeft</string><string>UIInterfaceOrientationLandscapeRight</string></array>
<key>UIApplicationSceneManifest</key><dict><key>UIApplicationSupportsMultipleScenes</key><false/></dict>
</dict></plist>
P
xcrun --sdk $sdk swiftc $flags -target $triple -o "$bin/Enso" ../native/*.swift main.swift
codesign --force --sign - "$app" 2>/dev/null
echo "packages/enso/example/$app"

#!/bin/sh
# Builds the apps for the simulator, optimized. Usage: build.sh [uikit | swiftui | enso | rn]...
set -e
cd "$(dirname "$0")"
mkdir -p build
xcrun --sdk iphonesimulator clang -O2 -dynamiclib -target arm64-apple-ios26.0-simulator shared/busy.c -o build/busy.dylib
codesign --force --sign - build/busy.dylib 2>/dev/null
make() { # name, sources...
  name=$1; shift
  app=build/$name.app; rm -rf "$app"; mkdir -p "$app"
  cat > "$app/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.monk-studio.bench.$name</string>
<key>CFBundleName</key><string>$name</string>
<key>CFBundleExecutable</key><string>app</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>UILaunchScreen</key><dict/>
<key>UIUserInterfaceStyle</key><string>Light</string>
<key>UIDeviceFamily</key><array><integer>1</integer></array>
<key>CADisableMinimumFrameDurationOnPhone</key><true/>
<key>UIApplicationSceneManifest</key><dict><key>UIApplicationSupportsMultipleScenes</key><false/></dict>
</dict></plist>
P
  xcrun --sdk iphonesimulator clang -O2 -target arm64-apple-ios26.0-simulator -c shared/born.c -o "build/$name.o"
  xcrun --sdk iphonesimulator swiftc -swift-version 5 -O -wmo -num-threads 8 -target arm64-apple-ios26.0-simulator -Xlinker -export_dynamic -o "$app/app" "build/$name.o" shared/Probe.swift "$@"
}
for name in ${@:-uikit swiftui enso rn}; do
  case $name in
    rn)
      # CocoaPods, which React Native's setup may start, stops in any other encoding
      export LANG=en_US.UTF-8
      (cd react-native && { [ -d node_modules ] || { npm ci --silent && npx react-native spm update --yes; }; } > /dev/null)
      xcodebuild -quiet -project react-native/ios/BenchRN.xcodeproj -scheme BenchRN -configuration Release -sdk iphonesimulator \
        -destination 'generic/platform=iOS Simulator' ARCHS=arm64 SYMROOT="$PWD/build/rn" OBJROOT="$PWD/build/rn-obj" build
      rm -rf build/rn.app; cp -R build/rn/Release-iphonesimulator/BenchRN.app build/rn.app
      echo build/rn.app; continue ;;
    enso)
      (cd enso && CI=true pnpm install --silent --frozen-lockfile && node_modules/.bin/vite build --logLevel warn)
      make enso ../packages/enso/native/*.swift enso/main.swift
      cp build/js/app.js build/enso.app/ ;;
    *) make "$name" shared/Songs.swift "$name/main.swift" ;;
  esac
  codesign --force --sign - "build/$name.app" 2>/dev/null
  echo "build/$name.app"
done

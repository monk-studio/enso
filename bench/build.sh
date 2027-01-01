#!/bin/sh
# Builds the apps for the simulator, optimized. Usage: build.sh [uikit | swiftui | enso | rn]...
# With TV=1 the grids for the Apple TV simulator instead, into build/tv: uikit, swiftui and enso
set -e
cd "$(dirname "$0")"
out=build; sdk=iphonesimulator; target=arm64-apple-ios26.0-simulator; family=1; look=Light; id=com.monk-studio.bench; entry=app/native.ts
if [ "$TV" ]; then out=build/tv; sdk=appletvsimulator; target=arm64-apple-tvos26.0-simulator; family=3; look=Dark; id=com.monk-studio.bench.tv; entry=app/tv.ts; fi
mkdir -p $out
xcrun --sdk $sdk clang -O2 -dynamiclib -target $target shared/busy.c -o $out/busy.dylib
codesign --force --sign - $out/busy.dylib 2>/dev/null
make() { # name, sources...
  name=$1; shift
  app=$out/$name.app; rm -rf "$app"; mkdir -p "$app"
  cat > "$app/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$id.$name</string>
<key>CFBundleName</key><string>$name</string>
<key>CFBundleExecutable</key><string>app</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>UILaunchScreen</key><dict/>
<key>UIUserInterfaceStyle</key><string>$look</string>
<key>UIDeviceFamily</key><array><integer>$family</integer></array>
<key>CADisableMinimumFrameDurationOnPhone</key><true/>
<key>UIApplicationSceneManifest</key><dict><key>UIApplicationSupportsMultipleScenes</key><false/></dict>
</dict></plist>
P
  xcrun --sdk $sdk clang -O2 -target $target -c shared/born.c -o "$out/$name.o"
  more=; if [ "$TV" ]; then more=$out/down.o; xcrun --sdk $sdk clang -O2 -fobjc-arc -target $target -c tv/down.m -o $more; fi
  xcrun --sdk $sdk swiftc -swift-version 5 -O -wmo -num-threads 8 -target $target -Xlinker -export_dynamic -o "$app/app" "$out/$name.o" $more shared/Probe.swift "$@"
}
for name in ${@:-uikit swiftui enso $([ "$TV" ] || echo rn)}; do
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
      (cd enso && CI=true pnpm install --silent --frozen-lockfile && ENTRY=$entry node_modules/.bin/vite build --logLevel warn)
      make enso ../packages/enso/native/*.swift enso/main.swift
      cp build/js/app.js $out/enso.app/ ;;
    *) main=$name/main.swift
      # Only a file of this name may have code of its own at the top
      if [ "$TV" ]; then mkdir -p "$out/$name"; cp "tv/$name.swift" "$out/$name/main.swift"; main=$out/$name/main.swift; fi
      make "$name" shared/Songs.swift "$main" ;;
  esac
  codesign --force --sign - "$out/$name.app" 2>/dev/null
  echo "$out/$name.app"
done

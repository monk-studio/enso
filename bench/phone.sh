#!/bin/sh
# Builds the apps for an iPhone, optimized and signed, into build/phone. Run build.sh first: what is not code is taken from there.
# Usage: PROFILE=<file>.mobileprovision phone.sh [uikit | swiftui | enso | rn]...
# The profile is a development one that covers com.monk-studio.bench.* and the iPhone; the key of one of its certificates has to be on this Mac.
set -e
cd "$(dirname "$0")"
out=build/phone
target=arm64-apple-ios26.0
mkdir -p build/phone

security cms -D -i "$PROFILE" -o "$out/profile.plist"
team=$(plutil -extract TeamIdentifier.0 raw "$out/profile.plist")
who=
i=0
while cert=$(plutil -extract "DeveloperCertificates.$i" raw "$out/profile.plist" 2>/dev/null); do
  hash=$(echo "$cert" | base64 -d | shasum | cut -c1-40 | tr a-f A-F)
  if security find-identity -v -p codesigning | grep -q "$hash"; then who=$hash; break; fi
  i=$((i + 1))
done
if [ -z "$who" ]; then echo "This Mac has no key for any certificate in the profile"; exit 1; fi

xcrun --sdk iphoneos clang -O2 -dynamiclib -target $target -install_name @rpath/busy.dylib shared/busy.c -o "$out/busy.dylib"
xcrun --sdk iphoneos clang -O2 -target $target -c shared/born.c -o "$out/born.o"

compile() { # name, sources...
  name=$1; shift
  mkdir -p "$out/$name.app"
  cp "build/$name.app/Info.plist" "$out/$name.app/"
  xcrun --sdk iphoneos swiftc -swift-version 5 -O -wmo -num-threads 8 -target $target -Xlinker -export_dynamic -o "$out/$name.app/app" "$out/born.o" shared/Probe.swift "$@"
}

for name in ${@:-uikit swiftui enso rn}; do
  case $name in
    rn)
      xcodebuild -quiet -project react-native/ios/BenchRN.xcodeproj -scheme BenchRN -configuration Release -sdk iphoneos \
        -destination 'generic/platform=iOS' ARCHS=arm64 CODE_SIGNING_ALLOWED=NO SYMROOT="$PWD/build/rn" OBJROOT="$PWD/build/rn-obj" build
      cp -R build/rn/Release-iphoneos/BenchRN.app/. "$out/rn.app" ;;
    enso)
      compile enso ../packages/enso/native/*.swift enso/main.swift
      cp build/enso.app/app.js "$out/enso.app/" ;;
    *) compile "$name" shared/Songs.swift "$name/main.swift" ;;
  esac
  app=$out/$name.app
  # An iPhone only loads what is signed and inside the app, so the counting thread comes along; run.mjs says when it is used
  mkdir -p "$app/Frameworks"
  cp "$out/busy.dylib" "$app/Frameworks/"
  cp "$PROFILE" "$app/embedded.mobileprovision"
  cat > "$out/$name.entitlements" <<P
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>application-identifier</key><string>$team.com.monk-studio.bench.$name</string>
<key>com.apple.developer.team-identifier</key><string>$team</string>
<key>get-task-allow</key><true/>
</dict></plist>
P
  for part in "$app"/Frameworks/*; do codesign --force --sign "$who" "$part" 2>/dev/null; done
  codesign --force --sign "$who" --entitlements "$out/$name.entitlements" --generate-entitlement-der "$app" 2>/dev/null
  echo "$app"
done

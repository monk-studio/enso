#!/bin/sh
# Builds the faulty app out of the framework as it is right now
set -e
cd "$(dirname "$0")"
app=build/Faulty.app
rm -rf "$app"; mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
bun build app.ts --format=iife --target=browser --minify --outfile="$app/Contents/Resources/app.js" >/dev/null
cat > "$app/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>dev.enso.faulty</string>
<key>CFBundleExecutable</key><string>Faulty</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>7</string>
<key>CFBundleShortVersionString</key><string>1.2</string>
</dict></plist>
P
# SELFTEST: keeps what it stores in the folder STORE names
xcrun swiftc -swift-version 5 -O -wmo -num-threads 8 -D SELFTEST -target arm64-apple-macos14.0 -o "$app/Contents/MacOS/Faulty" ../../node_modules/@monk-studio/enso/native/*.swift main.swift
codesign --force --sign - "$app" 2>/dev/null

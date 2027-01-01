#!/bin/sh
# Builds the Mac app with the test driver in it (native/Driver.swift) and runs the tests with APP set to it.
# An ID and storage of its own keep it apart from the real app. It is never sandboxed: macOS would ask about each new build.
set -e
out=$PWD/build/test # said to Xcode as SYMROOT and OBJROOT, because its own settings may win over -derivedDataPath
name=$(basename "$(echo *.xcodeproj)" .xcodeproj)
xcodebuild -quiet -project "$name.xcodeproj" -scheme "$name" -configuration Debug -destination "platform=macOS,arch=$(uname -m)" build \
  -derivedDataPath "$out" SYMROOT="$out" OBJROOT="$out/parts" \
  SWIFT_ACTIVE_COMPILATION_CONDITIONS='$(inherited) DRIVER' PRODUCT_BUNDLE_IDENTIFIER='$(inherited).test' \
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= ENABLE_APP_SANDBOX=NO
APP="$out/Debug/$name.app/Contents/MacOS/$name" exec node_modules/.bin/vitest run --testTimeout=${TEST_TIMEOUT:-60000} "$@"

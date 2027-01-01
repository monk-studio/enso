#!/bin/sh
# Builds the iPhone app with the test driver in it (native/PhoneDriver.swift) and runs the tests in a simulator of their own.
# IPAD=1 takes an iPad instead; SIMULATOR takes the one with that ID.
set -e
out=$PWD/build/test-ios
name=$(basename "$(echo *.xcodeproj)" .xcodeproj)
SIMULATOR=${SIMULATOR:-$(sh "$(dirname "$0")/simulator.sh" "${IPAD:+iPad}")}
xcodebuild -quiet -project "$name.xcodeproj" -scheme "$name" -configuration Debug -destination "id=$SIMULATOR" build \
  -derivedDataPath "$out" SYMROOT="$out" OBJROOT="$out/parts" \
  SWIFT_ACTIVE_COMPILATION_CONDITIONS='$(inherited) DRIVER' PRODUCT_BUNDLE_IDENTIFIER='$(inherited).test' CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM=
export SIMULATOR
APP="$out/Debug-iphonesimulator/$name.app" exec node_modules/.bin/vitest run --no-file-parallelism --testTimeout=${TEST_TIMEOUT:-60000} "$@"

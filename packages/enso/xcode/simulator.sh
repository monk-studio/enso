#!/bin/sh
# Prints the ID of a running simulator that is there only for tests, so nobody's own are touched. Usage: simulator.sh [iPhone | iPad]
# It is made the first time, on the newest iOS there is, and keeps running afterwards.
set -e
kind=${1:-iPhone}
id=$(xcrun simctl list devices available | sed -n "s/^ *Enso $kind (\([0-9A-F-]*\)).*/\1/p" | tail -1)
if [ -z "$id" ]; then
  runtime=$(xcrun simctl list runtimes iOS available | sed -n 's/.* - \(com[^ ]*\).*/\1/p' | tail -1)
  type=$(xcrun simctl list devicetypes | sed -n "s/^$kind.*Pro.*(\(com[^ )]*\)).*/\1/p" | tail -1)
  id=$(xcrun simctl create "Enso $kind" "$type" "$runtime")
fi
xcrun simctl bootstatus "$id" -b >&2
echo "$id"

#!/bin/sh
# Prints the ID of a running simulator that is there only for tests, so nobody's own are touched. Usage: simulator.sh [iPhone | iPad | TV]
# It is made the first time, on the newest iOS that runs on a Pro (27.1, say, is for the iPhone Duo alone), and keeps running afterwards.
set -e
kind=${1:-iPhone}
id=$(xcrun simctl list devices available | sed -n "s/^ *Enso $kind (\([0-9A-F-]*\)).*/\1/p" | tail -1)
if [ -z "$id" ]; then
  fitting=$(xcrun simctl list runtimes --json | node -e '
    const { runtimes } = JSON.parse(require("fs").readFileSync(0, "utf8")), tv = process.argv[1] === "TV", pro = tv ? /^Apple TV 4K .*generation\)$/ : new RegExp(`^${process.argv[1]}( \\d+)? Pro`)
    const pairs = runtimes.filter((one) => one.platform === (tv ? "tvOS" : "iOS") && one.isAvailable)
      .flatMap((one) => one.supportedDeviceTypes.filter((type) => pro.test(type.name)).slice(0, 1).map((type) => `${type.identifier} ${one.identifier}`))
    console.log(pairs.at(-1) ?? "")' "$kind")
  if [ -z "$fitting" ]; then echo "No system here runs on an $kind for tests. Add one in Xcode > Settings > Components" >&2; exit 1; fi
  id=$(xcrun simctl create "Enso $kind" $fitting)
  echo "Made the simulator Enso $kind. Its first start takes a minute or more" >&2
fi
xcrun simctl bootstatus "$id" -b > /dev/null
echo "$id"

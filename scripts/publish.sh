#!/bin/sh
# Puts the packages on npm, except those whose version is there already. Takes what npm publish takes, such as --dry-run.
# pnpm packs them, because only pnpm puts publishConfig.exports in place; npm sends them, because GitHub can do that without a token
set -e
cd "$(dirname "$0")/.."
for name in enso create-enso-app; do # new apps ask for this version of Enso, so it has to be there first
  version=$(node -p "require('./packages/$name/package.json').version")
  if [ "$(npm view "@monk-studio/$name@$version" version 2> /dev/null)" = "$version" ]; then echo "@monk-studio/$name $version is on npm already"; continue; fi
  pnpm --filter "@monk-studio/$name" pack --pack-destination "$PWD/build/npm" > /dev/null
  npm publish "build/npm/monk-studio-$name-$version.tgz" "$@"
done

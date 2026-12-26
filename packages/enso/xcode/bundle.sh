#!/bin/sh
# Xcode runs this on every build of an app: it bundles the TypeScript into app.js, inside the app.
cd "$SRCROOT" || exit 1
# Opened from the Dock, Xcode does not have the PATH your shell sets up, so this asks your shell
command -v node > /dev/null || PATH=$("${SHELL:-/bin/zsh}" -ilc 'printf "\n%s" "$PATH"' < /dev/null 2> /dev/null | tail -1)
command -v node > /dev/null || { echo "error: Node.js was not found, not even in the PATH of $SHELL"; exit 1; }
exec node_modules/.bin/vite build --mode native --logLevel warn --outDir "$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH"

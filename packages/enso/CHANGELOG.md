# Changelog

What an app has to change, and what it gets. Before 1.0, a new second number (0.2.0) can ask for changes in an app; a new third one (0.1.1) never does.

## 0.1.2

On the web:

- `password` hides what is typed, and looks like `input`. Until now it showed the password.
- `mono` and `selectable` on a text no longer stop the page from starting, and the color `clear` takes the color away again.
- The `width` and `height` of a box have its padding in them, as on macOS and iOS. A box with both gets smaller by its padding.

For tests:

`TEST_TIMEOUT=300000 pnpm test:ios` (or `test:mac`) gives each test that many milliseconds instead of a minute, for a slow Mac such as GitHub's.

## 0.1.1

The same packages as 0.1.0, and the first that GitHub tested and published by itself.

## 0.1.0

The first version on npm.

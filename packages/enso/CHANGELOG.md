# Changelog

What an app has to change, and what it gets. Before 1.0, a new second number (0.2.0) can ask for changes in an app; a new third one (0.1.1) never does.

## Unreleased

On iOS, `tabs` that open on another tab than the first now stay there. UIKit picked the first one by itself, and `onSelect` was told so.

On iOS, a sheet that closes while the keyboard is up no longer crashes the app.

## 0.2.2

Images kept on the device now take up at most 1 GB. Above that, the ones not seen for longest are deleted first.

## 0.2.1

On tvOS, going back a page gives the focus back to what had it there. At times the system put it on the first thing of the page instead.

## 0.2.0

On iOS, functions an app adds with `extend:` now always run on the main thread, also the ones JS calls while it starts. **To change:** one that JS needs an answer from that early has to say so, with `expose.atOnce("name", block)` instead of `expose("name", block)`, and has to work on any thread, as all of them had to until now. Enso reports one that should have.

Apps for tvOS 26, early: `@monk-studio/enso/tv` has the focus, the remote, covers and pages, and `TvHost` starts them. In tests, `focus` and `remote` do what someone with a remote does, and a node that has the focus says `focused`.

An `input` takes `submit`, what the key that ends typing says ("next", "go", "search"), and `expects: "email"`.

Text takes `weight: "medium"`.

On tvOS, `lift` also takes a number, how many points wider the focus makes something; `scale` says it as a factor, `swells` lets only the background grow, and `dims: false` keeps something that is off at full strength. `virtual` and `viewport` take `fades`, which lets what scrolls fade out at the top and the bottom, and `virtual` takes `top`.

`virtual` takes `spare`: how many rows exist above and below the ones in view.

An `image` with `fit` shows all of it, where it otherwise loses what sticks out of its place. On tvOS, a `cover` with `bleeds` reaches the left and right edges of the screen, `repeats` calls `onMove` again and again while a direction is held, and a `page` takes `titleColor`.

In native apps, `Http` also sends the headers `Shell.dress` (or `Dress.headers` in Swift) has for an address, as images and audio do. Those of the request itself win.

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

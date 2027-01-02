# Enso

The framework for building fast, robust iOS and macOS apps in TypeScript. The controls are the system's own, state lives in signals, components run once, and Effect's Scope takes care of lifecycle.

```ts
import { button, column, mount, signal, text } from "@monk-studio/enso"
import { bridge, launch, NativeHost } from "@monk-studio/enso/native"
import { Effect } from "effect"

const App = Effect.gen(function* () {
  const count = signal(0)
  return yield* column({ padding: 20, gap: 8 },
    text({ size: 28 }, () => `${count()}`),          // a function follows its signals, and only this spot updates
    button({ onPress: () => count.update((n) => n + 1) }, "Add one"),
  )
})

launch(mount(App, bridge.root), NativeHost)
```

There is a complete example in `example/`: `app.ts` is a task list shared by all three platforms, and `native.ts` and `web.ts` are the entry points.

## What is in it

| Import from | What you get |
| --- | --- |
| `@monk-studio/enso` | Signals, components, lists, paging, and the controls every platform has |
| `…/kit` | Controls macOS and iOS share: long lists, menus, sliders, sheets, images and more; `custom` plugs in an app's own |
| `…/mac` | `…/kit`, and what only macOS has: the toolbar, windows, the menu bar, a sidebar, two parts with a line to drag in between, an input of several lines |
| `…/phone` | `…/kit`, and what only iOS has: tabs, pages, a drawer that stays, cards, the bar above the tabs, alerts |
| `…/tv` | `…/kit`, and what only tvOS has: the focus, the buttons of the remote, covers, pages, alerts. Early: see below |
| `…/system` | Interfaces to the system: network, storage, UserDefaults, iCloud's key-value store, files in the app, keychain, database, files, links, sharing, notifications |
| `…/native`, `…/dom` | The native and web implementations; import them only in entry files |
| `…/fetch-http` | The network on top of `fetch`, for the web |
| `…/faults` | What a report of an unexpected error looks like |
| `…/testing`, `…/testing-native`, `…/testing-system` | An app running in memory, a test driver for the real app, and fake system capabilities |
| `native/*.swift` | The native side: startup, bridge, layout, controls. Compiled together with the app's own Swift |
| `xcode/*.sh` | What an app's Xcode project runs: bundling the TypeScript, and testing the real Mac and iPhone apps |

The web has only the basic controls so far. What is in `…/kit`, `…/mac` and `…/phone` does not exist there yet.

The native side needs macOS 14 or iOS 26. Give a size a name (`size: "small"`) rather than a number and each platform uses its own.

On iOS, text follows the text size chosen in Settings once the app's `screen` has an `onScale`. That tells it how much larger text is now, for whatever has a height of its own, such as the rows of a list.

On tvOS (26 or later, early), whatever has an `onPress` can have the focus, and the system moves it. `onFocus` tells when it comes and goes, `focus` asks for it, and `group` lets it into a part of the screen from anywhere beside it. A box with `onMove` gets the directions itself, for a picture frame or a game; `onExit` and `onPlayPause` are the other two buttons. There are no tabs, drawers, pull to refresh, sharing or clipboard there, and what `system` stores can be emptied by the system while the app is not running. An app starts with `TvHost` in place of `PhoneHost`. `create-enso-app` does not make one yet.

Between the framework and a platform there are only four operations: create, set a property, insert, remove (`HostOps` in `src/render.ts`).

## Using it in an app

```bash
pnpm create @monk-studio/enso-app my-app
```

That sets up everything ([`create-enso-app`](../create-enso-app)). TypeScript and Swift come in one package, so they always fit together: `pnpm update --latest @monk-studio/enso` brings both, and [the changelog](CHANGELOG.md) says what an app has to change.

The app's Xcode project lists the folder `node_modules/@monk-studio/enso/native` beside the app's own `native`, and compiles both into one module. So there is no CocoaPods, no Swift package and nothing generated, and the app's Swift uses Enso's without an `import`. A build phase runs `xcode/bundle.sh`, which puts the TypeScript into the app as `app.js`.

pnpm takes a new version of anything only once it is a day old, and `pnpm update` says nothing about one it holds back. An app that wants Enso's at once says so in its `pnpm-workspace.yaml`:

```yaml
minimumReleaseAgeExclude:
  - "@monk-studio/*"
```

The app's `main.swift` is one line; the window, the menus and the scene are in `native/App.swift`:

```swift
EnsoApp(size: CGSize(width: 480, height: 560)).run()
```

`edgeToEdge: true` takes the content up to the top of a Mac window, behind its buttons, for one with a `sidebar`; `example/window.ts` is one.

`controls:` and `extend:` add the app's own controls and functions. The functions always run on the main thread. JS starts before there is a window, and what it asks of them until then is done once there is one; one that has to answer earlier is exposed with `expose.atOnce`, and works on any thread. An app that needs another window, such as one with the system's own sidebar in it, starts a `Bridge` itself.

Purchases and asking for a rating are not in Enso, so an app that wants them adds them with `extend:`. Whatever an app links to is loaded at every launch, and StoreKit is large: in the simulator it takes 1.4 seconds.

When a Mac app quits, every Scope is closed first. An iOS app in the background can be ended without a word, and then no Scope is: save whatever has to survive in `Shell.resting`, which runs each time the app leaves the screen. The simulated computer in `…/testing-system` leaves the screen with `shell.rest()`.

An Enso version can replace an app that was written in SwiftUI: keep the bundle id, and Enso takes over the scene that iOS remembers from the old version. (Replacing a UIKit app has not been tried.) Check that by installing the new build over the old one; a fresh install does not show it.

To work on Enso and an app at once, give the app this folder instead of a version: `"@monk-studio/enso": "file:../enso/packages/enso"`. It then uses the sources as they are, without a build. With pnpm, the files in its `node_modules/@monk-studio/enso` are hard links: what an editor saves in place here is there at once. After a new file, or a tool that replaces files, run `pnpm update @monk-studio/enso`; `pnpm install`, even with `--force`, does not notice.

With npm instead of pnpm, the app's `.npmrc` needs `install-links=true`: by default npm makes a symlink, and that leaves two copies of `effect`. After a change here, neither `npm install` nor `npm update` notices, so delete `node_modules/@monk-studio/enso` and install again.

## When something goes wrong

An error the code expects is in the type of its Effect and gets handled there. Everything else is a bug, and becomes a report: JS and Swift alike, as the same structured data (`Report` in `src/faults.ts`).

| Kind | What happened | What the app does |
| --- | --- | --- |
| `start` | The app could not start | Shows nothing |
| `build` | A part of the UI, or a row of a list, could not be built | That part stays empty |
| `update` | A property that follows signals could not be computed | Keeps the old value until the next change |
| `event`, `task`, `callback` | A handler, a background Effect, or something the system calls later threw | Goes on |
| `bridge` | Swift was handed something it does not understand | Skips it and goes on |
| `exception` | AppKit caught an Objective-C exception | Goes on |
| `crash` | The app died | Reports it the next time it starts |

A native app keeps its reports on disk, in the folder `faults`, until [the server](../enso-server) has them. Nothing leaves the device before `main.swift` says where to:

```swift
EnsoApp(server: URL(string: "https://…")).run()
```

An app that starts a `Bridge` itself calls `Faults.start(server:)` first thing.

On the web, `launch` takes the address as its third argument.

Reports leave out addresses, file paths' user names and long identifiers (`scrub`). The same fault is reported the 1st, 10th, 100th time and so on. To read the stack of a crash, use the binary it came from: `atos -o MyApp.app/Contents/MacOS/MyApp -offset 0x…`; for JS, build with a source map and keep it.

Not covered yet: an app that hangs without crashing, and a rejected promise nobody handles in a native app (JavaScriptCore has no public way to hear of it; Effects are not affected).

## Adding a control

If only one app needs it, keep it in that app: write a Swift class that implements `Control`, register it as `bridge.controls["name"]`, and get it in TypeScript with `custom("name")`.

If every app could use it, add it here: write the class and a `case` for it in `native/Mac.swift` and `native/Phone.swift`, then declare its properties in `src/kit.ts`; or in `src/mac.ts` or `src/phone.ts`, if only one of the two will ever have it. `Control` asks for three things:

- `flex`: layout information, managed by the framework;
- `set(key, value)`: receives one property; return `false` for one it does not know;
- `natural(maxWidth)`: the size it would like to be.

## Checking

```bash
pnpm check && pnpm test
```

```bash
pnpm test:web
```

```bash
pnpm test:mac
```

```bash
pnpm test:ios
pnpm test:tv
```

The last ones run the same scenarios on the real thing: `example/tasks.test.ts` everywhere, `example/web.test.ts` in the Chrome on your computer for what only a browser can tell, `example/phone.test.ts` for tabs, pages and sheets, `example/tv.test.ts` for the focus and the remote of an Apple TV, `example/drawer.test.ts` for a drawer over other content, links and the text size, `example/window.test.ts` for a Mac window with a sidebar. iOS runs in a simulator that `xcode/simulator.sh` makes for this alone; `DEVICE=iPad pnpm test:ios` takes an iPad. They press what a finger would hit, but do not move one: try a new gesture by hand too. `pnpm dev` serves the web version (the task list is at `/tasks.html`).

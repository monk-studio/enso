# Enso

One TypeScript codebase, with native controls on the web, macOS and iOS. State lives in signals, components run once, and Effect's Scope takes care of lifecycle.

```ts
import { button, column, mount, signal, text } from "@monk-studio/enso"
import { bridge, NativeHost } from "@monk-studio/enso/native"
import { Effect } from "effect"

const App = Effect.gen(function* () {
  const count = signal(0)
  return yield* column({ padding: 20, gap: 8 },
    text({ size: 28 }, () => `${count()}`),          // a function follows its signals, and only this spot updates
    button({ onPress: () => count.update((n) => n + 1) }, "Add one"),
  )
})

mount(App, bridge.root).pipe(Effect.andThen(Effect.never), Effect.scoped, Effect.provide(NativeHost), Effect.runFork)
```

There is a complete example in `example/`: `app.ts` is a task list shared by all three platforms, and `native.ts` and `web.ts` are the entry points.

## What is in it

| Import from | What you get |
| --- | --- |
| `@monk-studio/enso` | Signals, components, lists, paging, and the controls every platform has |
| `…/mac` | Controls only macOS has: long lists, menus, panels, sliders and more; `custom` plugs in an app's own |
| `…/system` | Interfaces to the system: network, storage, keychain, database, files, notifications, in-app purchases |
| `…/native`, `…/dom` | The native and web implementations; import them only in entry files |
| `…/testing`, `…/testing-native`, `…/testing-system` | An app running in memory, a test driver for the real app, and fake system capabilities |
| `native/*.swift` | The native side: bridge, layout, controls. Compiled together with the app's own Swift |

The web has only the basic controls so far. What is in `…/mac` does not exist on the web or iOS yet.

Between the framework and a platform there are only four operations: create, set a property, insert, remove (`HostOps` in `src/render.ts`).

## Using it in another project

```json
"dependencies": { "@monk-studio/enso": "file:~/@monk-studio/enso", "effect": "^4.2.2" }
```

- The project's `.npmrc` needs `install-links=true`, which copies the package in just as if it had been published. By default npm makes a symlink, and that leaves two copies of `effect`.
- After a change here, neither `npm install` nor `npm update` notices. Delete `node_modules/@monk-studio/enso` and install again. In Finer Mac that is `npm run enso`, and its tests fail if you forget.
- To build a native app, pass `node_modules/@monk-studio/enso/native/*.swift` to `swiftc` along with the app's own Swift. `example/main.swift` shows what an entry point looks like.

## Adding a control

If only one app needs it, keep it in that app: write a Swift class that implements `Control`, register it as `bridge.controls["name"]`, and get it in TypeScript with `custom("name")`.

If every app could use it, add it here: write the class and a `case` for it in `native/Mac.swift`, then declare its properties in `src/mac.ts`. `Control` asks for three things:

- `flex`: layout information, managed by the framework;
- `set(key, value)`: receives one property; return `false` for one it does not know;
- `natural(maxWidth)`: the size it would like to be.

## Checking

```bash
npm run check && npm test
```

```bash
npm run test:mac
```

The second one builds a real Mac app and operates it like a user would. `example/build.sh ios` builds for iOS, and `npm run dev` serves the web version (the task list is at `/tasks.html`).

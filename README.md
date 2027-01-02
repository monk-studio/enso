<img src="design/logo-3d/icon.png" width="128" height="128" alt="">

# Enso

**The framework for building fast, robust iOS and macOS apps in TypeScript.**

- **Fast**: the controls are UIKit's and AppKit's own. State lives in [signals](https://github.com/tc39/proposal-signals), so a change updates only the spot that shows it.
- **Robust**: a whole app can be tested in memory, with no simulator. [Effect](https://effect.website) puts the errors you expect in the types and cleans up after every component; the ones nobody expected become structured reports.

```ts
import { button, column, signal, text } from "@monk-studio/enso"
import { Effect } from "effect"

export const App = Effect.gen(function* () {
  const count = signal(0)
  return yield* column({ padding: 24, gap: 12 },
    text({ id: "count" }, () => `Count: ${count()}`), // only this text updates
    button({ id: "add", onPress: () => count.update((n) => n + 1) }, "Add one"),
  )
})
```

The same test operates it in memory, within milliseconds, and the real app on a Mac or in the iPhone simulator:

```ts
await ui.press("add")
await until(ui, "one more", (t) => findNode(t, "count")?.text === "Count: 1")
```

Enso is not at 1.0 yet: it runs our own apps, and its API still changes. What an app has to change is in the [changelog](packages/enso/CHANGELOG.md).

## Starting an app

From wherever it should go (it needs Node.js, pnpm and Xcode 27 or later):

```bash
pnpm create @monk-studio/enso-app my-app
```

That makes an app for iOS and macOS with an Xcode project and tests. Enso's Swift comes in the same npm package as its TypeScript, and Xcode compiles it as part of the app. So there is no CocoaPods and no Swift package to set up: after `pnpm install` the project builds, and `pnpm update --latest` brings a new Enso.

[The framework's README](packages/enso) has the rest: what is in it, adding your own Swift, and what happens when something goes wrong.

## How fast it is

The same list of 10,000 songs, made four times, on an iPhone 17 Pro. Shorter is better.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="bench/chart-dark.svg">
  <img src="bench/chart-light.svg" width="880" alt="Bars for CPU, missed frames, main thread per frame, memory and launch. Enso is about level with UIKit, and ahead of SwiftUI and React Native's FlatList while scrolling.">
</picture>

[All the numbers](bench), how they were measured, and what to know about them.

## Other platforms

iOS and macOS come first. Apps for tvOS are possible too, but early. In a browser, an app runs if it keeps to the basic controls.

## Working on Enso

| Package | What it is |
| --- | --- |
| [`packages/enso`](packages/enso) | The framework |
| [`packages/create-enso-app`](packages/create-enso-app) | Starts a new app |
| [`packages/enso-server`](packages/enso-server) | The server for all the apps: takes in their error reports. Runs on Cloudflare |

```bash
pnpm install
```

```bash
pnpm check && pnpm lint && pnpm test
```

```bash
pnpm test:web
```

```bash
pnpm test:mac
```

```bash
pnpm test:ios && pnpm test:tv
```

`test:web` operates a real page in the Chrome on your computer, without a window. `test:mac` builds real Mac apps and operates them, including one that crashes on purpose and one that was only just created, which it also tries on an iPhone. The last ones do it in simulators made for that alone.

GitHub runs these only for a release, so run them here before pushing.

### Releasing

`enso` and `create-enso-app` always have the same version, and TypeScript and Swift are in one package, so nothing can come apart.

1. Say what changed in [`packages/enso/CHANGELOG.md`](packages/enso/CHANGELOG.md), under the new version.
2. Set the version, commit, and push the tag:

```bash
pnpm --filter @monk-studio/enso --filter @monk-studio/create-enso-app exec npm version X.Y.Z --no-git-tag-version
```

```bash
git commit -am "Enso X.Y.Z" && git tag vX.Y.Z && git push origin main vX.Y.Z
```

[The rest](.github/workflows/release.yml) happens on GitHub: every test but `test:tv`, the real Mac and iPhone apps too, then npm and the release page. npm trusts that file, so there is no token to keep. A package that is not on npm yet has to get there once by hand, with `npm login` and `sh scripts/publish.sh`, and then be told whom to trust:

```bash
npm trust github @monk-studio/enso --repo monk-studio/enso --file release.yml --allow-publish
```

## License

[MIT](LICENSE)

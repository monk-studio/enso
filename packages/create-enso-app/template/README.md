# __NAME__

Built on [Enso](https://github.com/monk-studio/enso). It needs Node.js, pnpm and, for the native app, Xcode 27 or later.

```bash
pnpm install
```

| | |
| --- | --- |
| `pnpm dev` | The web version |
| `open "__NAME__.xcodeproj"` | The Mac and iPhone app. Choose which next to the Run button; every build bundles the TypeScript too |
| `pnpm check && pnpm lint && pnpm test` | Types, lint, and the app operated in memory |
| `pnpm test:mac`, `pnpm test:ios` | The same tests on the real app: on this Mac, and in a simulator made for it (`IPAD=1` for an iPad) |
| `pnpm update --latest @monk-studio/enso` | The newest Enso, its Swift included. `CHANGELOG.md` in `node_modules/@monk-studio/enso` says what an app has to change |

## What is where

- `app/`: the TypeScript. `app.ts` is the app, `native.ts` and `web.ts` start it.
- `native/`: Swift and the icon. Files put here are part of the app without further ado.
- `Info.plist`: only what Xcode does not fill in by itself.
- `test/`: one set of tests, for the app in memory and the real one.

## Before the first release

- Bundle ID: if it still begins with `com.example`, choose your own in Xcode, under Signing & Capabilities. It cannot change once the app is out.
- Icon: `native/Assets.xcassets`.
- Signing: choose the team in Xcode, under Signing & Capabilities. The Mac App Store also wants App Sandbox there, with outgoing connections if the app uses the network.

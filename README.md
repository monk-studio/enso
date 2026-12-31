<img src="design/logo-3d/icon.png" width="128" height="128" alt="">

# Enso

**The framework for building fast, robust iOS and macOS apps in TypeScript.**

- **Fast**: the controls are UIKit's and AppKit's own. State lives in [signals](https://github.com/tc39/proposal-signals), so a change updates only the spot that shows it.
- **Robust**: a whole app can be tested in memory, with no simulator. [Effect](https://effect.website) puts the errors you expect in the types and cleans up after every component; the ones nobody expected become structured reports.

That is where it is going. Today it is at 0.1: it runs our own apps, and its API still changes without notice.

| Package | What it is |
| --- | --- |
| [`packages/enso`](packages/enso) | The framework |
| [`packages/create-enso-app`](packages/create-enso-app) | Starts a new app for iOS and macOS, with an Xcode project and tests |
| [`packages/enso-server`](packages/enso-server) | The server for all the apps: takes in their error reports. Runs on Cloudflare |

To start a new app, from wherever it should go:

```bash
pnpm dlx "git+ssh://git@github.com/monk-studio/enso.git#main&path:/packages/create-enso-app" my-app
```

To work on what is here:

```bash
pnpm install
```

```bash
pnpm check && pnpm lint && pnpm test
```

```bash
pnpm test:mac
```

The last one builds real Mac apps and operates them, including one that crashes on purpose and one that was only just created.

## The web

An app that keeps to the basic controls also runs in a browser. iOS and macOS come first.

## License

[MIT](LICENSE)

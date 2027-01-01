<img src="design/logo-3d/icon.png" width="128" height="128" alt="">

# Enso

**The framework for building fast, robust iOS and macOS apps in TypeScript.**

- **Fast**: the controls are UIKit's and AppKit's own. State lives in [signals](https://github.com/tc39/proposal-signals), so a change updates only the spot that shows it.
- **Robust**: a whole app can be tested in memory, with no simulator. [Effect](https://effect.website) puts the errors you expect in the types and cleans up after every component; the ones nobody expected become structured reports.

That is where it is going. Today it is at 0.1: it runs our own apps, and its API still changes. What an app has to change is in the [changelog](packages/enso/CHANGELOG.md).

| Package | What it is |
| --- | --- |
| [`packages/enso`](packages/enso) | The framework |
| [`packages/create-enso-app`](packages/create-enso-app) | Starts a new app for iOS and macOS, with an Xcode project and tests |
| [`packages/enso-server`](packages/enso-server) | The server for all the apps: takes in their error reports. Runs on Cloudflare |

To start a new app, from wherever it should go (it needs Node.js, pnpm and Xcode 27):

```bash
pnpm create @monk-studio/enso-app my-app
```

To work on what is here:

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

`test:web` operates a real page in the Chrome on your computer, without a window. The last one builds real Mac apps and operates them, including one that crashes on purpose and one that was only just created.

## Releasing

`enso` and `create-enso-app` always have the same version, and TypeScript and Swift are in one package, so nothing can come apart.

1. Say what changed in [`packages/enso/CHANGELOG.md`](packages/enso/CHANGELOG.md), under the new version.
2. Set the version, commit, and push the tag:

```bash
pnpm --filter @monk-studio/enso --filter @monk-studio/create-enso-app exec npm version 0.2.0 --no-git-tag-version
```

```bash
git commit -am "Enso 0.2.0" && git tag v0.2.0 && git push origin main v0.2.0
```

[The rest](.github/workflows/release.yml) happens on GitHub: every test, the real Mac and iPhone apps too, then npm and the release page. npm trusts that file, so there is no token to keep. A package that is not on npm yet has to get there once by hand, with `npm login` and `sh scripts/publish.sh`, and then be told whom to trust:

```bash
npm trust github @monk-studio/enso --repo monk-studio/enso --file release.yml --allow-publish
```

## The web

An app that keeps to the basic controls also runs in a browser. iOS and macOS come first.

## License

[MIT](LICENSE)

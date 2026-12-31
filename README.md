<img src="design/logo-3d/icon.png" width="128" height="128" alt="">

# Enso

A UI framework built on signals and [Effect](https://effect.website): one TypeScript codebase, with native controls on macOS and iOS. It is at 0.1: it runs our own apps, and its API still changes without notice. The web has only the basic controls so far.

| Package | What it is |
| --- | --- |
| [`packages/enso`](packages/enso) | The UI framework: one TypeScript codebase, with native controls on the web, macOS and iOS |
| [`packages/create-enso-app`](packages/create-enso-app) | Starts a new app: web, macOS and iOS, with an Xcode project and tests |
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

## License

[MIT](LICENSE)

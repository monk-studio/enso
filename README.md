# Enso

| Package | What it is |
| --- | --- |
| [`packages/enso`](packages/enso) | The UI framework: one TypeScript codebase, with native controls on the web, macOS and iOS |
| [`packages/abbey`](packages/abbey) | What all the apps come back to: takes in their error reports. Runs on Cloudflare |

```bash
pnpm install
```

```bash
pnpm check && pnpm lint && pnpm test
```

```bash
pnpm test:mac
```

The last one builds real Mac apps and operates them, including one that crashes on purpose.

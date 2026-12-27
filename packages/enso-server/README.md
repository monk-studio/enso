# enso-server

The server for apps made with Enso. They report here what went wrong, and updates and usage statistics will have their place here too. One server serves all apps.

Cloudflare Workers and D1. The list of apps is in the database, so a new app needs one command and no deploy.

## Deploying

```bash
pnpm run deploy
```

The first time, it asks you to log in to Cloudflare, creates the database, writes its id into `wrangler.jsonc` (commit that), and prints the address. Every time, it brings the database up to date. Then, for each app:

```bash
pnpm enso-server add com.example.app "Example"
```

In the app, give the framework the address; see [Enso's README](../enso/README.md#when-something-goes-wrong). It is the only thing an app needs to know: each thing the server does has its own path below it.

## Looking

```bash
pnpm enso-server
```

shows all apps and how they have been this week. `pnpm enso-server com.example.app` lists the problems of one, `pnpm enso-server 3f9a0c1b2d4e` shows one of them with its stack. This goes through your Cloudflare login: the server itself has no address for reading anything.

## What it takes in

`POST /v1/faults` with `{ "reports": [ … ] }`, all from one app. What a report looks like is defined by `Report` in [`packages/enso/src/faults.ts`](../enso/src/faults.ts).

| Answer | Meaning for the app |
| --- | --- |
| 200, 400, 413 | Done, or never going to work: forget them |
| 403 | This app is not on the list (yet): try again later |
| 429, 5xx | Too much, or something is wrong here: try again later |

- Reports with the same cause make one problem, across versions and builds. Reports are deleted after 90 days.
- One sender may make 10 requests a minute, all copies of one app together 600. So an app that goes wild does not get in the way of the others.
- The sender's address is only used to count, and not stored.

## Adding something it does

A file in `src` with its own path in `src/worker.ts`, and a migration in `migrations`. Refer to the table `apps`, so it is separate for each app from the start.

## Trying it here

`pnpm dev` runs everything on this machine; add `--local` to `pnpm enso-server` to look into that database. The tests use the same runtime: `pnpm test` for the server, `pnpm test:mac` for a real app that breaks in every way and reports to it.

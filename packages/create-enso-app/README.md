# create-enso-app

```bash
pnpm create @monk-studio/enso-app my-app
```

It needs Node.js, pnpm and, for the native app, Xcode 27 or later. This makes the folder `my-app`: one app for the web, macOS and iOS, an Xcode project that needs no further setup, and tests that run in memory, on the real Mac app and on the real iPhone app.

| Option | |
| --- | --- |
| `--name "My App"` | What people see, in any language. Otherwise it comes from the folder's name |
| `--id com.example.app` | Bundle ID. Otherwise `com.example.<folder>`, to be changed before the first release |
| `--enso file:/path/to/enso/packages/enso` | Another copy of Enso, to work on both at once |
| `--no-install` | Only write the files |

## The template

`template/` is the app as it will be, with `__NAME__`, `__SLUG__`, `__ID__` and `__ENSO__` where the names go.

- `project.xcproj` is Xcode's JSON project format, so a new app needs Xcode 27 or later. It is short enough to write by hand. [xcode-project-format](https://github.com/apple/xcode-project-format) describes it and becomes useful once something here has to change projects that already exist, such as adding a widget. It does not check references: it reads files that Xcode then refuses to open.
- A setting should not be there both plain and with `[config=Debug]`: the plain one wins. Write one for each configuration.
- What every app shares belongs in `packages/enso` (`native/App.swift`, `xcode/`), not in the template: that way apps get it by updating Enso.

## Checking

`pnpm test` checks what gets written. `pnpm test:mac` packs both packages as npm would get them, creates an app from those, runs its own checks and tests, and operates the real Mac and iPhone apps.

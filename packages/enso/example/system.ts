// What the system services say when there is nothing to say: null, everywhere. And what a function of the app's own in main.swift has answered.

import { Effect } from "effect"
import { column, text } from "@monk-studio/enso"
import { Bundled, Cloud, Defaults, Secrets, Storage } from "@monk-studio/enso/system"

export const systemDemo = (own: string) => Effect.gen(function* () {
  const storage = yield* Storage, secrets = yield* Secrets, defaults = yield* Defaults, cloud = yield* Cloud, bundled = yield* Bundled
  const nothing = { storage: storage.load("nothing"), secrets: secrets.load("nothing"), defaults: defaults.load("nothing"), cloud: cloud.load("nothing"), bundled: bundled.read("nothing.txt") }
  storage.save("something", "kept")
  return yield* column({ grow: 1, padding: 20, gap: 14, align: "center", justify: "center" },
    ...Object.entries(nothing).map(([name, value]) => text({ id: name }, `${name}: ${JSON.stringify(value)}`)),
    text({ id: "something" }, `something: ${JSON.stringify(storage.load("something"))}`),
    text({ id: "own" }, own))
})

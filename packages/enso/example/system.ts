// What the system services say when there is nothing to say: null, everywhere. And what a function of the app's own in main.swift has answered, and which headers a request gets.

import { Effect } from "effect"
import { column, signal, text } from "@monk-studio/enso"
import { Bundled, Cloud, Defaults, Http, Secrets, Shell, Storage } from "@monk-studio/enso/system"

/** echo: an address that answers with the headers it was sent */
export const systemDemo = (own: string, echo?: string | null) => Effect.gen(function* () {
  const storage = yield* Storage, secrets = yield* Secrets, defaults = yield* Defaults, cloud = yield* Cloud, bundled = yield* Bundled
  const nothing = { storage: storage.load("nothing"), secrets: secrets.load("nothing"), defaults: defaults.load("nothing"), cloud: cloud.load("nothing"), bundled: bundled.read("nothing.txt") }
  storage.save("something", "kept")
  const sent = signal("")
  if (echo) {
    const http = yield* Http, shell = yield* Shell
    shell.dress(() => ({ "x-key": "dressed", "x-both": "dressed" }))
    yield* Effect.forkScoped(Effect.match(http.send({ method: "GET", url: echo, headers: { "x-both": "own" } }), { onSuccess: ({ body }) => sent.set(body), onFailure: ({ detail }) => sent.set(detail) }))
  }
  return yield* column({ grow: 1, padding: 20, gap: 14, align: "center", justify: "center" },
    ...Object.entries(nothing).map(([name, value]) => text({ id: name }, `${name}: ${JSON.stringify(value)}`)),
    text({ id: "something" }, `something: ${JSON.stringify(storage.load("something"))}`),
    text({ id: "own" }, own), text({ id: "sent" }, sent))
})

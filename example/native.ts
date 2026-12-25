import { bridge, NativeHost } from "@monk-studio/enso/native"
import { Effect, Layer } from "effect"
import { mount } from "@monk-studio/enso"
import { App, Storage } from "./app"

const NativeStorage = Layer.succeed(Storage, {
  platform: bridge.platform,
  load: Effect.sync(() => bridge.load("tasks")),
  save: (data) => Effect.sync(() => bridge.save("tasks", data)),
})

mount(App, bridge.root).pipe(
  Effect.andThen(Effect.never), Effect.scoped, Effect.provide([NativeHost, NativeStorage]), Effect.runFork,
)

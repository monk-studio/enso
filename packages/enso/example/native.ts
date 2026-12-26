import { bridge, launch, NativeHost } from "@monk-studio/enso/native"
import { Effect, Layer } from "effect"
import { mount } from "@monk-studio/enso"
import { App, Storage } from "./app"

const NativeStorage = Layer.succeed(Storage, {
  platform: bridge.platform,
  load: Effect.sync(() => bridge.load("tasks")),
  save: (data) => Effect.sync(() => bridge.save("tasks", data)),
})

launch(mount(App, bridge.root), Layer.merge(NativeHost, NativeStorage))

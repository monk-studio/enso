import { bridge, launch, NativeHost, PhoneHost } from "@monk-studio/enso/native"
import { Effect, Layer } from "effect"
import { mount } from "@monk-studio/enso"
import { App, Storage } from "./app"
import { phoneDemo } from "./phone"

const NativeStorage = Layer.succeed(Storage, {
  platform: bridge.platform,
  load: Effect.sync(() => bridge.load("tasks")),
  save: (data) => Effect.sync(() => bridge.save("tasks", data)),
})

if (bridge.env("DEMO") === "phone") launch(mount(phoneDemo(), bridge.root), PhoneHost)
else launch(mount(App, bridge.root), Layer.merge(NativeHost, NativeStorage))

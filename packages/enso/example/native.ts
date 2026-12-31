import { bridge, launch, MacHost, NativeHost, NativeSystem, PhoneHost } from "@monk-studio/enso/native"
import { Effect, Layer } from "effect"
import { mount } from "@monk-studio/enso"
import { App, Storage } from "./app"
import { drawerDemo } from "./drawer"
import { phoneDemo } from "./phone"
import { systemDemo } from "./system"
import { windowDemo } from "./window"

const NativeStorage = Layer.succeed(Storage, {
  platform: bridge.platform,
  load: Effect.sync(() => bridge.load("tasks")),
  save: (data) => Effect.sync(() => bridge.save("tasks", data)),
})

const demo = bridge.env("DEMO")
if (demo === "phone") launch(mount(phoneDemo(), bridge.root), PhoneHost)
else if (demo === "drawer") launch(mount(drawerDemo, bridge.root), Layer.merge(PhoneHost, NativeSystem))
else if (demo === "system") launch(mount(systemDemo((globalThis as unknown as { readonly __native: { readonly upper: (text: string) => string } }).__native.upper("own")), bridge.root), Layer.merge(NativeHost, NativeSystem))
else if (demo === "window") launch(mount(windowDemo, bridge.root), MacHost)
else launch(mount(App, bridge.root), Layer.merge(NativeHost, NativeStorage))

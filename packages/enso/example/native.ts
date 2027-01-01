import { bridge, launch, MacHost, NativeHost, NativeSystem, PhoneHost, TvHost } from "@monk-studio/enso/native"
import { Effect, Layer } from "effect"
import { mount } from "@monk-studio/enso"
import { App, Storage } from "./app"
import { drawerDemo } from "./drawer"
import { phoneDemo } from "./phone"
import { systemDemo } from "./system"
import { tvDemo } from "./tv"
import { windowDemo } from "./window"

const NativeStorage = Layer.succeed(Storage, {
  platform: bridge.platform,
  load: Effect.sync(() => bridge.load("tasks")),
  save: (data) => Effect.sync(() => bridge.save("tasks", data)),
})

const demo = bridge.env("DEMO")
if (demo === "phone") launch(mount(phoneDemo(), bridge.root), PhoneHost)
else if (demo === "tv" || (demo === null && bridge.platform === "tvOS")) launch(mount(tvDemo(), bridge.root), TvHost)
else if (demo === "drawer") launch(mount(drawerDemo, bridge.root), Layer.merge(PhoneHost, NativeSystem))
else if (demo === "system") {
  const own = (globalThis as unknown as { readonly __native: { readonly upper: (text: string) => string; readonly tell: () => void } }).__native
  own.tell()
  launch(mount(systemDemo(own.upper("own"), bridge.env("ECHO")), bridge.root), Layer.merge(NativeHost, NativeSystem))
}
else if (demo === "window") launch(mount(windowDemo, bridge.root), MacHost)
else launch(mount(App, bridge.root), Layer.merge(NativeHost, NativeStorage))

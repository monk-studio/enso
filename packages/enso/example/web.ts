import { Effect, Layer } from "effect"
import { DomHost, launch } from "@monk-studio/enso/dom"
import { mount } from "@monk-studio/enso"
import { App, Storage } from "./app"

const WebStorage = Layer.succeed(Storage, {
  platform: "Web",
  load: Effect.sync(() => localStorage.getItem("tasks")),
  save: (data) => Effect.sync(() => localStorage.setItem("tasks", data)),
})

launch(mount(App, document.querySelector("#app")!), Layer.merge(DomHost, WebStorage))

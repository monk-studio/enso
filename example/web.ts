import { Effect, Layer } from "effect"
import { DomHost } from "@monk-studio/enso/dom"
import { mount } from "@monk-studio/enso"
import { App, Storage } from "./app"

const WebStorage = Layer.succeed(Storage, {
  platform: "Web",
  load: Effect.sync(() => localStorage.getItem("tasks")),
  save: (data) => Effect.sync(() => localStorage.setItem("tasks", data)),
})

mount(App, document.querySelector("#app")!).pipe(
  Effect.andThen(Effect.never), Effect.scoped, Effect.provide([DomHost, WebStorage]), Effect.runFork,
)

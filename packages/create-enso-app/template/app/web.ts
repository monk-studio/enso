// Where the web version starts
import { mount } from "@monk-studio/enso"
import { DomHost, launch } from "@monk-studio/enso/dom"
import { App } from "./app"

launch(mount(App, document.querySelector("#app")!), DomHost)

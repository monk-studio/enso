// Where the Mac and iPhone app starts
import { mount } from "@monk-studio/enso"
import { bridge, launch, NativeHost } from "@monk-studio/enso/native"
import { App } from "./app"

launch(mount(App, bridge.root), NativeHost)

import { mount, signal } from "@monk-studio/enso"
import { bridge, launch, TvHost } from "@monk-studio/enso/native"
import { line, panel, rowsOf, screen, virtual } from "@monk-studio/enso/tv"
import { songs } from "../../shared/songs"

const all = signal(songs()), shown = rowsOf(all)

const Grid = screen({ scheme: "dark" }, panel({ grow: 1, background: "#000000" },
  virtual({ rows: () => shown, minWidth: 400, height: () => 240, gap: 40 }, (song) =>
    panel({ grow: 1, padding: 24, gap: 4, radius: 20, justify: "end", background: () => song()?.color ?? "clear", label: () => song()?.title ?? "", onPress: () => {} },
      line({ size: 29, weight: "semibold", color: "#FFFFFF", text: () => song()?.title ?? "" }),
      line({ size: 23, color: "#FFFFFFB3", text: () => song()?.artist ?? "" })))))

launch(mount(Grid, bridge.root), TvHost)

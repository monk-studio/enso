import { column, mount, signal } from "@monk-studio/enso"
import { bridge, launch, PhoneHost } from "@monk-studio/enso/native"
import { bar, line, panel, rowsOf, screen, virtual } from "@monk-studio/enso/phone"
import { songs } from "../../shared/songs"

const all = signal(songs()), shown = rowsOf(all)

const List = screen({}, virtual({ height: () => 64, rows: () => shown }, (song) =>
  bar({ grow: 1, padding: [0, 16], gap: 12 },
    panel({ width: 44, height: 44, radius: 8, align: "center", justify: "center", background: () => song()?.color ?? "clear" },
      line({ size: 17, weight: "semibold", color: "#FFFFFF", text: () => song()?.letter ?? "" })),
    column({ grow: 1, gap: 2 },
      line({ size: 17, text: () => song()?.title ?? "" }),
      line({ size: 13, color: "secondary", text: () => song()?.artist ?? "" })),
    line({ size: 13, color: "secondary", text: () => song()?.time ?? "" }))))

launch(mount(List, bridge.root), PhoneHost)

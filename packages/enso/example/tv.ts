// What tvOS adds, in one small app: a picture frame that takes the whole remote, and settings where the focus moves from one thing to the next.

import { button, column, each, input, signal, spacer, text, toggle, when } from "@monk-studio/enso"
import { bar, cover, line, overlay, page, panel, rowsOf, screen, slider, stack, viewport, virtual } from "@monk-studio/enso/tv"

const colors = ["#31456B", "#6B3145", "#2F5D50", "#7A5A2B"] as const

export const tvDemo = () => {
  const at = signal(0), info = signal(true), guide = signal(true), playing = signal(true), settings = signal(false)
  const albums = Array.from({ length: 500 }, (_, key) => ({ key, name: `Album ${key + 1}` })), chosen = signal<ReadonlySet<number>>(new Set([0]))
  const shuffle = signal(false), seconds = signal(6), side = signal("Photos"), open = signal<ReadonlyArray<"albums" | "more">>([]), looking = signal("")
  const speed = signal("Slow"), name = signal(""), city = signal(""), typing = signal(""), to = signal(""), sent = signal("")
  const turn = (by: number) => at.update((n) => n + by)

  const frame = panel({
    id: "frame", label: "Photo", grow: 1, lift: false, focus: true, background: () => colors[((at() % 4) + 4) % 4],
    onPress: () => (guide() ? guide.set(false) : info.update((on) => !on)),
    onMove: (to) => {
      if (guide()) return guide.set(false)
      if (to === "left") turn(-1)
      if (to === "right") turn(1)
      if (to === "up") settings.set(true)
    },
    onPlayPause: () => playing.update((on) => !on),
    onExit: () => guide.set(false), keepsExit: guide,
  })

  const choice = (name: string) =>
    bar({ id: `side-${name}`, padding: [18, 28], radius: 14, background: () => (side() === name ? "accent" : "card"), label: name, onPress: () => side.set(name) }, line({ text: name }), spacer())
  const first = page({ id: "settings-page", title: "Settings" },
    bar({ belowToolbar: true, padding: 40, gap: 80, align: "start" },
      panel({ id: "sides", width: 420, gap: 24, group: true }, choice("Photos"), choice("Clock"), choice("Weather")),
      panel({ id: "options", grow: 1, gap: 28, group: true, onFocus: (on) => looking.set(on ? "options" : "") },
        spacer(),
        bar({ height: 80, gap: 24 }, line({ grow: 1, text: () => `${side()}: shuffle` }), toggle({ id: "shuffle", label: "Shuffle", value: shuffle, onChange: (on) => shuffle.set(on) })),
        bar({ height: 80, gap: 24 }, line({ id: "seconds-text", grow: 1, text: () => `${seconds()} seconds` }), slider({ id: "seconds", label: "Seconds", width: 500, value: seconds, max: 20, onChange: (to) => seconds.set(to) })),
        button({ id: "albums", onPress: () => open.set(["albums"]) }, "Albums"),
        button({ id: "more", onPress: () => open.set(["more"]) }, "More"),
        text({ id: "looking", color: "secondary", size: "small" }, () => `Focus in: ${looking() || "sides"}`))))
  const grid = page({ id: "albums-page", title: "Albums" },
    virtual({ id: "albums-list", rows: () => rowsOf(() => albums), minWidth: 380, height: () => 200, gap: 48, padding: 60 }, (album) => {
      const on = signal(false)
      return panel({
        id: () => `album-${album()?.key ?? ""}`, label: () => album()?.name ?? "", grow: 1, padding: 24, radius: 20, justify: "end", selected: () => chosen().has(album()?.key ?? -1),
        background: () => (on() ? "#FFFFFF" : colors[(album()?.key ?? 0) % 4]), onFocus: (now) => on.set(now),
        onPress: () => { const next = new Set(chosen()), { key } = album()!; if (!next.delete(key)) next.add(key); chosen.set(next) },
      }, line({ text: () => `${chosen().has(album()?.key ?? -1) ? "✓ " : ""}${album()?.name ?? ""}`, color: () => (on() ? "#000000" : "#FFFFFF") }))
    }))

  const entry = (id: string, value: typeof name, submit: "next" | "go", then: () => void) => input({
    id, value, placeholder: id, height: 70, submit, focus: () => to() === id, onInput: (text) => value.set(text), onFocus: (on) => typing.set(on ? id : ""), onSubmit: then,
  })
  // The focus starts on the one chosen, which is not the first
  const more = page({ id: "more-page", title: "More" }, viewport({ id: "more-rows", grow: 1 }, column({ gap: 20, padding: [0, 300] },
    ...["Fast", "Medium", "Slow", "Slower"].map((one) => bar({ id: `speed-${one}`, label: one, height: 66, padding: [0, 20], radius: 33, background: "#333333", lift: 8, swells: [4, 0], focus: speed() === one, onPress: () => speed.set(one) }, line({ text: one }))),
    bar({ id: "off", label: "Off", height: 66, background: "#333333", enabled: false, dims: false, onPress: () => {} }, line({ text: "Not now" })),
    entry("name", name, "next", () => to.set("city")), entry("city", city, "go", () => { sent.set(`${name()} in ${city()}`); to.set("speed-Fast") }),
    text({ id: "typing" }, () => `Typing: ${typing() || "nothing"}`), text({ id: "sent" }, sent),
    ...Array.from({ length: 8 }, (_, i) => bar({ id: `extra-${i}`, label: `Extra ${i}`, height: 100, background: "card", onPress: () => {} }, line({ text: `Extra ${i}` }))))))

  return screen({ awake: true, scheme: "dark" },
    frame,
    overlay({ padding: 80 },
      column({ gap: 12, justify: "end" },
        when(info, () => text({ id: "info", size: "title", weight: "semibold" }, () => `Photo ${at() + 1}`)),
        text({ id: "state", color: "secondary" }, () => (playing() ? "Playing" : "Paused")))),
    when(guide, () => column({ padding: 200, justify: "center", align: "center", background: "#000000B0" }, text({ id: "guide", size: "large" }, "← → photos · ↑ settings · Select info"))),
    when(settings, () => cover({ id: "settings", title: "Settings", background: "#101014", onClose: () => settings.set(false) },
      stack({ onBack: (left) => open.set(open().slice(0, left - 1)) }, first, each(open, (one) => one, (one) => (one() === "albums" ? grid : more))))))
}

// Everything iOS adds, in one small app: tabs, pages, a mini player, sheets, a question, and lists that pull, swipe and reorder.

import { button, each, input, row, signal, spacer, text, toggle, when } from "@monk-studio/enso"
import { accessory, alert, bar, iconButton, image, line, page, pane, panel, screen, slider, stack, tab, tabs, rowsOf, virtual } from "@monk-studio/enso/phone"

interface Place { readonly key: number; readonly name: string }

export const phoneDemo = (count = 10_000) => {
  const places = signal<ReadonlyArray<Place>>(Array.from({ length: count }, (_, key) => ({ key, name: `Place ${key + 1}` })))
  const plan = signal<ReadonlyArray<Place>>(Array.from({ length: 12 }, (_, key) => ({ key, name: `Stop ${key + 1}` })))
  const on = signal("places"), open = signal<ReadonlyArray<number>>([]), playing = signal<string | undefined>(undefined)
  const sheet = signal<"player" | "about" | "settings" | undefined>(undefined), asking = signal<number | undefined>(undefined)
  const part = signal("sound"), loading = signal(false), at = signal(30), starred = signal(false), loud = signal(false), wide = signal(false), note = signal("")
  const saved = signal(plan())
  const nameOf = (key: number) => places().find((p) => p.key === key)?.name ?? ""
  const drop = (key: number) => { places.set(places().filter((p) => p.key !== key)); open.set(open().filter((k) => k !== key)) }

  const shown = rowsOf(places), stops = rowsOf(plan)

  const list = virtual({
    id: "places-list", height: () => 56, rows: () => shown,
    refresh: { on: loading, start: () => { loading.set(true); setTimeout(() => loading.set(false), 300) } },
  }, (place) =>
    bar({
      id: () => `place-${place()?.key ?? ""}`, padding: 16, gap: 12, grow: 1, label: () => place()?.name ?? "",
      onPress: () => open.set([place()!.key]),
      menu: () => [{ title: "Play", symbol: "play", onSelect: () => playing.set(place()!.name) }, { title: "-" }, { title: "Remove", symbol: "trash", danger: true, onSelect: () => asking.set(place()!.key) }],
      swipe: () => [{ title: "Remove", symbol: "trash", danger: true, onSelect: () => drop(place()!.key) }, { title: "Play", symbol: "play", onSelect: () => playing.set(place()!.name) }],
    }, image({ source: "symbol:mappin.circle.fill", color: "accent", size: 22, width: 28, height: 28 }), line({ grow: 1, text: () => place()?.name ?? "" })))

  const detail = (key: number, depth: number) =>
    page({
      id: `detail-${depth}`, title: () => nameOf(key),
      actions: () => [{ id: `star-${depth}`, symbol: starred() ? "star.fill" : "star", label: "Star", onPress: () => starred.set(!starred()) },
        { id: `more-${depth}`, symbol: "ellipsis", label: "More", menu: () => [{ title: "Remove", danger: true, onSelect: () => asking.set(key) }] }],
    }, panel({ belowToolbar: true, padding: 20, gap: 12 },
      text({ size: 28, weight: "bold" }, () => nameOf(key)),
      bar({ id: `next-${depth}`, padding: 12, background: "card", radius: 10, onPress: () => open.set([...open(), key + 1]), label: "Next one" }, line({ text: "Next one" })),
      bar({ id: `play-${depth}`, padding: 12, background: "card", radius: 10, onPress: () => playing.set(nameOf(key)), label: "Play" }, line({ text: "Play" }))))

  const moving = virtual({
    id: "plan-list", height: () => 52, rows: () => stops,
    keyed: {
      of: (p) => p.key, find: (key) => plan().findIndex((p) => p.key === key),
      onMove: (key, before) => {
        const moved = plan().find((p) => p.key === key)!, rest = plan().filter((p) => p.key !== key), i = rest.findIndex((p) => p.key === before)
        plan.set(i < 0 ? [...rest, moved] : rest.toSpliced(i, 0, moved))
      },
    },
  }, (stop) =>
    bar({ grow: 1, padding: 8, gap: 12 }, line({ grow: 1, id: () => `stop-${stop()?.key ?? ""}`, text: () => stop()?.name ?? "" }),
      panel({ grip: true, id: () => `grip-${stop()?.key ?? ""}`, padding: 6, label: "Move" }, image({ source: "symbol:line.3.horizontal", color: "secondary", size: 17, width: 24, height: 24 }))))

  return screen({ accent: "purple", onWide: (now) => wide.set(now) },
    tabs({ id: "tabs", selected: on, onSelect: (id) => on.set(id) },
      tab({ id: "places", title: "Places", symbol: "map" },
        stack({ onBack: (left) => open.set(open().slice(0, left - 1)) },
          page({ id: "places-page", title: "Places", leading: [{ id: "about", symbol: "info.circle", label: "About", onPress: () => sheet.set("about") }, { id: "settings", symbol: "gearshape", label: "Settings", onPress: () => sheet.set("settings") }] }, list),
          each(() => open().map((key, i) => ({ key, i })), ({ key, i }) => `${i} ${key}`, (one) => detail(one().key, one().i + 1)))),
      tab({ id: "plan", title: "Plan", symbol: "list.bullet" }, stack({ onBack: () => {} },
        page({ title: "Plan", actions: () => [{ id: "save", symbol: "checkmark", label: "Save", main: true, enabled: plan() !== saved(), onPress: () => saved.set(plan()) }] }, moving))),
      // With room for a sidebar there are more tabs, under a heading of their own
      each(() => (wide() ? ["Visited", "Wishes"] : []), (name) => name, (name) =>
        tab({ id: name().toLowerCase(), title: name(), symbol: "star", group: "Lists" },
          stack({ onBack: () => {} }, page({ title: name() }, panel({ belowToolbar: true, padding: 20 }, text({ id: `about-${name().toLowerCase()}` }, `${name()}: nothing yet`)))))),
      accessory({ id: "mini", visible: () => playing() !== undefined },
        bar({ id: "mini-player", padding: 10, gap: 10, onPress: () => sheet.set("player"), label: "Open the player" },
          line({ id: "playing", grow: 1, weight: "semibold", text: () => playing() ?? "" }),
          iconButton({ id: "stop", symbol: "stop.fill", label: "Stop", onPress: () => playing.set(undefined) })))),
    when(() => sheet() === "player", () =>
      pane({ kind: "tall", id: "player", title: "Player", bare: true, onClose: () => sheet.set(undefined) },
        panel({ belowToolbar: true, padding: 28, gap: 24, grow: 1 },
          image({ source: "cover:player", radius: 16, ...(wide() ? { width: 300, height: 300 } : { aspect: 1 }) }), // a sheet on an iPad is wide, not tall
          text({ size: 24, weight: "bold", id: "player-title" }, () => playing() ?? ""),
          slider({ id: "seek", label: "Position", look: "bar", height: 20, value: at, max: 180, onChange: (v) => at.set(v) }),
          row({ gap: 24 }, text({ id: "time" }, () => `${Math.round(at())} s`), spacer())))),
    // Opens on the tab it was closed on, which is not the first one to begin with
    when(() => sheet() === "settings", () =>
      pane({ kind: "tall", id: "settings-sheet", title: "Settings", bare: true, onClose: () => sheet.set(undefined) },
        tabs({ id: "parts", selected: part, onSelect: (id) => part.set(id) }, ...["general", "sound"].map((id) =>
          tab({ id, title: id === "general" ? "General" : "Sound", symbol: id === "general" ? "gearshape" : "speaker.wave.2" }, stack({ onBack: () => {} },
            page({ title: id === "general" ? "General" : "Sound" }, panel({ belowToolbar: true, padding: 20 }, text({ id: `${id}-text` }, `All about ${id}`))))))))),
    when(() => sheet() === "about", () =>
      pane({ kind: "sheet", id: "about-sheet", title: "About", onClose: () => sheet.set(undefined) },
        panel({ padding: 20, gap: 14 },
          text({}, "Every list, bar and sheet here is the system's own."),
          row({ gap: 12 }, text({ grow: 1 }, "Starred"), toggle({ id: "starred", label: "Starred", value: starred, onChange: (v) => starred.set(v) })),
          row({ gap: 12 }, text({ grow: 1 }, "Loud"), toggle({ id: "loud", label: "Loud", enabled: starred, value: loud, onChange: (v) => loud.set(v) })),
          row({ gap: 12 }, input({ id: "note", grow: 1, placeholder: "A note", value: note, onInput: (v) => note.set(v) }), button({ id: "note-done", onPress: () => sheet.set(undefined) }, "Done")),
          text({ id: "room", color: "secondary" }, () => (wide() ? "There is room for a sidebar" : "One thing at a time"))))),
    when(() => asking() !== undefined, () => {
      const key = asking()!
      return alert({ id: "sure", title: `Remove ${nameOf(key)}?`, detail: "This cannot be undone.", buttons: [
        { id: "keep", title: "Cancel", kind: "cancel", onPress: () => asking.set(undefined) },
        { id: "remove", title: "Remove", kind: "destructive", onPress: () => { asking.set(undefined); drop(key) } },
      ] })
    }))
}

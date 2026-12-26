// A screen with a drawer: a chart of the sea behind, places in front. Where there is room, the drawer is a card at the side instead.

import { Effect } from "effect"
import { button, column, computed, each, row, scroll, signal, spacer, text, when } from "@monk-studio/enso"
import { bar, card, drawer, field, glassButton, hairline, image, line, menuButton, overlay, page, panel, type Edges, screen, stack } from "@monk-studio/enso/phone"
import { Cloud, Defaults, Shell } from "@monk-studio/enso/system"

const HARBOURS = ["Otaru", "Hakodate", "Aomori", "Sakata", "Niigata", "Tsuruga", "Maizuru", "Sakai", "Hagi", "Karatsu", "Nagasaki", "Makurazaki"]

export const drawerDemo = Effect.gen(function* () {
  const shell = yield* Shell, cloud = yield* Cloud, defaults = yield* Defaults
  type Height = 150 | "medium" | "large"
  const at = signal<Height>(150), path = signal<ReadonlyArray<string>>([]), query = signal(""), typing = signal(false)
  const width = signal(0), edges = signal<Edges>({ top: 0, left: 0, bottom: 0, right: 0 }), scale = signal(1), touched = signal(0)
  const wide = computed(() => width() >= 700)
  const seen = signal((defaults.load("seen") ?? []) as ReadonlyArray<string>), heard = signal("")
  yield* Effect.acquireRelease(Effect.sync(() => cloud.listen((first) => heard.set(`${first ? "first" : "later"}: ${JSON.stringify(cloud.load("wind"))}`))), (stop) => Effect.sync(stop))

  const lift = (to: Height) => { at.set(to); if (to !== "large") typing.set(false) }
  const open = (name: string) => {
    path.set([...path(), name])
    lift("medium")
    seen.set([name, ...seen().filter((n) => n !== name)])
    defaults.save("seen", seen())
  }
  yield* Effect.acquireRelease(Effect.sync(() => shell.links((url) => { const name = url.split("/").at(-1)!; if (HARBOURS.includes(name)) open(name) })), (stop) => Effect.sync(stop))

  const found = computed(() => HARBOURS.filter((name) => name.toLowerCase().includes(query().toLowerCase())))
  const header = (depth: number, name: string) =>
    row({ gap: 12, padding: 16, align: "center" },
      glassButton({ id: `back-${depth}`, symbol: "chevron.left", label: "Back", onPress: () => path.set(path().slice(0, depth - 1)) }),
      line({ grow: 1, text: name, weight: "semibold" }),
      glassButton({ id: `share-${depth}`, symbol: "square.and.arrow.up", label: "Share", onPress: () => shell.share(`https://example.com/${name}`, `share-${depth}`) }))
  const pages = () =>
    stack({ onBack: (left) => path.set(path().slice(0, left - 1)) },
      page({ id: "home", title: "Harbours", bare: true, background: "#FFFDF9/#1C1B18" },
        panel({ grow: 1, belowToolbar: "top" },
          row({ gap: 12, padding: 16, align: "center" },
            panel({ grow: 1, radius: 22, background: "fill" }, bar({ height: 44, padding: 12, gap: 8, grow: 1 },
              image({ source: "symbol:magnifyingglass", size: "medium", color: "secondary", width: 20, height: 20 }),
              field({ id: "find", value: query, placeholder: "Harbour", size: "body", grow: 1, height: 44, expects: "search", focus: typing, onFocus: (on) => { typing.set(on); if (on) at.set("large") }, onInput: (v) => query.set(v) }))),
            glassButton({ id: "more", symbol: "ellipsis", label: "More", menu: () => [{ title: "Clear", danger: true, onSelect: () => query.set("") }] })),
          scroll({ id: "list", grow: 1 }, column({},
            each(found, (name) => name, (name) => column({},
              bar({ id: () => `harbour-${name()}`, padding: [0, 16], height: () => Math.round(48 * scale()), onPress: () => open(name()), label: name }, line({ grow: 1, text: name })), hairline({}))))))),
      each(() => path().map((name, i) => ({ name, depth: i + 1 })), ({ name, depth }) => `${depth} ${name}`, (one) => {
        const { name, depth } = one()
        return page({ id: `page-${depth}`, title: name, bare: true, background: "#FFFDF9/#1C1B18" },
          panel({ grow: 1, belowToolbar: "top" }, header(depth, name),
            column({ padding: [8, 20, 32], gap: 16 },
              text({ id: `name-${depth}`, size: "title", weight: "bold", serif: true }, name),
              text({ color: "tertiary", size: "small" }, () => `Seen: ${seen().join(", ")}`),
              row({ gap: 12 },
                menuButton({ id: `go-${depth}`, kind: "glass-primary", large: true, grow: 1, symbol: "arrow.triangle.turn.up.right.diamond", menu: () => [{ title: "By ship", onSelect: () => shell.open(`https://example.com/ship/${name}`) }] }, "Directions"),
                button({ id: `next-${depth}`, kind: "glass", large: true, grow: 1, symbol: "bookmark", onPress: () => open(HARBOURS[(HARBOURS.indexOf(name) + 1) % HARBOURS.length]) }, "Next")))))
      }))

  return yield* screen({ accent: "#B3261E", onResize: (size) => width.set(size.width), onEdges: (now) => edges.set(now), onScale: (now) => scale.set(now) },
    overlay({ grow: 1 },
      panel({ id: "sea", grow: 1, background: "#CDD8DC/#22313A", label: "Sea", onPress: () => touched.set(touched() + 1) }),
      column({}, column({ padding: 16, height: () => edges().top + 60, justify: "end" }, row({ gap: 12 },
        text({ id: "status", size: "small" }, () => `touched ${touched()}, wind ${heard() || "unknown"}, text ${Math.round(scale() * 100)}%`), spacer(),
        glassButton({ id: "here", symbol: "location", label: "Show my location", onPress: () => touched.set(touched() + 1) })))),
      when(wide, () => row({ align: "stretch" }, column({ padding: 12, width: 404 }, card({ id: "card", background: "#FFFDF9/#1C1B18", grow: 1 }, pages())), spacer()))),
    when(() => width() > 0 && !wide(), () =>
      drawer({ id: "drawer", heights: [150, "medium", "large"], at, behind: "medium", background: "#FFFDF9/#1C1B18", onMove: lift }, pages())))
})

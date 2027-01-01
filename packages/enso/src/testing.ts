// Verification layer. A Driver is "a UI you can operate". The in-memory version and the real app each implement one,
// so the same scenario runs unchanged on both.

import { Effect, Exit, Layer, Scope } from "effect"
import { Kit } from "./kit.js"
import { Mac } from "./mac.js"
import { Phone } from "./phone.js"
import { Tv } from "./tv.js"
import { Host, type HostOps, mount, type View } from "./render.js"

export interface Node {
  readonly type: string
  readonly id?: string
  readonly text?: string
  readonly value?: unknown
  readonly enabled?: unknown
  readonly pressable?: boolean
  readonly label?: string
  /** tvOS: it has the focus */
  readonly focused?: boolean
  /** Only present when faded */
  readonly opacity?: number
  /** The text is taller than its space and gets cut off; only the real app can tell */
  readonly cut?: boolean
  /** Window coordinates [x, y, width, height]; only the real app has them */
  readonly frame?: readonly [number, number, number, number]
  readonly children: ReadonlyArray<Node>
}
export interface Driver {
  /** The control tree visible right now; the root is the window */
  tree(): Promise<Node>
  /** Activates it: one click, or two if that is what it needs */
  press(id: string): Promise<void>
  /** Clicks once only */
  click(id: string): Promise<void>
  hover(id: string, on: boolean): Promise<void>
  /** A context menu, a menu opened by clicking, or one in the toolbar; "dock" is the Dock icon's. Submenus are written "outer > inner" */
  menu(id: string, title: string): Promise<void>
  /** What a menu holds: a leading ✓ means checked, a trailing × means disabled, - is a separator */
  items(id: string): Promise<ReadonlyArray<string>>
  /** Picks this option in a dropdown */
  choose(id: string, title: string): Promise<void>
  slide(id: string, value: number): Promise<void>
  /** Holds the slider and drags it here without letting go; release lets go */
  scrub(id: string, value: number): Promise<void>
  release(): Promise<void>
  /** Replaces the content of an input with this text */
  type(id: string, text: string): Promise<void>
  /** The user scrolls here; for a horizontal scroller this is x */
  scroll(id: string, y: number): Promise<void>
  /** Press and pick up, drag to the middle of a control (or to the top or bottom edge of a scroller), let go; escape changes your mind */
  grab(id: string): Promise<void>
  pull(to: string, within?: string): Promise<void>
  drop(): Promise<void>
  /** Presses Esc: drops what is being dragged, closes the dialog, or hands it to the UI */
  escape(): Promise<void>
  /** Clicks the close button of the frontmost small window */
  dismiss(): Promise<void>
  search(text: string): Promise<void>
  /** iOS: drags the drawer to one of its heights */
  lift(id: string, height: number | "medium" | "large"): Promise<void>
  /** Says what a control the app adds itself would say: calls the handler of this name. For what a test cannot do to it from outside, such as moving a map */
  tell(id: string, handler: string, value?: unknown): Promise<void>
  /** iOS: swipes this row to the left and picks what it offers; pulls this scroller down at the top */
  swipe(id: string, title: string): Promise<void>
  refresh(id: string): Promise<void>
  /** tvOS: gives it the focus, which fails for what cannot have it. press does that as well */
  focus(id: string): Promise<void>
  /** tvOS: a button of the remote, for whatever has the focus. A direction nobody listens to is an error: where the focus moves depends on where things are, and on the system */
  remote(key: "up" | "down" | "left" | "right" | "select" | "menu" | "play"): Promise<void>
  back(): Promise<void>
  forward(): Promise<void>
  /** Triggers a command in the menu bar */
  command(name: string): Promise<void>
  resize(width: number, height: number): Promise<void>
  close(): Promise<void>
}

// ---- Queries ----

export const flatten = (node: Node): Node[] => [node, ...node.children.flatMap(flatten)]
export const findNode = (node: Node, id: string) => flatten(node).find((n) => n.id === id)
export const textOf = (node: Node): string => [node.text ?? "", ...node.children.map(textOf)].filter(Boolean).join(" ")
/** Identifiers with a given prefix, in screen order (top to bottom, left to right). */
export const idsWith = (node: Node, prefix: string) => flatten(node).flatMap((n) => (n.id?.startsWith(prefix) ? [n.id] : []))

/** Keeps looking until the condition holds; on timeout, the error says what was last on screen. */
export const until = async (driver: Pick<Driver, "tree">, what: string, ok: (tree: Node) => boolean, timeout = 8000): Promise<Node> => {
  const deadline = Date.now() + timeout
  for (;;) {
    const tree = await driver.tree()
    if (ok(tree)) return tree
    if (Date.now() > deadline) throw new Error(`timed out waiting for "${what}". On screen: ${textOf(tree).slice(0, 600)}`)
    await new Promise((r) => setTimeout(r, 15))
  }
}

/** Drags a row onto the position of another. */
export const dragOnto = async (ui: Driver, id: string, onto: string) => { await ui.grab(id); await ui.pull(onto); await ui.drop() }

/** Repeatable random numbers (mulberry32). The same seed always takes the same path, so a failure can be reproduced exactly. */
export const random = (seed: number) => (n: number): number => {
  seed = (seed + 0x6d2b79f5) | 0
  let t = Math.imul(seed ^ (seed >>> 15), 1 | seed)
  t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t
  return ((t ^ (t >>> 14)) >>> 0) % n
}

// ---- General checks: true of any UI at any moment ----

export const lint = (tree: Node): string[] => {
  const problems: string[] = []
  const seen = new Set<string>()
  const name = (n: Node) => n.id ?? `${n.type}"${textOf(n).slice(0, 20)}"`
  const walk = (node: Node) => {
    if (node.id) {
      if (seen.has(node.id)) problems.push(`duplicate identifier: ${node.id}`)
      seen.add(node.id)
    }
    if ((node.pressable || node.type.endsWith("button") || ["slider", "toggle", "select"].includes(node.type)) && !node.label && !textOf(node)) {
      problems.push(`can be operated but has no name for screen readers: ${name(node)}`)
    }
    if (node.cut) problems.push(`text is clipped: ${name(node)}`)
    const { frame } = node
    if (frame && node.type !== "window") {
      const [x, y, w, h] = frame
      for (const child of node.children) {
        const [cx, cy, cw, ch] = child.frame!
        if (node.type !== "scroll" && (cx < x - 1 || cy < y - 1 || cx + cw > x + w + 1 || cy + ch > y + h + 1)) {
          problems.push(`${name(child)} sticks out of ${name(node)}`)
        }
      }
      if (["row", "column", "free", "glass", "sidebar"].includes(node.type)) {
        node.children.forEach((a, i) => node.children.slice(i + 1).forEach((b) => {
          const [ax, ay, aw, ah] = a.frame!, [bx, by, bw, bh] = b.frame!
          if (Math.min(ax + aw, bx + bw) - Math.max(ax, bx) > 1 && Math.min(ay + ah, by + bh) - Math.max(ay, by) > 1) {
            problems.push(`${name(a)} and ${name(b)} overlap`)
          }
        }))
      }
    }
    node.children.forEach(walk)
  }
  walk(tree)
  return problems
}

// ---- In-memory version: no window, runs in milliseconds, and checks that the framework honors the Host contract ----

export class Mem {
  props: Record<string, any> = {}
  children: Mem[] = []
  parent?: Mem
  dead = false
  constructor(readonly type: string) {}
  get text(): string { return this.props.text ?? this.children.map((c) => c.text).join("") }
}
const detach = (n: Mem) => { if (n.parent) n.parent.children.splice(n.parent.children.indexOf(n), 1); n.parent = undefined }

/** Every piece of text the UI receives passes through this first: key is the property, and the result is the text actually used */
export type Reader = (key: string, text: string) => string
const readAll = (read: Reader) => {
  const clean = (key: string, v: any): any =>
    typeof v === "string" ? read(key, v)
    : Array.isArray(v) ? v.map((one) => clean(key, one))
    // A menu is computed only when it opens
    : typeof v === "function" ? (key === "menu" || key === "swipe" || key === "open" ? (...a: any[]) => clean(key, v(...a)) : v)
    : v && Object.getPrototypeOf(v) === Object.prototype ? Object.fromEntries(Object.entries(v).map(([k, one]) => [k, clean(k, one)]))
    : v
  return clean
}

export const memory = (read?: Reader) => {
  const stats = { created: 0, sets: 0, live: 0 }, clean = read ? readAll(read) : (_: string, v: any) => v
  const kill = (n: Mem) => { n.dead = true; stats.live--; n.children.forEach(kill) }
  const ops: HostOps = {
    create: (type) => { stats.created++; stats.live++; return new Mem(type) },
    set: (n: Mem, k, v) => {
      if (n.dead) throw new Error(`changed a removed node: ${n.type}.${k}`)
      stats.sets++
      n.props[k] = clean(k, v)
    },
    insert: (p: Mem, c: Mem, before?: Mem) => {
      if (c.dead) throw new Error("inserted a removed node")
      detach(c)
      const i = before ? p.children.indexOf(before) : p.children.length
      if (i < 0) throw new Error("before is not in parent")
      p.children.splice(i, 0, c)
      c.parent = p
    },
    remove: (n: Mem) => { detach(n); kill(n) },
  }
  return { ops, stats, layer: Layer.mergeAll(Layer.succeed(Host, ops), Layer.succeed(Kit, ops), Layer.succeed(Mac, ops), Layer.succeed(Phone, ops), Layer.succeed(Tv, ops)) }
}

const tick = () => new Promise<void>((r) => setTimeout(r, 0))

/** Mounts one or more UIs in memory and returns a Driver to operate them. */
export const memoryDriver = async <R>(
  views: ReadonlyArray<View<never, R>>,
  services: Layer.Layer<Exclude<R, Host | Kit | Mac | Phone | Tv | Scope.Scope>>,
  size = { width: 880, height: 700 },
  read?: Reader,
): Promise<Driver & { readonly stats: { created: number; sets: number; live: number }; /** The user picks another text size */ readonly rescale: (to: number) => Promise<void>; /** Everything this control has been told, for one the app adds itself: here there is only its name */ readonly told: (id: string) => Readonly<Record<string, unknown>> }> => {
  let scale = 1
  const { layer, stats } = memory(read)
  const scope = Effect.runSync(Scope.make())
  const roots = views.map(() => new Mem("root"))
  const offsets = new Map<Mem, number>(), moved = new Map<Mem, unknown>()
  /** Size of the visible area. With an explicit height (such as a row that scrolls sideways), that is the height */
  const room = (n: Mem) => ({ width: size.width, height: typeof n.props.height === "number" ? n.props.height : size.height })
  const limit = (n: Mem, at: number) => Math.max(0, Math.min(at, n.props.sideways ? (n.children[0]?.props.width ?? 0) - size.width : (n.children[0]?.props.height ?? 0) - room(n).height))

  await Effect.runPromise(
    Effect.gen(function* () {
      const context = yield* Layer.build(services)
      for (const [i, view] of views.entries()) yield* mount(view as View, roots[i]).pipe(Effect.provideContext(context as any))
    }).pipe(Effect.provide(layer), Scope.provide(scope)),
  )

  /** Of tabs only the chosen one is on screen, of pages only the last one */
  const shown = (n: Mem) => n.props.visible !== false
    && !(n.type === "tab" && n.parent?.props.selected !== n.props.id) && !(n.parent?.type === "stack" && n.parent.children.at(-1) !== n)
  const all = (n: Mem): Mem[] => (shown(n) ? [n, ...n.children.flatMap(all)] : [])
  const every = () => roots.flatMap(all)
  const settle = async () => {
    await tick()
    for (const n of every()) {
      if (n.props.onResize && n.props.told !== size) { n.props.told = size; n.props.onResize(size) }
      if (n.props.onEdges && !n.props.edged) { n.props.edged = true; n.props.onEdges({ top: 0, left: 0, bottom: 0, right: 0 }) }
      if (n.props.onScale && n.props.scaled !== scale) { n.props.scaled = scale; n.props.onScale(scale) }
      if (n.props.onWide && n.props.wide !== size.width >= 700) { n.props.wide = size.width >= 700; n.props.onWide(n.props.wide) }
      if (!n.props.onViewport) continue
      // The UI asks to scroll somewhere: like a real scroller, it stops at either end and always reports where it actually is
      const { offset } = n.props
      if (offset && moved.get(n) !== offset) {
        moved.set(n, offset)
        offsets.set(n, limit(n, offset.y))
        n.props.reported = undefined
      }
      const at = offsets.get(n) ?? 0
      const next = { x: n.props.sideways ? at : 0, y: n.props.sideways ? 0 : at, top: 0, ...room(n) }
      if (JSON.stringify(n.props.reported) !== JSON.stringify(next)) { n.props.reported = next; n.props.onViewport(next) }
    }
    refocus()
    await tick()
  }
  const panes = () => every().filter((n) => n.type === "pane" || n.type === "alert")
  const sheet = () => panes().findLast((n) => !["window", "mini"].includes(n.props.kind))
  /** What is in front: the topmost sheet, or everything */
  const front = () => { const top = sheet(); return top ? all(top) : every() }
  /** A button in the bar at the top of a page */
  const entry = (id: string) => front().filter((n) => n.type === "page").flatMap((n) => [...(n.props.leading ?? []), ...(n.props.actions ?? [])]).find((a) => a.id === id)
  const find = (id: string) => {
    const node = every().find((n) => n.props.id === id)
    if (!node) throw new Error(`not on screen: ${id}`)
    return node
  }
  /** A drawer that has been pulled up so far that what is behind it is out of reach */
  const covering = () => every().find((n) => n.type === "drawer" && n.props.heights.indexOf(n.props.at) > n.props.heights.indexOf(n.props.behind))
  /** Within the user's reach: while a dialog is open, nothing behind it is */
  const reach = (id: string) => {
    const node = find(id), top = sheet(), drawer = covering()
    if (top && !all(top).includes(node)) throw new Error(`${id} is behind a dialog`)
    if (!top && drawer && !all(drawer).includes(node)) throw new Error(`${id} is behind the drawer`)
    // If a UI in front covers everything, what is behind is out of reach too; things drawn in another window are not affected
    const layer = roots.findIndex((r) => all(r).includes(node)), floats = (n: Mem | undefined): boolean => !!n && (n.type === "pane" || n.type === "alert" || floats(n.parent))
    if (!floats(node) && roots.slice(layer + 1).some((r) => r.children.some((c) => shown(c) && c.props.solid))) throw new Error(`${id} is covered`)
    return node
  }
  const above = (n: Mem | undefined, key: string): Mem | undefined => { while (n && !n.props[key]) n = n.parent; return n }
  /** How far the middle of a control is from the top of its scroller */
  const middle = (node: Mem, scroll: Mem) => {
    let cell: Mem | undefined = node
    while (cell && cell.props.y === undefined) cell = cell.parent
    if (!cell) throw new Error("its position is unknown")
    return cell.props.y + cell.props.height / 2 - (offsets.get(scroll) ?? 0)
  }
  let held: { readonly slider: Mem; readonly value: number } | undefined
  let hand: { readonly drag: (e: unknown) => void; readonly scroll: Mem; y: number } | undefined
  const tell = async (phase: string) => {
    if (!hand) throw new Error("nothing is being dragged")
    hand.drag({ phase, y: hand.y })
    await settle()
  }
  // ---- tvOS: the focus. Wherever there is some of it in the UI, pressing something also gives it that ----
  const around = (n: Mem | undefined): Mem[] => (n ? [n, ...around(n.parent)] : [])
  const focusable = (n: Mem) => n.props.enabled !== false && !!(n.props.onPress || n.props.onDoublePress || n.props.onMove || ["button", "icon-button", "toggle", "slider", "select", "input", "password"].includes(n.type))
  let focused: Mem | undefined
  /** What in it had the focus last */
  const wanting = new WeakSet<Mem>(), recent = new WeakMap<Mem, Mem>()
  const focus = (next: Mem | undefined) => {
    const old = around(focused), now = around(next)
    focused = next
    for (const n of now) recent.set(n, next!)
    for (const n of old) if (!n.dead && !now.includes(n) && !["input", "password"].includes(n.type)) n.props.onFocus?.(false)
    for (const n of now) if (!old.includes(n) && !["input", "password"].includes(n.type)) n.props.onFocus?.(true)
  }
  /** Like the system: what asks for it gets it, and when its place is gone it goes to what had it last in front, or to the first thing there */
  const refocus = () => {
    const reachable = front()
    if (!every().some((n) => n.props.onMove || n.props.focus !== undefined || n.props.group)) return
    for (const n of reachable) {
      if (["input", "password"].includes(n.type)) continue
      if (n.props.focus && !wanting.has(n)) { wanting.add(n); const into = focusable(n) ? n : all(n).find(focusable); if (into) focus(into) } else if (!n.props.focus) wanting.delete(n)
    }
    if (!focused || focused.dead || !reachable.includes(focused) || !focusable(focused)) {
      const can = (n: Mem | undefined) => !!n && reachable.includes(n) && focusable(n)
      focus(reachable.map((n) => recent.get(n)).find(can) ?? reachable.find(focusable))
    }
  }
  const chrome = () => every().find((n) => n.type === "chrome")?.props ?? {}
  await settle()
  const fire = (f: ((x?: any) => void) | undefined, why: string) => async (x?: unknown) => {
    if (!f) throw new Error(why)
    f(x)
    await settle()
  }
  /** A list uses its cells again without moving them in the tree, so there only their places tell the order */
  const inOrder = (n: Mem) => n.type === "free" ? n.children.toSorted((a, b) => a.props.y - b.props.y || a.props.x - b.props.x) : n.children
  const describe = (n: Mem): Node => ({
    type: n.type, id: n.props.id || undefined, label: n.props.label,
    // What a password input holds stays out of the control tree
    text: n.props.text ?? (n.type === "page" ? n.props.title ?? "" : undefined) ?? (n.type === "select" ? n.props.options.find((o: any) => o.value === n.props.value)?.title : undefined) ?? (n.type === "toggle" ? n.props.label : undefined) ?? (n.type === "input" || n.type === "text-area" ? n.props.value : undefined) ?? (n.type === "icon-button" || n.type === "slider" ? n.props.label : undefined),
    value: n.type === "image" ? n.props.source : n.type === "scroll" ? n.props.reveal?.id : n.type === "drawer" ? n.props.at : n.type === "select" ? undefined : n.type === "password" ? undefined : n.props.selected ?? n.props.lit ?? n.props.value,
    enabled: n.type.endsWith("button") || n.type === "select" ? n.props.enabled !== false : n.props.enabled === undefined ? undefined : n.props.enabled !== false,
    pressable: n.props.onPress || n.props.onDoublePress ? true : undefined,
    focused: n === focused ? true : undefined,
    opacity: typeof n.props.opacity === "number" && n.props.opacity < 1 ? n.props.opacity : undefined,
    ...(n.type === "tab" && { id: undefined }),
    children: [
      ...inOrder(n).filter((c) => shown(c) && c.type !== "pane" && c.type !== "alert").map(describe),
      ...(n.type === "tabs" ? n.children.filter((c) => c.type === "tab").map((c): Node => ({ type: "tab-button", id: c.props.id, text: c.props.title, value: shown(c), children: [] })) : []),
      ...(n.type === "page" ? [...(n.props.leading ?? []), ...(n.props.actions ?? [])].map((a: any): Node => ({ type: "toolbar-button", id: a.id, text: a.label, enabled: a.enabled !== false, children: [] })) : []),
      ...(n.type === "alert" ? n.props.buttons.map((b: any): Node => ({ type: "button", id: b.id, text: b.title, children: [] })) : []),
    ],
  })
  const menuOf = (id: string): any[] => {
    const action = (chrome().bare ? undefined : (chrome().actions ?? []).find((a: any) => a.id === id)) ?? entry(id)
    const items = action ? action.menu?.() : (id === "dock" ? chrome() : reach(id).props).menu?.open()
    if (!items?.length) throw new Error(`${id} has no menu`)
    return items
  }
  const titles = (items: any[], prefix = ""): string[] => items.flatMap((i) =>
    i.title === "-" ? ["-"] : i.items ? titles(i.items, `${prefix}${i.title} > `) : [`${i.checked ? "✓ " : ""}${prefix}${i.title}${i.enabled === false ? " ×" : ""}`])
  return {
    stats,
    told: (id) => find(id).props,
    rescale: async (to) => { scale = to; await settle() },
    lift: async (id, height) => {
      const { type, props } = find(id)
      if (type !== "drawer" || !props.heights.includes(height)) throw new Error(`${id} does not rest at ${height}`)
      await fire(props.onMove, "")(height)
    },
    tell: async (id, handler, value) => fire(reach(id).props[handler], `${id} has no ${handler}`)(value),
    tree: async () => {
      await settle()
      const { title = every().findLast((n) => n.type === "page" && !sheet()?.children.includes(n))?.props.title ?? "", subtitle = "", canGoBack = false, canGoForward = false } = chrome()
      return { type: "window", text: title, value: subtitle, enabled: [canGoBack, canGoForward], children: [
        ...roots.flatMap((r) => r.children.filter(shown).map(describe)),
        ...(chrome().bare || !chrome().onSearch ? [] : [{ type: "search-field", id: "search-text", text: chrome().query ?? "", children: [] }]),
        ...(chrome().bare ? [] : chrome().actions ?? []).map((a: any): Node => ({ type: "toolbar-button", id: a.id, text: a.label, children: [] })),
        ...panes().map((n): Node => {
          return { ...describe(n), type: n.props.kind ?? n.type, text: n.props.title, ...(n.props.detail && { value: n.props.detail }) }
        }),
      ] }
    },
    press: async (id) => {
      const action = chrome().bare ? undefined : (chrome().actions ?? []).find((a: any) => a.id === id)
      if (action) return fire(action.onPress, `${id} has to be opened with menu`)()
      const button = sheet()?.props.buttons?.find((b: any) => b.id === id), top = entry(id), tab = front().find((n) => n.type === "tabs" && n.children.some((c) => c.type === "tab" && c.props.id === id))
      if (button) return fire(button.onPress, "")()
      if (top?.enabled === false) throw new Error(`${id} is disabled`)
      if (top) return fire(top.onPress, `${id} has to be opened with menu`)()
      if (tab && tab.props.selected !== id) return fire(tab.props.onSelect, "")(id)
      if (tab) { // the tab one is on already: back to its first page
        const pages = all(tab).find((n) => n.type === "stack")
        return pages && pages.children.length > 1 ? fire(pages.props.onBack, "")(1) : settle()
      }
      const node = reach(id), { type, props } = node
      if (props.enabled === false) throw new Error(`${id} is disabled`)
      if (focused) focus(node)
      if (type === "toggle") return fire(props.onChange, "not a toggle")(!props.value)
      await fire(props.onPress ?? props.onDoublePress, `${id} cannot be pressed`)()
    },
    click: async (id) => {
      const { props } = reach(id)
      await fire(props.onPress ?? (props.onDoublePress && (() => {})), `${id} cannot be pressed`)()
    },
    hover: (id, on) => fire(find(id).props.onHover, "does not support hovering")(on),
    menu: async (id, title) => {
      let items = menuOf(id), item: any
      for (const step of title.split(" > ")) {
        item = items.find((i) => i.title === step)
        if (!item) throw new Error(`the menu has no ${step}, only ${titles(items).join(", ")}`)
        if (item.enabled === false) throw new Error(`the menu item ${step} is disabled`)
        items = item.items ?? []
      }
      await fire(item.onSelect, `${title} does nothing when chosen`)()
    },
    items: async (id) => titles(menuOf(id)),
    choose: async (id, title) => {
      const { props } = reach(id), option = props.options?.find((o: any) => o.title === title)
      if (props.enabled === false) throw new Error(`${id} is disabled`)
      await fire(option && props.onChange, `no option ${title}`)(option?.value)
    },
    slide: async (id, value) => fire(reach(id).props.onChange, "not a slider")(value),
    scrub: async (id, value) => {
      const slider = held?.slider ?? reach(id)
      if (slider.type !== "slider") throw new Error("not a slider")
      held = { slider, value }
      await fire(slider.props.onSlide ?? (() => {}), "")(value)
    },
    release: async () => {
      if (!held) throw new Error("no slider is being held")
      const { slider, value } = held
      held = undefined
      if (slider.dead) return
      slider.props.onChange(value)
      await fire(slider.props.onSlide ?? (() => {}), "")(null)
    },
    type: async (id, text) => {
      const { props } = reach(id)
      if (props.onFocus && !props.focus) await fire(props.onFocus, "")(true)
      await fire(props.onInput, "not an input")(text)
    },
    scroll: async (id, y) => {
      const node = find(id)
      node.props.onBrowse?.()
      offsets.set(node, limit(node, y))
      await settle()
    },
    grab: async (id) => {
      const node = find(id), cell = above(node, "onDrag"), scroll = above(node, "onViewport")
      if (!cell || !scroll) throw new Error(`${id} cannot be dragged`)
      hand = { drag: cell.props.onDrag, scroll, y: middle(node, scroll) }
      await tell("begin")
      await tell("move")
    },
    pull: async (to, within) => {
      if (!hand) throw new Error("nothing is being dragged")
      hand.y = to === "top" ? 0 : to === "bottom" ? size.height : middle(find(to), hand.scroll)
      if ((to === "top" || to === "bottom") && find(within!) !== hand.scroll) throw new Error(`not inside ${within}`)
      await tell("move")
    },
    drop: async () => { await tell("end"); hand = undefined },
    escape: async () => {
      if (hand) { await tell("cancel"); hand = undefined; return }
      const top = sheet()
      await (top ? fire(top.props.onClose, "cannot be closed")() : fire(chrome().onCommand, "no menu")("escape"))
    },
    dismiss: () => { const top = panes().at(-1); return fire(top?.props.stays ? undefined : top?.props.onClose, "no window to close")() },
    swipe: async (id, title) => {
      const items = above(reach(id), "swipe")?.props.swipe.open() ?? []
      await fire(items.find((i: any) => i.title === title)?.onSelect, `a swipe offers only ${titles(items).join(", ")}`)()
    },
    refresh: (id) => fire(find(id).props.onRefresh, `${id} cannot be pulled down`)(),
    search: (text) => fire(chrome().onSearch, "no search field")(text),
    back: () => {
      const pages = front().findLast((n) => n.type === "stack" && n.children.length > 1)
      return pages ? fire(pages.props.onBack, "")(pages.children.length - 1) : fire(chrome().canGoBack ? chrome().onBack : undefined, "back is disabled")()
    },
    focus: async (id) => {
      const node = reach(id)
      if (!focusable(node)) throw new Error(`${id} cannot have the focus`)
      focus(node)
      await settle()
    },
    remote: async (key) => {
      if (!focused) throw new Error("nothing has the focus")
      const { type, props } = focused, by = (name: string) => around(focused).find((n) => n.props[name] && n.props.enabled !== false)
      if (key === "select") return fire(type === "toggle" ? () => props.onChange(!props.value) : props.onPress ?? props.onDoublePress, "it cannot be pressed")()
      if (key === "play") return fire(by("onPlayPause")?.props.onPlayPause, "nobody listens to play")()
      if (key === "menu") {
        const keeps = around(focused).find((n) => n.props.onExit && n.props.keepsExit !== false), top = sheet(), pages = front().findLast((n) => n.type === "stack" && n.children.length > 1)
        if (keeps) return fire(keeps.props.onExit, "")()
        if (pages) return fire(pages.props.onBack, "")(pages.children.length - 1)
        if (top) return top.props.stays ? settle() : fire(top.props.onClose, "")()
        throw new Error("Menu would leave the app")
      }
      if (type === "slider" && (key === "left" || key === "right")) return fire(props.onChange, "")(Math.max(0, Math.min(props.max, props.value + (key === "left" ? -1 : 1) * props.max / 20)))
      await fire(props.onMove, `nobody listens to ${key}; whether the focus moves only a real remote can tell`)(key)
    },
    forward: () => fire(chrome().canGoForward ? chrome().onForward : undefined, "forward is disabled")(),
    command: async (name) => {
      const { menus, onCommand } = chrome()
      const item = menus?.flatMap((m: any) => m.items).find((i: any) => i.command === name)
      if (menus && !item) throw new Error(`the menu bar has no command ${name}`)
      if (sheet() && !item?.through) throw new Error(`${name} is grayed out`)
      await fire(onCommand, "no menu")(name)
    },
    resize: async (width, height) => { size = { width, height }; await settle() },
    close: async () => { await Effect.runPromise(Scope.close(scope, Exit.void)); await tick() },
  }
}

/** Removes steps from a failing sequence until none can go; what is left is the shortest way to reproduce it. */
export const shrink = <A>(steps: ReadonlyArray<A>, fails: (some: ReadonlyArray<A>) => boolean): ReadonlyArray<A> => {
  let least = steps
  for (let size = Math.ceil(steps.length / 2); size >= 1;) {
    let cut = false
    for (let i = 0; i < least.length;) {
      const some = least.toSpliced(i, size)
      if (fails(some)) { least = some; cut = true } else i += size
    }
    if (size === 1 && !cut) break
    size = size === 1 ? 1 : Math.floor(size / 2)
  }
  return least
}

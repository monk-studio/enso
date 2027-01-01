// Controls macOS and iOS share: AppKit's on one, UIKit's on the other. A component that uses them carries the Kit dependency,
// so building it for the web is a type error. What only one of the two has is in mac.ts and phone.ts.

import { Context, Effect, type Scope, Stream } from "effect"
import { type Built as Made, type Handler, maker, type Value } from "./controls.js"
import { changes, forker, memo, watch } from "./core.js"
import { edgePull, grid, type GridOptions, occupant, shifted } from "./grid.js"
import { type Child, each, type Host, type HostOps, type UINode, type View, when } from "./render.js"
import { computed, type Read, type Signal, signal } from "./signal.js"
import type { BoxProps, Color, InputProps, TextSize } from "./ui.js"

export class Kit extends Context.Service<Kit, HostOps>()("enso/Kit") {}

type Built<P, C extends ReadonlyArray<unknown> = []> = Made<Kit, P, C>
const make = maker(Kit)

export interface MenuItem {
  /** "-" is a separator */
  readonly title: string
  readonly onSelect?: () => void
  readonly symbol?: string
  readonly checked?: boolean
  readonly enabled?: boolean
  /** Takes something away; iOS shows it in red */
  readonly danger?: boolean
  /** Submenu */
  readonly items?: ReadonlyArray<MenuItem>
}
export const divider: MenuItem = { title: "-" }
/** Computed each time it opens, so it is always current and costs nothing otherwise */
export type Menu = () => ReadonlyArray<MenuItem>
export interface PanelProps extends BoxProps {
  /** Takes no part in layout while hidden, but keeps its content and scroll position */
  readonly visible?: Value<boolean>
  /** false fades it, and clicks do nothing */
  readonly enabled?: Value<boolean>
  /** Name for screen readers */
  readonly label?: Value<string>
  /** The chosen one among several; screen readers announce it */
  readonly selected?: Value<boolean>
  readonly onPress?: Handler<void>
  /** If this is all it has, it takes a double click; on iOS one tap */
  readonly onDoublePress?: Handler<void>
  readonly onHover?: Handler<boolean>
  /** Content starts below the toolbar. On iOS it also ends above the bars and the keyboard at the bottom; "top" leaves that end alone */
  readonly belowToolbar?: Value<boolean | "top">
  /** Context menu */
  readonly menu?: Menu
  /** Blocks clicks in empty areas too, so nothing behind can be hit */
  readonly solid?: boolean
  /** Its own size, at the start and on every change */
  readonly onResize?: Handler<{ readonly width: number; readonly height: number }>
  /** When added to or taken from UI already on screen: fade, or slide in and out from the right. Only the picture moves; position and content are final at once */
  readonly transition?: "fade" | "trailing"
  /** Slides when its position changes but its size does not, up to this distance; any further and it jumps straight there */
  readonly glide?: Value<number>
  /** A line as thin as the screen can draw it, along the inside of its edge */
  readonly edge?: Value<Color>
  /** A gradient behind the content, top to bottom; at runs from 0 to 1 */
  readonly gradient?: ReadonlyArray<{ readonly at: number; readonly color: Color }>
  /** When a row is too narrow, the ones with shrink share the shortfall; without it, nothing shrinks */
  readonly shrink?: number
  /** iOS: what a swipe to the left offers, the first one also by swiping all the way. The Mac has the context menu for this */
  readonly swipe?: Menu
  /** iOS: rows that can be moved are picked up here. On the Mac, anywhere in the row */
  readonly grip?: boolean
}
type Panel = <const P extends PanelProps, C extends ReadonlyArray<Child>>(props: P, ...children: C) => Built<P, C>
/** A container that can be clicked, hovered and right-clicked */
export const panel: Panel = make("column")
export const bar: Panel = make("row")
/** Children are stacked, each filling the whole area */
export const overlay: Panel = make("overlay")
/** The system's Liquid Glass */
export const glass: Panel = make("glass")

export interface ImageProps {
  /** Icon to use when there is no image; its size and color come from size and color */
  readonly fallback?: Value<string>
  readonly id?: Value<string>
  /** height = width × aspect */
  readonly aspect?: number
  /** "symbol:play.fill" is a system icon, "https://…" an image from the web, "cover:…" a sample cover */
  readonly source: Value<string>
  readonly width?: Value<number>
  readonly height?: Value<number>
  readonly size?: TextSize
  /** Of a system icon; without it, one between regular and semibold */
  readonly weight?: "regular" | "medium" | "semibold" | "bold"
  readonly color?: Value<Color>
  readonly radius?: number
  readonly opacity?: Value<number>
  /** All of it shows, with room left over on two sides if need be. Otherwise it fills its place and loses what sticks out */
  readonly fit?: boolean
  /** Blurs into a wash of color, for use as a background */
  readonly blur?: boolean
  /** Lets an animated image play; otherwise only its first frame shows */
  readonly animated?: boolean
}
export const image = <P extends ImageProps>(props: P): Built<P> => make("image")(props)

/** A button with only an icon; label is for screen readers and the tooltip. With menu, clicking it opens the menu */
export interface IconButtonProps { id?: Value<string>; visible?: Value<boolean>; enabled?: Value<boolean>; symbol: Value<string>; label: Value<string>; size?: TextSize; weight?: "regular" | "medium" | "semibold" | "bold"; width?: number; height?: number; color?: Value<Color>; onPress?: Handler<void>; menu?: Menu }
export const iconButton = <P extends IconButtonProps>(props: P): Built<P> => make("icon-button")(props)

/** A line between things, as thin as the screen can draw it */
export const hairline = <P extends { color?: Value<Color>; visible?: Value<boolean> }>(props: P): Built<P> => make("hairline")(props)

/** A small busy spinner. With value (0 to 1) it is a progress bar instead */
export const progress = (props: { readonly id?: string; readonly label: Value<string>; readonly value?: Value<number>; readonly width?: number }): Built<typeof props> => make("progress")(props)
/** Controls the app adds on the native side; the name is the one in Bridge.controls */
export const custom = (type: string) => <P extends { readonly id?: string; readonly label: string; readonly [key: string]: unknown }>(props: P): Built<P> => make(type)(props)

/** onChange fires only on release; while dragging, onSlide reports the position, and null after release. look "bar" is a bar without a thumb */
export const slider = <P extends { id?: string; value: Value<number>; max: Value<number>; label: string; look?: "bar"; height?: number; grow?: number; width?: number; onChange: Handler<number>; onSlide?: Handler<number | null> }>(
  props: P,
): Built<P> => make("slider")(props)

/** One line of text, cut short with an ellipsis if it does not fit. Cheap to measure, so use it in list cells. */
export const line = <P extends { id?: Value<string>; visible?: Value<boolean>; text: Value<string>; size?: TextSize; weight?: "regular" | "medium" | "semibold" | "bold"; serif?: boolean; color?: Value<Color>; grow?: number; shrink?: number; width?: Value<number>; height?: Value<number> }>(
  props: P,
): Built<P> => make("text")({ lines: 1, ...props })

/** A large input without a border, for UI that is all about that one field, or that draws the rest of it itself */
export const field = <P extends { id: string; value: Value<string>; placeholder: string; size: TextSize; height?: number; grow?: number; expects?: InputProps["expects"]; submit?: InputProps["submit"]; focus?: Value<boolean>; onFocus?: Handler<boolean>; onInput: Handler<string>; onSubmit?: Handler<void> }>(props: P): Built<P> => make("input")({ ...props, look: "plain" })

/** Text that lights up bit by bit: the first lit characters (UTF-16) are bright, the rest dim; changes fade over */
export const karaoke = <P extends { id?: Value<string>; text: Value<string>; lit: Value<number>; size?: TextSize; weight?: "regular" | "medium" | "semibold" | "bold" }>(props: P): Built<P> => make("text")(props)

/** Dropdown */
export const select = <P extends { id?: string; enabled?: Value<boolean>; label: string; value: Value<string>; options: Value<ReadonlyArray<{ readonly value: string; readonly title: string }>>; width?: number; onChange: Handler<string> }>(
  props: P,
): Built<P> => make("select")(props)

/**
 * A sheet: it drops from the top of the window on the Mac and slides up from the bottom on iOS, and blocks everything behind it until closed.
 * The height follows the content; "tall" takes nearly the whole screen on iOS, and is the same as "sheet" on the Mac.
 * When the user wants to close it (Esc, a swipe down), onClose is told, and whether it closes is decided here. On iOS there is a bar with the title and a button that closes it.
 */
type Paned = <const P extends BoxProps & { readonly kind: "sheet" | "tall"; readonly title: Value<string>; readonly width: number; readonly onClose: Handler<void> }, C extends ReadonlyArray<Child>>(props: P, ...children: C) => Built<P, C>
export const pane: Paned = make("pane")

/** A button in the toolbar: clicking it does one thing, or opens a menu */
export type ToolbarAction = { readonly id: string; readonly symbol: string; readonly label: string } & ({ readonly menu: Menu } | { readonly onPress: () => void })
/** Visible area. x and y are the scroll position; top is the height the toolbar covers, so at the very top y = -top. bottom is what the bars down there cover */
interface Viewport { readonly x: number; readonly y: number; readonly top: number; readonly bottom?: number; readonly width: number; readonly height: number }
/** Mouse position while dragging, measured from the top edge of the visible area */
export interface Drag { readonly phase: "begin" | "move" | "end" | "cancel"; readonly y: number }
type Scrolls = <const P extends PanelProps & {
  onViewport?: Handler<Viewport>
  /** Scrolls here; smooth scrolls there gradually */
  offset?: Read<{ readonly y: number; readonly smooth?: boolean } | undefined>
  /** No scroll bar */
  bare?: Value<boolean>
  /** Scrolls sideways. Vertical scroll gestures are left to whatever is outside */
  sideways?: boolean
  /** tvOS: false keeps what scrolls past the title of a page, and out at the bottom, from fading away there */
  fades?: boolean
  /** Smoothly scrolls the control with this identifier to the very middle; a new object scrolls again */
  reveal?: Read<{ readonly id: string } | undefined>
  /** The user scrolled by hand */
  onBrowse?: Handler<void>
  /** iOS: pulling down at the top loads again. refreshing says whether that is still going on */
  onRefresh?: Handler<void>
  refreshing?: Read<boolean>
}, C extends ReadonlyArray<Child>>(props: P, ...children: C) => Built<P, C>
export const viewport: Scrolls = make("scroll")
const free: any = make("free")
const cell: any = make("column")

/**
 * Cells for the items at these indexes. There are as many as fit at once, and item i is always shown by cell i % size: when it scrolls, the ones that go out
 * at one end come back at the other with another index, and all the rest have nothing to do. A cell never moves in the tree, so there the order is not the one on screen.
 */
const reused = <R>(indexes: Read<ReadonlyArray<number>>, size: Read<number>, view: (index: Read<number>) => View<never, R>) =>
  Effect.gen(function* () {
    const shows: Array<Signal<number>> = [], used = signal<ReadonlyArray<number>>([])
    yield* watch(() => ({ now: indexes(), size: Math.max(1, size()) }), ({ now, size }) => {
      const cells = now.map((index) => {
        const cell = index % size
        if (shows[cell]) shows[cell].set(index); else shows[cell] = signal(index)
        return cell
      }).sort((a, b) => a - b)
      if (cells.length !== used().length || cells.some((cell, i) => cell !== used()[i])) used.set(cells)
    })
    return yield* each(used, (cell) => cell, (cell) => view(shows[cell()]))
  })

/** A long run of things. Positions not fetched yet are undefined; need tells the source which range is wanted now. A paged list (Paged) works as is. */
export interface Rows<A> {
  readonly total: Read<number | undefined>
  readonly at: (index: number) => A | undefined
  readonly need?: (from: number, to: number) => void
  /** What this is about. When that changes (another sort order, another search), the list starts from the top again */
  readonly topic?: string
}
/** Identity of each item. With it, the row being looked at stays where it is when the list changes; add onMove and rows can be dragged to reorder. Single column only. */
export interface Keyed<A> {
  readonly of: (item: A) => number
  /** Its current position; negative if it is not in the list */
  readonly find: (key: number) => number
  /** Moves it ahead of before, or to the end if that is missing */
  readonly onMove?: (key: number, before: number | undefined) => void
}
/** Which item to scroll to: at the very top, or in the very middle. A new object scrolls again */
export interface Jump { readonly index: number; readonly at: "top" | "middle"; readonly smooth?: boolean }
export const rowsOf = <A>(items: Read<ReadonlyArray<A>>): Rows<A> => ({ total: () => items().length, at: (i) => items()[i] })

/**
 * Virtual grid: however much data there is, only the cells visible on screen exist.
 * A cell that scrolls out is reused under another index, and signals update only the properties that changed.
 */
export const virtual = <A, R = never, R2 = never>(
  options: Omit<GridOptions, "header" | "footer" | "right"> & {
    readonly id?: string
    readonly rows: Read<Rows<A> | undefined>
    readonly header?: { readonly height: Value<number>; readonly view: View<never, R2> }
    /** Follows the last row */
    readonly tail?: { readonly height: Read<number>; readonly view: View<never, R2> }
    /** The two blocks above run to both edges and set their own margins */
    readonly bleed?: boolean
    /** Space at the bottom, making room for a floating player bar */
    readonly bottom?: Read<number>
    readonly keyed?: Keyed<A>
    readonly jump?: Read<Jump | undefined>
    /** Leaves this much extra on the right, for whatever sits on top; bare means no scroll bar */
    readonly right?: Read<number>
    readonly bare?: Read<boolean>
    /** As in viewport */
    readonly fades?: boolean
    /** The user scrolled by hand */
    readonly onBrowse?: () => void
    /** iOS: pull down to load again; `on` says whether it is still going on */
    readonly refresh?: { readonly on: Read<boolean>; readonly start: () => void }
  },
  view: (item: Read<A | undefined>, index: Read<number>) => View<never, R>,
): Effect.Effect<UINode, never, R | R2 | Kit | Host | Scope.Scope> =>
  Effect.gen(function* () {
    const { rows, header, tail, bottom = () => 0, keyed, padding = 0, bleed = false, top: above = padding } = options
    const top = () => (typeof header?.height === "function" ? header.height() : (header?.height ?? 0))
    const port = signal<Viewport>({ x: 0, y: 0, top: 0, width: 0, height: 0 })
    const width = yield* memo(() => port().width)
    const count = yield* memo(() => rows()?.total() ?? 0)
    const layout = yield* memo(() => grid(width(), count(), { ...options, right: options.right?.(), header: top(), footer: bottom() + (tail?.height() ?? 0) }))
    // The first screen comes without spare rows, so that it is there sooner. They follow right after, or as soon as it scrolls
    const spare = signal(false)
    const range = computed(() => { const { y, height } = port(); return layout().range(y, height, spare()) })
    const start = yield* memo(() => range()[0]), end = yield* memo(() => range()[1])
    const later = yield* forker()
    yield* watch(yield* memo(() => { const { y, top, height } = port(); return height === 0 || count() === 0 ? "empty" : y === -top ? "still" : "moved" }), (now) => {
      if (now === "moved") spare.set(true)
      if (now === "still") later(Effect.andThen(Effect.sleep(16), Effect.sync(() => spare.set(true))))
    })
    /** Scrolling on request. Treat it as already there, so the cells that should appear arrive in the same frame as the scroll; if it went too far, the platform reports the actual position */
    const offset = signal<{ readonly y: number; readonly smooth?: boolean } | undefined>(undefined)
    const scrollTo = (y: number) => { offset.set({ y }); port.set({ ...port(), y }) }

    // ---- Drag to reorder: which item is held and where the mouse is; everything else is computed ----
    const held = signal<{ readonly key: number; readonly item: A; readonly y: number; readonly grip: number } | undefined>(undefined)
    const from = computed(() => { const h = held(); return h ? keyed!.find(h.key) : -1 })
    /** Top edge of the held item, which never leaves the list */
    const floating = computed(() => { const h = held(), g = layout(); return h ? Math.max(g.rect(0).y, Math.min(g.rect(count() - 1).y, port().y + h.y - h.grip)) : 0 })
    const to = computed(() => (from() < 0 ? -1 : Math.round(layout().slot(floating()))))
    const drag = (index: number, { phase, y }: Drag) => {
      const item = rows()?.at(index), h = held()
      if (phase === "begin") { if (item !== undefined) held.set({ key: keyed!.of(item), item, y, grip: port().y + y - layout().rect(index).y }) }
      else if (h && phase === "cancel") held.set(undefined)
      else if (h) {
        held.set({ ...h, y })
        if (phase !== "end") return
        const [f, t] = [from(), to()], next = rows()?.at(t < f ? t : t + 1)
        if (f >= 0 && t !== f) keyed!.onMove!(h.key, next && keyed!.of(next))
        held.set(undefined)
      }
    }
    const liftedFrom = yield* memo(from), liftedTo = yield* memo(to)
    if (keyed) {
      yield* Effect.addFinalizer(() => Effect.sync(() => held.set(undefined)))
      // If the held item disappears from the list (say, it was its turn to play), let go
      yield* watch(() => held() !== undefined && liftedFrom() < 0 && from() < 0, (gone) => { if (gone) held.set(undefined) })
      // Keep scrolling even while the mouse rests at the edge
      const pull = Effect.sync(() => { const h = held(), v = port(), by = h ? edgePull(h.y, v.top, v.height - bottom() - (v.bottom ?? 0)) : 0; if (by) scrollTo(v.y + by) })
      yield* changes(() => held() !== undefined).pipe(
        Stream.switchMap((on) => (on ? Stream.fromEffect(Effect.forever(Effect.andThen(pull, Effect.sleep(16)))) : Stream.empty)), Stream.runDrain, Effect.forkScoped)
      // The list changed: follow the topmost visible row wherever it went, or return to the top if it is gone. If already at the top, stay
      let seen: { readonly rows: unknown; readonly key: number; readonly slot: number } | undefined
      yield* watch(() => ({ list: rows(), g: layout(), v: port(), f: from(), t: to() }), ({ list, g, v, f, t }) => {
        if (seen && seen.rows !== list) {
          const i = keyed.find(seen.key), y = i < 0 ? -v.top : v.y + (shifted(i, f, t) - seen.slot) * g.step
          seen = undefined
          if (y !== v.y) return scrollTo(Math.max(-v.top, y))
        }
        const slot = Math.floor(g.slot(v.y + v.top)), item = slot < 0 ? undefined : list?.at(occupant(slot, f, t))
        seen = item === undefined ? undefined : { rows: list, key: keyed.of(item), slot }
      })
    }

    let topic: string | undefined
    yield* watch(rows, (list) => {
      if (topic !== undefined && list && list.topic !== topic) scrollTo(-port().top)
      topic = list?.topic ?? topic
    })

    let jumped: Jump | undefined
    if (options.jump) yield* watch(() => (count() > 0 && width() > 0 ? options.jump!() : undefined), (to) => {
      if (!to || to === jumped) return
      jumped = to
      const g = layout(), v = port(), { y } = g.rect(to.index)
      const covered = v.bottom ?? 0
      const at = to.at === "top" ? y - v.top - above : y + g.cellHeight / 2 - v.top - (v.height - v.top - bottom() - covered) / 2
      const end = Math.max(-v.top, Math.min(at, g.contentHeight - v.height + covered))
      if (to.smooth) offset.set({ y: end, smooth: true }); else scrollTo(end)
    })

    // Which items are at the visible positions now. The held one is drawn separately and does not count
    const indexes = () => {
      const from = start(), length = Math.max(0, end() - from), f = liftedFrom(), t = liftedTo()
      const all = Array.from({ length }, (_, i) => occupant(from + i, f, t))
      return f < 0 ? all : all.filter((i) => i !== f)
    }
    // Tell the source whenever the view moves or the list is replaced
    yield* watch(() => ({ source: rows(), from: start(), to: end() }), ({ source, from, to }) => { if (to > from) source?.need?.(from, to) })

    const place = (index: number) => layout().rect(shifted(index, liftedFrom(), liftedTo()))
    const cells = reused(indexes, () => end() - start(), (index) =>
      cell({
        x: () => place(index()).x,
        y: () => place(index()).y,
        width: () => layout().cellWidth,
        height: () => layout().cellHeight,
        // Slide when moving aside; a reused cell jumps far and should not be animated
        glide: keyed?.onMove && (() => (liftedFrom() < 0 ? 0 : layout().step)),
        onDrag: keyed?.onMove && ((e: Drag) => drag(index(), e)),
      }, view(() => rows()?.at(index()), index)))
    const lifted = when(() => held() !== undefined, () =>
      cell({ x: padding, y: floating, width: () => layout().cellWidth, height: () => layout().cellHeight },
        glass({ radius: 8, grow: 1, align: "stretch" }, view(() => held()?.item, liftedFrom))))
    const content = { height: () => layout().contentHeight }
    const side = bleed ? 0 : padding, wide = () => Math.max(0, width() - side * 2)
    const rear = tail && cell({ x: side, y: () => layout().contentHeight - tail.height() - bottom(), width: wide, height: tail.height }, tail.view)
    return yield* viewport({ grow: 1, id: options.id, offset, ...(options.bare && { bare: options.bare }), ...(options.fades !== undefined && { fades: options.fades }), ...(options.refresh && { refreshing: options.refresh.on, onRefresh: options.refresh.start }), ...(options.onBrowse && { onBrowse: options.onBrowse }), onViewport: (v) => port.set(v) },
      free(content, ...(header ? [cell({ x: side, y: above, width: wide, height: header.height }, header.view)] : []), cells, ...(rear ? [rear] : []), ...(keyed?.onMove ? [lifted] : [])))
  }) as any

/** A row that scrolls sideways. Like virtual, only the visible ones exist. */
export const shelf = <A, R = never>(
  options: { readonly id: string; readonly items: Read<ReadonlyArray<A>>; readonly width: number; readonly height: number; readonly gap?: number; readonly padding?: number },
  view: (item: Read<A | undefined>, index: Read<number>) => View<never, R>,
): Effect.Effect<UINode, never, R | Kit | Host | Scope.Scope> =>
  Effect.gen(function* () {
    const { id, items, width, height, gap = 0, padding = 0 } = options
    const step = width + gap
    const port = signal<Viewport>({ x: 0, y: 0, top: 0, width: 0, height: 0 })
    const room = yield* memo(() => (port().width > 0 ? Math.ceil(port().width / step) + 3 : 0)) // one spare on either side
    const start = yield* memo(() => Math.max(0, Math.min(items().length - room(), Math.floor((port().x - padding) / step) - 1)))
    const indexes = () => { const from = start(); return Array.from({ length: Math.min(room(), items().length) }, (_, i) => from + i) }
    return yield* viewport({ id, height, sideways: true, onViewport: (v) => port.set(v) },
      free({ width: () => Math.max(0, padding * 2 + items().length * step - gap), height },
        reused(indexes, room, (index) => cell({ x: () => padding + index() * step, y: 0, width, height }, view(() => items()[index()], index)))))
  }) as any

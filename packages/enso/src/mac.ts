// Controls only macOS has, on top of the ones it shares with iOS (kit.ts). A component that uses them carries the Mac dependency,
// so building it for the web or iOS is a type error.

import { Context, Effect, type Scope } from "effect"
import { type Built as Made, type Handler, maker, type Value } from "./controls.js"
import { bar, type Kit, type Menu, panel, type PanelProps, type ToolbarAction } from "./kit.js"
import { type Child, type Host, type HostOps, type UINode, type View, when } from "./render.js"
import { type Read, signal } from "./signal.js"
import type { BoxProps, TextSize } from "./ui.js"

export * from "./kit.js"

export class Mac extends Context.Service<Mac, HostOps>()("enso/Mac") {}
type Built<P, C extends ReadonlyArray<unknown> = []> = Made<Mac, P, C>
const make = maker(Mac)

/**
 * Something drawn elsewhere. sheet drops from the top of the window and blocks everything behind it until closed; window is a separate window; mini is a small window that always floats in front, and the main window is put away while it is open.
 * The height follows the content. When the user wants to close it (Esc, close button), onClose is told, and whether it closes is decided here.
 */
type Paned = <const P extends BoxProps & {
  readonly kind: "sheet" | "window" | "mini"; readonly title: Value<string>; readonly width: number; readonly onClose: Handler<void>
}, C extends ReadonlyArray<Child>>(props: P, ...children: C) => Built<P, C>
export const pane: Paned = make("pane")

/** What a sidebar lies on: the desktop shows through, blurred. With `EnsoApp(edgeToEdge: true)` it reaches the top of the window, and belowToolbar keeps its content clear of the window's buttons */
export const sidebar: <const P extends PanelProps, C extends ReadonlyArray<Child>>(props: P, ...children: C) => Built<P, C> = make("sidebar")

/** An input of several lines, without a border, that grows with its text. Return submits, ⇧Return starts a new line; without onSubmit, Return starts one too */
export const textArea = <P extends {
  id?: string; label: string; value: Value<string>; placeholder?: Value<string>; size?: TextSize; width?: Value<number>; grow?: number
  /** It gets no higher than this; the text scrolls from there on */
  most?: number
  focus?: Value<boolean>; onFocus?: Handler<boolean>; onInput: Handler<string>; onSubmit?: Handler<void>
}>(props: P): Built<P> => make("text-area")(props)

const gripWidth = 7
/**
 * Two parts next to each other with a line in between that can be dragged. side comes and goes with open, and has this share of the width.
 * onShare is told all the while it is being dragged; whether that is kept is decided there. The identifier is the line's.
 */
export const split = <R = never, R2 = never>(
  { id, label, share, onShare, open = () => true, within: [least, most] = [0.25, 0.75] }: {
    readonly id: string
    /** Says what the line does, for screen readers */
    readonly label: string
    readonly share: Read<number>
    readonly onShare: (share: number) => void
    readonly open?: Read<unknown>
    /** The least and the most that side can have */
    readonly within?: readonly [least: number, most: number]
  },
  main: View<never, R>, side: View<never, R2>,
): Effect.Effect<UINode, never, R | R2 | Mac | Kit | Host | Scope.Scope> =>
  Effect.suspend(() => {
    const room = signal(0), kept = (wanted: number) => Math.min(most, Math.max(least, wanted)), now = () => kept(share())
    return bar({ grow: 1, align: "stretch", onResize: ({ width }) => room.set(width) },
      panel({ grow: 1 }, main),
      when(open, () => make("grip")({ id, label, width: gripWidth, value: now, onChange: (wanted: number) => onShare(kept(wanted)) }) as View<never, Mac>),
      when(open, () => panel({ width: () => Math.max(0, Math.round(room() * now()) - gripWidth) }, side)))
  })

/** A command in the menu bar. Write key the way menus show it: "⌥⌘←", "⌘K", "Space".
 * front: brings up the main window first if it is closed. through: usable even while a dialog covers the main window; without it, the command is grayed out then */
export interface Command { readonly title: string; readonly command: string; readonly key?: string; readonly front?: boolean; readonly through?: boolean }
/** A menu in the menu bar; "-" is a separator. name does not change with the language; if it matches one the system already has (the app's name, "Edit", "Window"), the items go at the top of that one */
export interface MenuBar { readonly name: string; readonly title: string; readonly items: ReadonlyArray<Command | "-"> }
/** Window title bar, toolbar and menu bar. An app with nowhere to go back to, nothing to search and no actions leaves all of those out and has no toolbar */
export const chrome = <P extends {
  title: Value<string>; subtitle?: Value<string>
  canGoBack?: Value<boolean>; canGoForward?: Value<boolean>
  onBack?: Handler<void>; onForward?: Handler<void>
  query?: Value<string>; hint?: Value<string>
  actions?: Value<ReadonlyArray<ToolbarAction>>
  /** Keeps only the three window buttons, making room for content that fills the window */
  bare?: Value<boolean>
  menus?: ReadonlyArray<MenuBar>
  /** Accent color: a system color such as "red", or "#RRGGBB"; it can change at any time */
  accent?: Value<string>
  /** A command from the menu bar; Esc is "escape". The window also carries out "find" (go to the search field) itself */
  onSearch?: Handler<string>; onCommand: Handler<string>
  /** Context menu of the Dock icon */
  dock?: Menu
}>({ dock, ...props }: P): Built<P> => make("chrome")({ ...props, menu: dock })

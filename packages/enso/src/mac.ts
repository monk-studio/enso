// Controls only macOS has, on top of the ones it shares with iOS (kit.ts). A component that uses them carries the Mac dependency,
// so building it for the web or iOS is a type error.

import { Context } from "effect"
import { type Built as Made, type Handler, maker, type Value } from "./controls"
import type { Menu, ToolbarAction } from "./kit"
import type { Child, HostOps } from "./render"
import type { BoxProps } from "./ui"

export * from "./kit"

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

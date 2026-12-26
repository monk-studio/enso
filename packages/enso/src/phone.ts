// Controls only iOS has, on top of the ones it shares with the Mac (kit.ts). A component that uses them carries the Phone dependency,
// so building it for the web or the Mac is a type error. "Phone" means the iPad too.

import { Context } from "effect"
import { type Built as Made, type Handler, maker, type Value } from "./controls"
import type { PanelProps, ToolbarAction } from "./kit"
import type { Child, HostOps } from "./render"
import type { BoxProps } from "./ui"

export * from "./kit"

export class Phone extends Context.Service<Phone, HostOps>()("enso/Phone") {}
type Built<P, C extends ReadonlyArray<unknown> = []> = Made<Phone, P, C>
const make = maker(Phone)

/**
 * The whole screen: put it at the very outside. Its children lie on top of one another and reach every edge, under the status bar and all;
 * tabs and stacks keep clear of those by themselves, a box does with `belowToolbar`.
 */
export const screen = <P extends {
  /** Accent color: a system color such as "red", or "#RRGGBB"; it can change at any time */
  accent?: Value<string>
  /** Always light or always dark; without it, whatever the user chose for the system */
  scheme?: Value<"light" | "dark" | undefined>
  /** The screen does not turn itself off */
  awake?: Value<boolean>
  /** Whether there is room for more than an iPhone shows. An iPad window can change from one to the other at any time */
  onWide?: Handler<boolean>
}, C extends ReadonlyArray<Child>>(props: P, ...children: C): Built<P, C> => make("screen")(props, ...children)

/**
 * The bar of tabs, at the bottom of a narrow window; a wide one can also show it as a sidebar.
 * onSelect is told when the user picks one, and `selected` decides what is on screen. Picking the one that is already on screen goes back to its first page.
 */
export const tabs = <P extends { id?: string; selected: Value<string>; onSelect: Handler<string> }, C extends ReadonlyArray<Child>>(props: P, ...children: C): Built<P, C> => make("tabs")(props, ...children)
/** One tab and what it shows, usually a stack. Tabs of the same group stand together in the sidebar, under the group's name */
export const tab = <P extends { id: string; title: Value<string>; symbol: string; group?: string }, C extends Child>(props: P, content: C): Built<P, [C]> => make("tab")(props, content)
/** Floats just above the bar of tabs, such as a mini player. The system draws the glass and decides on the size; a hidden one takes no room */
export const accessory = <P extends Pick<PanelProps, "id" | "visible">, C extends ReadonlyArray<Child>>(props: P, ...children: C): Built<P, C> => make("accessory")(props, ...children)

/**
 * On iOS a button in the bar at the top can also be a small round picture, or a control the app adds itself (the name is the one in Bridge.controls).
 * main is the one that finishes what the page is for, such as Save: the system fills it with the accent color.
 */
export type BarItem = (ToolbarAction & { readonly picture?: string; readonly main?: boolean; readonly enabled?: boolean }) | { readonly id: string; readonly label: string; readonly control: string }
/**
 * Pages on top of one another; the last one is on screen. The user goes back by the button or by a swipe:
 * onBack is told how many pages are left once that is done, and the list has to follow.
 */
export const stack = <P extends { id?: string; onBack: Handler<number> }, C extends ReadonlyArray<Child>>(props: P, ...pages: C): Built<P, C> => make("stack")(props, ...pages)
/** One page of a stack: a title and buttons at the top, its content below them. A scroller in it runs on under the bars by itself; anything else uses `belowToolbar` */
export const page = <P extends {
  id?: string; title?: Value<string>; subtitle?: Value<string>
  /** Buttons on the right and on the left */
  actions?: Value<ReadonlyArray<BarItem>>; leading?: Value<ReadonlyArray<BarItem>>
}, C extends ReadonlyArray<Child>>(props: P, ...children: C): Built<P, C> => make("page")(props, ...children)

/**
 * Something that covers the screen until it is closed. sheet is as tall as its content, tall takes nearly the whole screen, cover takes all of it.
 * The user closes it with a swipe down: onClose is told, and has to take it away. With `stays`, only the app closes it.
 */
export const pane = <const P extends Omit<BoxProps, "width"> & {
  readonly kind: "sheet" | "tall" | "cover"; readonly title: Value<string>; readonly onClose: Handler<void>; readonly stays?: Value<boolean>
  /** Without the title and the button that closes it, for content that has its own */
  readonly bare?: boolean
}, C extends ReadonlyArray<Child>>(props: P, ...children: C): Built<P, C> => make("pane")(props, ...children)

/** The system's own question. destructive marks the button that takes something away. Whichever is pressed has to take the question off the screen */
export const alert = <P extends {
  id?: string; title: string; detail?: string
  buttons: ReadonlyArray<{ readonly id: string; readonly title: string; readonly kind?: "cancel" | "destructive"; readonly onPress: () => void }>
}>(props: P): Built<P> => make("alert")(props)

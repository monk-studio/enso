// Controls only iOS has, on top of the ones it shares with the Mac (kit.ts). A component that uses them carries the Phone dependency,
// so building it for the web or the Mac is a type error. "Phone" means the iPad too.

import { Context } from "effect"
import { type Built as Made, type Handler, maker, type Value } from "./controls.js"
import type { IconButtonProps, Menu, PanelProps, ToolbarAction } from "./kit.js"
import type { Child, HostOps } from "./render.js"
import type { BoxProps, ButtonProps, Color } from "./ui.js"

export * from "./kit.js"

export class Phone extends Context.Service<Phone, HostOps>()("enso/Phone") {}
type Built<P, C extends ReadonlyArray<unknown> = []> = Made<Phone, P, C>
const make = maker(Phone)

export interface Edges { readonly top: number; readonly left: number; readonly bottom: number; readonly right: number }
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
  /** How much of each edge the system covers with the status bar, the home indicator and the camera */
  onEdges?: Handler<Edges>
  /**
   * With this, text grows and shrinks with the size the user set for the whole system, and this is told how large body text is now compared to normal (1).
   * Whatever gives rows and boxes a fixed height has to follow. Without it, text keeps its size
   */
  onScale?: Handler<number>
  /** Its own size, at the start and on every change */
  onResize?: Handler<{ readonly width: number; readonly height: number }>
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
  /** Without the system's bar at the top, for a page that draws its own header. Going back with a swipe still works. Pages of one stack should all have it or all not: a bar that comes and goes makes them jump */
  bare?: boolean
  background?: Color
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

/**
 * A sheet that is part of the screen, like the one in Maps: it rests at one of its heights, never goes away, and leaves what is behind it within reach.
 * A height is a number of points, "medium" (half the screen) or "large", from low to high. `at` says where it rests; onMove is told where the user let go of it, and `at` has to follow.
 * It rises with what comes into it: a page pushed at the same moment is there at once.
 */
export const drawer = <const P extends {
  id?: string
  heights: ReadonlyArray<number | "medium" | "large">
  at: Value<P["heights"][number]>
  onMove: Handler<P["heights"][number]>
  /** Up to this height, what is behind can still be touched and is not dimmed */
  behind: P["heights"][number]
  background?: Color
}, C extends ReadonlyArray<Child>>(props: P, ...children: C): Built<P, C> => make("drawer")(props, ...children)

/** A panel that floats above what is behind it, such as one at the side where there is no need for a drawer. Its corners run parallel to those of the screen where it is close to them */
export const card = <P extends { id?: string; background: Color; width?: Value<number>; height?: Value<number>; grow?: number }, C extends ReadonlyArray<Child>>(props: P, ...children: C): Built<P, C> => make("card")(props, ...children)

/** A round button of glass with only an icon, for what floats above other content */
export const glassButton = <P extends Omit<IconButtonProps, "color">>(props: P): Built<P> => make("icon-button")({ size: "large", weight: "regular", ...props, glass: true })
/** A button that opens a menu */
export const menuButton = <P extends Omit<ButtonProps, "onPress"> & { readonly menu: Menu }>(props: P, label: Value<string>): Built<P> => make("button")({ ...props, text: label })

/** The system's own question. destructive marks the button that takes something away. Whichever is pressed has to take the question off the screen */
export const alert = <P extends {
  id?: string; title: string; detail?: string
  buttons: ReadonlyArray<{ readonly id: string; readonly title: string; readonly kind?: "cancel" | "destructive"; readonly onPress: () => void }>
}>(props: P): Built<P> => make("alert")(props)

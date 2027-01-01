// Controls for tvOS, on top of the ones it shares with the Mac and iOS (kit.ts). A component that uses them carries the Tv dependency,
// so building it for anything else is a type error.
//
// Nobody touches a TV: one thing at a time has the focus, the remote moves it to whatever lies in that direction, and Select presses it.
// Whatever can be pressed can have it, and scrollers follow it, so most of an app says nothing about it.

import { Context } from "effect"
import { type Built as Made, type Handler, maker, type Value } from "./controls.js"
import { type PanelProps, virtual as grid } from "./kit.js"
import type { Child, HostOps } from "./render.js"
import type { BoxProps, Color } from "./ui.js"

export * from "./kit.js"

export class Tv extends Context.Service<Tv, HostOps>()("enso/Tv") {}
type Built<P, C extends ReadonlyArray<unknown> = []> = Made<Tv, P, C>
const make = maker(Tv)

export type Direction = "up" | "down" | "left" | "right"
export interface FocusProps extends PanelProps {
  /** Gets the focus when it appears, or when this becomes true. Only the user takes it away again, so false does nothing */
  readonly focus?: Value<boolean>
  /** The focus came to it, or to something in it; or it went elsewhere */
  readonly onFocus?: Handler<boolean>
  /** false: it looks the same with the focus as without. Otherwise it comes closer, as the system's own things do. A number says how many points longer its longer side gets */
  readonly lift?: boolean | number
  /** How large it is drawn, with everything in it. Takes no part in layout */
  readonly scale?: Value<number>
  /** With the focus, its background alone reaches this much further, above and below and on either side. That comes on top of `lift`; 0 there leaves what is on it as it is */
  readonly swells?: readonly [vertical: number, horizontal: number]
  /** false: it looks the same while it is not `enabled` */
  readonly dims?: boolean
  /** The focus gets into it from anywhere beside it, even if nothing in it lies straight ahead, and goes back to what had it last */
  readonly group?: boolean
  /** While it has the focus itself, directions come here, by button or by swipe, and the focus stays. With this it can have the focus even if it cannot be pressed */
  readonly onMove?: Handler<Direction>
  /** Holding a direction calls onMove again and again */
  readonly repeats?: boolean
  /** The Menu button, while the focus is on it or in it. Without this, Menu goes back a page or leaves the app, which Apple wants it to do on an app's first screen */
  readonly onExit?: Handler<void>
  /** false: Menu does what it does without onExit, for as long as that is so */
  readonly keepsExit?: Value<boolean>
  /** The play/pause button, while the focus is on it or in it */
  readonly onPlayPause?: Handler<void>
}
type Panel = <const P extends FocusProps, C extends ReadonlyArray<Child>>(props: P, ...children: C) => Built<P, C>
/** As in kit, with what a TV adds */
export const panel: Panel = make("column")
export const bar: Panel = make("row")
export const overlay: Panel = make("overlay")

/** As in kit. The focus can only go to cells that exist, and someone pressing down quickly is ahead of the scrolling, so more of them do */
export const virtual: typeof grid = (options, view) => grid({ spare: 4, ...options }, view)

/** The whole screen: put it at the very outside. Its children lie on top of one another and reach every edge; a box keeps clear of what some TVs cut off with `belowToolbar` */
export const screen = <P extends {
  /** Accent color: a system color such as "red", or "#RRGGBB"; it can change at any time */
  accent?: Value<string>
  /** Always light or always dark; without it, whatever the user chose for the system */
  scheme?: Value<"light" | "dark" | undefined>
  /** No screen saver */
  awake?: Value<boolean>
  /** How much of each edge some TVs cut off */
  onEdges?: Handler<{ readonly top: number; readonly left: number; readonly bottom: number; readonly right: number }>
  /** Its own size, at the start and on every change */
  onResize?: Handler<{ readonly width: number; readonly height: number }>
}, C extends ReadonlyArray<Child>>(props: P, ...children: C): Built<P, C> => make("screen")(props, ...children)

/** Pages on top of one another; the last one is on screen. Menu goes back: onBack is told how many pages are left once that is done, and the list has to follow */
export const stack = <P extends { id?: string; onBack: Handler<number> }, C extends ReadonlyArray<Child>>(props: P, ...pages: C): Built<P, C> => make("stack")(props, ...pages)
/** One page of a stack, with its title at the top */
export const page = <P extends {
  /** Without the system's bar at the top, for a page that draws its own title. Pages of one stack should all have it or all not */
  bare?: boolean
  background?: Color
  id?: string; title?: Value<string>
  /** The system has it rather dark on black */
  titleColor?: Color
}, C extends ReadonlyArray<Child>>(props: P, ...children: C): Built<P, C> => make("page")(props, ...children)

/** Covers the screen until it is closed. Menu closes it: onClose is told, and has to take it away. With `stays`, only the app closes it. Without a background, what is behind it shows. With `bleeds` it reaches the left and right edges of the screen, which some TVs cut off; pages in it keep clear of them by themselves */
export const cover = <const P extends Omit<BoxProps, "width"> & { readonly title: Value<string>; readonly onClose: Handler<void>; readonly stays?: Value<boolean>; readonly bleeds?: boolean }, C extends ReadonlyArray<Child>>(
  props: P, ...children: C
): Built<P, C> => make("pane")({ kind: "cover", ...props }, ...children)

/** The system's own question. destructive marks the button that takes something away. Whichever is pressed has to take the question off the screen */
export const alert = <P extends {
  id?: string; title: string; detail?: string
  buttons: ReadonlyArray<{ readonly id: string; readonly title: string; readonly kind?: "cancel" | "destructive"; readonly onPress: () => void }>
}>(props: P): Built<P> => make("alert")(props)

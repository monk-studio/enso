// Cross-platform controls: a component written with only these runs on the web, macOS and iOS.

import { Context, Effect, type Scope } from "effect"
import { type Child, element, type ErrorOf, type HandlerNeeds, Host, type NeedsOf, type UINode } from "./render.js"
import type { Read } from "./signal.js"

type Value<A> = A | Read<A>
type Handler<A> = (payload: A) => void | Effect.Effect<unknown, never, any>

/**
 * Semantic colors: each platform maps them to its own system colors, and dark mode follows. fill is for what lies on any background, such as a search field.
 * #RRGGBBAA carries opacity, and "#FFFDF9/#1C1B18" is one color for light mode and one for dark.
 */
export type Color = "label" | "secondary" | "tertiary" | "accent" | "danger" | "card" | "fill" | "separator" | "clear" | `#${string}`

interface Common {
  /** Identifier; tests find controls by it */
  readonly id?: Value<string>
  /** Share of the remaining space to fill */
  readonly grow?: number
  readonly width?: Value<number>
  readonly height?: Value<number>
  readonly opacity?: Value<number>
}
export interface BoxProps extends Common {
  readonly gap?: number
  /** As in CSS: one number for every side, [vertical, horizontal], or [top, horizontal, bottom] */
  readonly padding?: number | readonly [vertical: number, horizontal: number] | readonly [top: number, horizontal: number, bottom: number]
  readonly align?: "start" | "center" | "end" | "stretch"
  readonly justify?: "start" | "center" | "end" | "between"
  readonly background?: Value<Color>
  readonly radius?: number
}
/** Points, or a name: what reads well on a Mac is too small on a phone, so each platform has its own size for these. Without one it is "body" */
export type TextSize = number | "small" | "medium" | "body" | "large" | "title"
export interface TextProps extends Common {
  readonly size?: TextSize
  readonly weight?: "regular" | "medium" | "semibold" | "bold"
  readonly color?: Value<Color>
  readonly strike?: Value<boolean>
  /** The system's typeface with serifs */
  readonly serif?: boolean
  /** All characters equally wide, for code and numbers */
  readonly mono?: boolean
  /** Can be selected with the mouse and copied; on iOS, touching and holding it offers to copy all of it */
  readonly selectable?: boolean
  /** Every line centered */
  readonly centered?: boolean
}
export interface ButtonProps extends Common {
  readonly onPress: Handler<void>
  /** glass floats above the content behind it, on iOS; elsewhere it looks like normal and primary */
  readonly kind?: "normal" | "primary" | "plain" | "glass" | "glass-primary"
  readonly large?: boolean
  readonly enabled?: Value<boolean>
  /** System icon in front of the text; the web has none */
  readonly symbol?: string
}
export interface InputProps extends Common {
  readonly value: Value<string>
  readonly placeholder?: string
  /** Of what is typed. Without it, as large as the platform has it */
  readonly size?: Value<TextSize>
  readonly weight?: "regular" | "medium" | "semibold" | "bold"
  readonly onInput: Handler<string>
  readonly onSubmit?: Handler<void>
  /** Has the cursor as soon as it appears. As a signal it puts the cursor there or takes it away at any time; then onFocus has to keep the signal up to date */
  readonly focus?: Value<boolean>
  readonly onFocus?: Handler<boolean>
  /** What goes in it. iOS brings the keyboard to match and leaves out capitals and corrections */
  readonly expects?: "url" | "username" | "email" | "search" | "code"
  /** What the key that ends typing says; onSubmit hears it. A Mac's has nothing on it that could change */
  readonly submit?: "next" | "go" | "search"
}
export interface ToggleProps extends Common {
  readonly value: Value<boolean>
  readonly enabled?: Value<boolean>
  readonly onChange: Handler<boolean>
  /** Name for screen readers */
  readonly label: Value<string>
}

type Built<P, C extends ReadonlyArray<unknown> = []> = Effect.Effect<
  UINode,
  ErrorOf<C[number]>,
  HandlerNeeds<P> | NeedsOf<C[number]> | Host | Scope.Scope
>

const make = (type: string, props: object, children: ReadonlyArray<Child> = []): any =>
  Effect.contextWith((context: Context.Context<any>) =>
    element(Context.get(context, Host), context, type, props as Record<string, unknown>, children),
  )

const box = (type: string) =>
  <const P extends BoxProps, C extends ReadonlyArray<Child>>(props: P, ...children: C): Built<P, C> =>
    make(type, props, children)

export const column = box("column")
export const row = box("row")
/** Scrolls vertically when the content overflows */
export const scroll = box("scroll")
export const spacer = (): Built<{}> => make("row", { grow: 1 })

/** Text. A function among the pieces is reactive. */
export const text = <P extends TextProps>(
  props: P,
  ...parts: ReadonlyArray<string | number | Read<string | number>>
): Built<P> => {
  const read = () => parts.map((p) => (typeof p === "function" ? p() : p)).join("")
  return make("text", { ...props, text: parts.some((p) => typeof p === "function") ? read : read() })
}
export const button = <P extends ButtonProps>(props: P, label: Value<string>): Built<P> =>
  make("button", { ...props, text: label })
export const input = <P extends InputProps>(props: P): Built<P> => make("input", props)
/** Hides what is typed */
export const password = <P extends InputProps>(props: P): Built<P> => make("password", props)
export const toggle = <P extends ToggleProps>(props: P): Built<P> => make("toggle", props)

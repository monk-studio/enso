// Cross-platform controls: a component written with only these runs on the web, macOS and iOS.

import { Context, Effect, type Scope } from "effect"
import { type Child, element, type ErrorOf, type HandlerNeeds, Host, type NeedsOf, type UINode } from "./render"
import type { Read } from "./signal"

type Value<A> = A | Read<A>
type Handler<A> = (payload: A) => void | Effect.Effect<unknown, never, any>

/** Semantic colors: each platform maps them to its own system colors, and dark mode follows. #RRGGBBAA carries opacity. */
export type Color = "label" | "secondary" | "accent" | "danger" | "card" | "separator" | "clear" | `#${string}`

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
  readonly padding?: number
  readonly align?: "start" | "center" | "end" | "stretch"
  readonly justify?: "start" | "center" | "end" | "between"
  readonly background?: Value<Color>
  readonly radius?: number
}
/** Points, or a name: what reads well on a Mac is too small on a phone, so each platform has its own size for these. Without one it is "body" */
export type TextSize = number | "small" | "medium" | "body" | "large" | "title"
export interface TextProps extends Common {
  readonly size?: TextSize
  readonly weight?: "regular" | "semibold" | "bold"
  readonly color?: Value<Color>
  readonly strike?: Value<boolean>
  /** All characters equally wide, for code and numbers */
  readonly mono?: boolean
  /** Can be selected with the mouse and copied */
  readonly selectable?: boolean
  /** Every line centered */
  readonly centered?: boolean
}
export interface ButtonProps extends Common {
  readonly onPress: Handler<void>
  readonly kind?: "normal" | "primary" | "plain"
  readonly enabled?: Value<boolean>
  /** System icon in front of the text; the web has none */
  readonly symbol?: string
}
export interface InputProps extends Common {
  readonly value: Value<string>
  readonly placeholder?: string
  readonly onInput: Handler<string>
  readonly onSubmit?: Handler<void>
  /** Has the cursor as soon as it appears */
  readonly focus?: boolean
  /** What goes in it. iOS brings the keyboard to match and leaves out capitals and corrections */
  readonly expects?: "url" | "username" | "search" | "code"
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

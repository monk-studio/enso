// 跨端控件：只用这里的东西写组件，就能在网页、macOS 和 iOS 上跑。

import { Context, Effect, type Scope } from "effect"
import { type Child, element, type ErrorOf, type HandlerNeeds, Host, type NeedsOf, type UINode } from "./render"
import type { Read } from "./signal"

type Value<A> = A | Read<A>
type Handler<A> = (payload: A) => void | Effect.Effect<unknown, never, any>

/** 语义色：各平台映射到自己的系统色，深色模式自动跟随。写 #RRGGBBAA 可以带不透明度。 */
export type Color = "label" | "secondary" | "accent" | "danger" | "card" | "separator" | "clear" | `#${string}`

interface Common {
  /** 标识，测试靠它找控件 */
  readonly id?: Value<string>
  /** 占满剩余空间的比例 */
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
export interface TextProps extends Common {
  readonly size?: number
  readonly weight?: "regular" | "semibold" | "bold"
  readonly color?: Value<Color>
  readonly strike?: Value<boolean>
  /** 每个字一样宽，给代码和数字码用 */
  readonly mono?: boolean
  /** 能用鼠标选中、拷贝 */
  readonly selectable?: boolean
  /** 每一行都居中 */
  readonly centered?: boolean
}
export interface ButtonProps extends Common {
  readonly onPress: Handler<void>
  readonly kind?: "normal" | "primary" | "plain"
  readonly enabled?: Value<boolean>
  /** 文字前面的系统图标；网页上没有 */
  readonly symbol?: string
}
export interface InputProps extends Common {
  readonly value: Value<string>
  readonly placeholder?: string
  readonly onInput: Handler<string>
  readonly onSubmit?: Handler<void>
  /** 一出现光标就在里面 */
  readonly focus?: boolean
}
export interface ToggleProps extends Common {
  readonly value: Value<boolean>
  readonly onChange: Handler<boolean>
  /** 给读屏软件用的名字 */
  readonly label: Value<string>
}

type Built<P, C extends ReadonlyArray<unknown> = []> = Effect.Effect<
  UINode,
  ErrorOf<C[number]>,
  HandlerNeeds<P> | NeedsOf<C[number]> | Host | Scope.Scope
>

const make = (type: string, props: object, children: ReadonlyArray<Child> = []): any =>
  Effect.contextWith((context: Context.Context<any>) =>
    element(Context.get(context, Host) as Host["Service"], context, type, props as Record<string, unknown>, children),
  )

const box = (type: string) =>
  <const P extends BoxProps, C extends ReadonlyArray<Child>>(props: P, ...children: C): Built<P, C> =>
    make(type, props, children)

export const column = box("column")
export const row = box("row")
/** 内容超出时竖向滚动 */
export const scroll = box("scroll")
export const spacer = (): Built<{}> => make("row", { grow: 1 })

/** 文字。片段里写函数就是响应式的。 */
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
/** 输入时不显示内容 */
export const password = <P extends InputProps>(props: P): Built<P> => make("password", props)
export const toggle = <P extends ToggleProps>(props: P): Built<P> => make("toggle", props)

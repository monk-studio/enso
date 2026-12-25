// macOS 专属控件。用到它们的组件会带上 Mac 依赖，拿去编网页或 iOS 会报类型错误。

import { Context, Effect, type Scope, Stream } from "effect"
import { changes, memo, watch } from "./core"
import { edgePull, grid, type GridOptions, occupant, shifted } from "./grid"
import { type Child, each, element, when, type ErrorOf, type HandlerNeeds, Host, type HostOps, type NeedsOf, type UINode, type View } from "./render"
import { computed, type Read, signal } from "./signal"
import type { BoxProps, Color } from "./ui"

export class Mac extends Context.Service<Mac, HostOps>()("enso/Mac") {}

type Value<A> = A | Read<A>
type Handler<A> = (payload: A) => void | Effect.Effect<unknown, never, any>
type Built<P, C extends ReadonlyArray<unknown> = []> = Effect.Effect<
  UINode, ErrorOf<C[number]>, HandlerNeeds<P> | NeedsOf<C[number]> | Mac | Host | Scope.Scope
>

const make = (type: string) => ({ menu, ...props }: Record<string, any>, ...children: ReadonlyArray<Child>): any =>
  Effect.contextWith((context: Context.Context<any>) =>
    // 菜单不是响应式的属性，包一层，免得被当成信号去订阅
    element(Context.get(context, Mac) as HostOps, context, type, menu ? { ...props, menu: { open: menu } } : props, children))

export interface MenuItem {
  /** "-" 是分隔线 */
  readonly title: string
  readonly onSelect?: () => void
  readonly symbol?: string
  readonly checked?: boolean
  readonly enabled?: boolean
  /** 子菜单 */
  readonly items?: ReadonlyArray<MenuItem>
}
export const divider: MenuItem = { title: "-" }
/** 每次点开时才算，所以总是最新的，平时一点开销都没有 */
export type Menu = () => ReadonlyArray<MenuItem>
export interface PanelProps extends BoxProps {
  /** 隐藏时不参与布局，但内容和滚动位置都保留 */
  readonly visible?: Value<boolean>
  /** false 就变淡，点了也没用 */
  readonly enabled?: Value<boolean>
  /** 给读屏软件用的名字 */
  readonly label?: Value<string>
  /** 几个里选中了这个；读屏软件会念出来 */
  readonly selected?: Value<boolean>
  readonly onPress?: Handler<void>
  /** 只给了它，就要双击才算数 */
  readonly onDoublePress?: Handler<void>
  readonly onHover?: Handler<boolean>
  /** 内容从工具栏下面开始 */
  readonly belowToolbar?: Value<boolean>
  /** 右键菜单 */
  readonly menu?: Menu
  /** 空白处也挡住点击，不让后面的东西被点到 */
  readonly solid?: boolean
  /** 自己有多大；一开始和每次变化时 */
  readonly onResize?: Handler<{ readonly width: number; readonly height: number }>
  /** 放进正在显示的界面、又从那里拿走时：淡入淡出，或者从右边滑进滑出。只是画面，位置和内容立刻就是最终的 */
  readonly transition?: "fade" | "trailing"
  /** 位置变了、大小没变时滑过去，最远滑这么多；再远就直接到位 */
  readonly glide?: Value<number>
  /** 垫在内容下面的渐变，从上到下；at 是 0 到 1 */
  readonly gradient?: ReadonlyArray<{ readonly at: number; readonly color: Color }>
  /** 横排放不下时，差的宽度由给了 shrink 的几个分担；不给就不缩 */
  readonly shrink?: number
}
type Panel = <const P extends PanelProps, C extends ReadonlyArray<Child>>(props: P, ...children: C) => Built<P, C>
/** 可以点击、悬停、右键的容器 */
export const panel: Panel = make("column")
export const bar: Panel = make("row")
/** 孩子层层叠放，各自占满 */
export const overlay: Panel = make("overlay")
/** 系统的液态玻璃 */
export const glass: Panel = make("glass")

export interface ImageProps {
  /** 没有图片时用哪个图标代替；大小和颜色用 size、color */
  readonly fallback?: Value<string>
  readonly id?: Value<string>
  /** 高 = 宽 × aspect */
  readonly aspect?: number
  /** "symbol:play.fill" 是系统图标，"https://…" 是网络图片，"cover:…" 是示例封面 */
  readonly source: Value<string>
  readonly width?: Value<number>
  readonly height?: Value<number>
  readonly size?: number
  readonly color?: Value<Color>
  readonly radius?: number
  readonly opacity?: Value<number>
  /** 模糊成一片颜色，当背景用 */
  readonly blur?: boolean
  /** 动图就让它动起来；平时只显示第一帧 */
  readonly animated?: boolean
}
export const image = <P extends ImageProps>(props: P): Built<P> => make("image")(props)

/** 只有图标的按钮；label 给读屏软件和悬停提示用。给了 menu，点下去就是打开菜单 */
export const iconButton = <P extends { id?: Value<string>; visible?: Value<boolean>; enabled?: Value<boolean>; symbol: Value<string>; label: Value<string>; size?: number; width?: number; height?: number; color?: Value<Color>; onPress?: Handler<void>; menu?: Menu }>(
  props: P,
): Built<P> => make("icon-button")(props)

/** 忙着的小圈。给了 value（0 到 1）就是一根走着的进度条 */
export const progress = (props: { readonly id?: string; readonly label: Value<string>; readonly value?: Value<number>; readonly width?: number }): Built<typeof props> => make("progress")(props)
/** App 自己在原生端加的控件，名字对应 Bridge.controls 里的 */
export const custom = (type: string) => <P extends { readonly id?: string; readonly label: string; readonly [key: string]: unknown }>(props: P): Built<P> => make(type)(props)

/** 松手才是 onChange；拖着的时候 onSlide 随时报告到了哪里，松手后是 null。look 是 "bar" 就是没有把手的一条 */
export const slider = <P extends { id?: string; value: Value<number>; max: Value<number>; label: string; look?: "bar"; height?: number; grow?: number; width?: number; onChange: Handler<number>; onSlide?: Handler<number | null> }>(
  props: P,
): Built<P> => make("slider")(props)

/** 单行文字，放不下就省略。列表格子里用它，测量很便宜。 */
export const line = <P extends { id?: Value<string>; visible?: Value<boolean>; text: Value<string>; size?: number; weight?: "regular" | "semibold" | "bold"; color?: Value<Color>; grow?: number; shrink?: number; width?: number; height?: number }>(
  props: P,
): Built<P> => make("text")({ lines: 1, ...props })

/** 没有边框的大输入框，整块界面就围着它转的那种 */
export const field = <P extends { id: string; value: Value<string>; placeholder: string; size: number; height?: number; onInput: Handler<string>; onSubmit?: Handler<void> }>(props: P): Built<P> => make("input")({ ...props, look: "plain" })

/** 逐字亮起来的文字：前 lit 个字（UTF-16）是亮的，后面的暗着；变的时候淡过去 */
export const karaoke = <P extends { id?: Value<string>; text: Value<string>; lit: Value<number>; size?: number; weight?: "regular" | "semibold" | "bold" }>(props: P): Built<P> => make("text")(props)

/** 下拉选择 */
export const select = <P extends { id?: string; enabled?: Value<boolean>; label: string; value: Value<string>; options: Value<ReadonlyArray<{ readonly value: string; readonly title: string }>>; width?: number; onChange: Handler<string> }>(
  props: P,
): Built<P> => make("select")(props)

/**
 * 画在别处的一块。sheet 从窗口顶上落下来，关掉之前后面的都点不了；window 是单独的窗口；mini 是一直浮在最前面的小窗口，它开着时主窗口就收起来。
 * 高度跟着内容走。用户要关（Esc、关闭按钮）时只是告诉 onClose，关不关由这边决定。
 */
type Paned = <const P extends BoxProps & {
  readonly kind: "sheet" | "window" | "mini"; readonly title: Value<string>; readonly width: number; readonly onClose: Handler<void>
}, C extends ReadonlyArray<Child>>(props: P, ...children: C) => Built<P, C>
export const pane: Paned = make("pane")

/** 工具栏上的一个按钮：点下去做一件事，或者打开菜单 */
export type ToolbarAction = { readonly id: string; readonly symbol: string; readonly label: string } & ({ readonly menu: Menu } | { readonly onPress: () => void })
/** 菜单栏里的一条命令。key 写成菜单上看到的样子："⌥⌘←"、"⌘K"、"Space"。
 * front：主窗口关着的话，先叫出来。through：有弹窗盖着主窗口时也能用；不写的那时候是灰的 */
export interface Command { readonly title: string; readonly command: string; readonly key?: string; readonly front?: boolean; readonly through?: boolean }
/** 菜单栏里的一个菜单，"-" 是分隔线。name 不随语言变；和系统本来就有的（"Finer"、"Edit"、"Window"）同名，就加在它最前面 */
export interface MenuBar { readonly name: string; readonly title: string; readonly items: ReadonlyArray<Command | "-"> }
/** 窗口标题栏、工具栏和菜单栏 */
export const chrome = <P extends {
  title: Value<string>; subtitle?: Value<string>
  canGoBack: Value<boolean>; canGoForward: Value<boolean>
  onBack: Handler<void>; onForward: Handler<void>
  query: Value<string>; hint?: Value<string>
  actions?: Value<ReadonlyArray<ToolbarAction>>
  /** 只留窗口的三个圆点，给铺满窗口的内容让位 */
  bare?: Value<boolean>
  menus?: ReadonlyArray<MenuBar>
  /** 强调色："red" 这样的系统颜色，或者 "#RRGGBB"；随时能换 */
  accent?: Value<string>
  /** 菜单栏里的命令；按 Esc 是 "escape"。"find"（去搜索框）窗口自己也会照做 */
  onSearch: Handler<string>; onCommand: Handler<string>
  /** Dock 图标的右键菜单 */
  dock?: Menu
}>({ dock, ...props }: P): Built<P> => make("chrome")({ ...props, menu: dock })

/** 可视区域。x、y 是滚到了哪里；top 是顶上被工具栏盖住的高度，停在最顶端时 y = -top */
interface Viewport { readonly x: number; readonly y: number; readonly top: number; readonly width: number; readonly height: number }
/** 按住拖动时的鼠标位置，从可视区域的上边缘算起 */
export interface Drag { readonly phase: "begin" | "move" | "end" | "cancel"; readonly y: number }
type Scrolls = <const P extends PanelProps & {
  onViewport?: Handler<Viewport>
  /** 滚到这里；smooth 是平滑地滚过去 */
  offset?: Read<{ readonly y: number; readonly smooth?: boolean } | undefined>
  /** 不要滚动条 */
  bare?: Value<boolean>
  /** 横着滚。竖着的滚动手势会让给外面 */
  sideways?: boolean
  /** 把里面这个标识的控件平滑地滚到正中间；换一个对象就再滚一次 */
  reveal?: Read<{ readonly id: string } | undefined>
  /** 用户自己动手滚了 */
  onBrowse?: Handler<void>
}, C extends ReadonlyArray<Child>>(props: P, ...children: C) => Built<P, C>
export const viewport: Scrolls = make("scroll")
const free: any = make("free")
const cell: any = make("column")

/** 一长串东西。没取到的位置是 undefined；need 告诉来源现在要看哪一段。分页列表（Paged）直接就能用。 */
export interface Rows<A> {
  readonly total: Read<number | undefined>
  readonly at: (index: number) => A | undefined
  readonly need?: (from: number, to: number) => void
  /** 说的是哪回事。换了一回事（换排序、换搜索词），就从头看起 */
  readonly topic?: string
}
/** 每一项的身份。给了它，列表变化时正在看的那一行留在原处；再给 onMove 就能拖动排序。只支持单列。 */
export interface Keyed<A> {
  readonly of: (item: A) => number
  /** 现在排第几；不在列表里就是负数 */
  readonly find: (key: number) => number
  /** 挪到 before 的前面；不给就是最后 */
  readonly onMove?: (key: number, before: number | undefined) => void
}
/** 滚到第几项：停在最上面，或者正中间。换一个对象就再滚一次 */
export interface Jump { readonly index: number; readonly at: "top" | "middle"; readonly smooth?: boolean }
export const rowsOf = <A>(items: Read<ReadonlyArray<A>>): Rows<A> => ({ total: () => items().length, at: (i) => items()[i] })

/**
 * 虚拟网格：不管数据有多少，只存在屏幕上看得见的那些格子。
 * 滚出去的格子换个下标继续用，信号只更新变了的那几个属性。
 */
export const virtual = <A, R = never, R2 = never>(
  options: Omit<GridOptions, "header" | "footer" | "right"> & {
    readonly id?: string
    readonly rows: Read<Rows<A> | undefined>
    readonly header?: { readonly height: Value<number>; readonly view: View<never, R2> }
    /** 接在最后一行后面 */
    readonly tail?: { readonly height: Read<number>; readonly view: View<never, R2> }
    /** 上面那两块左右顶到边，自己留边距 */
    readonly bleed?: boolean
    /** 底部留白，给悬浮的播放条让位 */
    readonly bottom?: Read<number>
    readonly keyed?: Keyed<A>
    readonly jump?: Read<Jump | undefined>
    /** 右边再多留这么宽，给压在上面的东西让位；bare 是不要滚动条 */
    readonly right?: Read<number>
    readonly bare?: Read<boolean>
  },
  view: (item: Read<A | undefined>, index: Read<number>) => View<never, R>,
): Effect.Effect<UINode, never, R | R2 | Mac | Host | Scope.Scope> =>
  Effect.gen(function* () {
    const { rows, header, tail, bottom = () => 0, keyed, padding = 0, bleed = false } = options
    const top = () => (typeof header?.height === "function" ? header.height() : (header?.height ?? 0))
    const port = signal<Viewport>({ x: 0, y: 0, top: 0, width: 0, height: 0 })
    const width = yield* memo(() => port().width)
    const count = yield* memo(() => rows()?.total() ?? 0)
    const layout = yield* memo(() => grid(width(), count(), { ...options, right: options.right?.(), header: top(), footer: bottom() + (tail?.height() ?? 0) }))
    const start = yield* memo(() => layout().range(port().y, port().height)[0])
    const end = yield* memo(() => layout().range(port().y, port().height)[1])
    /** 主动滚到某处。先当作已经滚到了，这样该出现的格子和滚动在同一帧到位；滚过头时平台会报来实际位置 */
    const offset = signal<{ readonly y: number; readonly smooth?: boolean } | undefined>(undefined)
    const scrollTo = (y: number) => { offset.set({ y }); port.set({ ...port(), y }) }

    // ---- 拖动排序：手里拿着哪一项、鼠标在哪；其余都是算出来的 ----
    const held = signal<{ readonly key: number; readonly item: A; readonly y: number; readonly grip: number } | undefined>(undefined)
    const from = computed(() => { const h = held(); return h ? keyed!.find(h.key) : -1 })
    /** 手里那一项的上边缘，不会拖出列表 */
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
      // 拿着的那一项从列表里没了（比如正好轮到它放），就放手
      yield* watch(() => held() !== undefined && liftedFrom() < 0 && from() < 0, (gone) => { if (gone) held.set(undefined) })
      // 停在边缘不动也要一直滚
      const pull = Effect.sync(() => { const h = held(), v = port(), by = h ? edgePull(h.y, v.top, v.height - bottom()) : 0; if (by) scrollTo(v.y + by) })
      yield* changes(() => held() !== undefined).pipe(
        Stream.switchMap((on) => (on ? Stream.fromEffect(Effect.forever(Effect.andThen(pull, Effect.sleep(16)))) : Stream.empty)), Stream.runDrain, Effect.forkScoped)
      // 列表变了：最上面看得见的那一行挪到哪，就跟到哪；它没了就回到顶上。本来就在顶上则不动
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
      const at = to.at === "top" ? y - v.top - padding : y + g.cellHeight / 2 - v.top - (v.height - v.top - bottom()) / 2
      const end = Math.max(-v.top, Math.min(at, g.contentHeight - v.height))
      if (to.smooth) offset.set({ y: end, smooth: true }); else scrollTo(end)
    })

    // 看得见的位置上现在是哪些项。手里那一项另外画，不算在内
    const indexes = yield* memo(() => Array.from({ length: Math.max(0, end() - start()) }, (_, i) => occupant(start() + i, liftedFrom(), liftedTo())).filter((i) => i !== liftedFrom()))
    // 看到哪里，或者换了一份列表，都要告诉来源
    yield* watch(() => ({ source: rows(), from: start(), to: end() }), ({ source, from, to }) => { if (to > from) source?.need?.(from, to) })
    // 同时存在的格子数；下标对它取余就是格子的身份，滚动时自然循环复用
    const pool = () => Math.max(1, end() - start())

    const place = (index: number) => layout().rect(shifted(index, liftedFrom(), liftedTo()))
    const cells = each(indexes, (i) => i % pool(), (index) =>
      cell({
        x: () => place(index()).x,
        y: () => place(index()).y,
        width: () => layout().cellWidth,
        height: () => layout().cellHeight,
        // 让位时滑过去；循环复用时跳得远，不该有动画
        glide: keyed?.onMove && (() => (liftedFrom() < 0 ? 0 : layout().step)),
        onDrag: keyed?.onMove && ((e: Drag) => drag(index(), e)),
      }, view(() => rows()?.at(index()), index)))
    const lifted = when(() => held() !== undefined, () =>
      cell({ x: padding, y: floating, width: () => layout().cellWidth, height: () => layout().cellHeight },
        glass({ radius: 8, grow: 1, align: "stretch" }, view(() => held()?.item, liftedFrom))))
    const content = { height: () => layout().contentHeight }
    const side = bleed ? 0 : padding, wide = () => Math.max(0, width() - side * 2)
    const rear = tail && cell({ x: side, y: () => layout().contentHeight - tail.height() - bottom(), width: wide, height: tail.height }, tail.view)
    return yield* viewport({ grow: 1, id: options.id, offset, ...(options.bare && { bare: options.bare }), onViewport: (v) => port.set(v) },
      free(content, ...(header ? [cell({ x: side, y: padding, width: wide, height: header.height }, header.view)] : []), cells, ...(rear ? [rear] : []), ...(keyed?.onMove ? [lifted] : [])))
  }) as any

/** 横着滚的一排。和 virtual 一样，只存在看得见的那几个。 */
export const shelf = <A, R = never>(
  options: { readonly id: string; readonly items: Read<ReadonlyArray<A>>; readonly width: number; readonly height: number; readonly gap?: number; readonly padding?: number },
  view: (item: Read<A | undefined>, index: Read<number>) => View<never, R>,
): Effect.Effect<UINode, never, R | Mac | Host | Scope.Scope> =>
  Effect.gen(function* () {
    const { id, items, width, height, gap = 0, padding = 0 } = options
    const step = width + gap
    const port = signal<Viewport>({ x: 0, y: 0, top: 0, width: 0, height: 0 })
    const room = yield* memo(() => (port().width > 0 ? Math.ceil(port().width / step) + 3 : 0)) // 左右各多备一个
    const start = yield* memo(() => Math.max(0, Math.min(items().length - room(), Math.floor((port().x - padding) / step) - 1)))
    const indexes = yield* memo(() => Array.from({ length: Math.min(room(), items().length) }, (_, i) => start() + i))
    return yield* viewport({ id, height, sideways: true, onViewport: (v) => port.set(v) },
      free({ width: () => Math.max(0, padding * 2 + items().length * step - gap), height },
        each(indexes, (i) => i % Math.max(1, room()), (index) => cell({ x: () => padding + index() * step, y: 0, width, height }, view(() => items()[index()], index)))))
  }) as any

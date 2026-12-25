// 可验证层。Driver 是「一个能操作的界面」：内存版和真 App 各实现一份，
// 所以同一个场景可以原封不动地跑在两边。

import { Effect, Exit, Layer, Scope } from "effect"
import { Mac } from "./mac"
import { Host, type HostOps, mount, type View } from "./render"

export interface Node {
  readonly type: string
  readonly id?: string
  readonly text?: string
  readonly value?: unknown
  readonly enabled?: unknown
  readonly pressable?: boolean
  readonly label?: string
  /** 变淡了的才有 */
  readonly opacity?: number
  /** 字比给它的地方高，上下被切掉了；只有真 App 才查得出来 */
  readonly cut?: boolean
  /** 窗口坐标 [x, y, 宽, 高]，只有真 App 才有 */
  readonly frame?: readonly [number, number, number, number]
  readonly children: ReadonlyArray<Node>
}
export interface Driver {
  /** 当前看得见的控件树，根节点是窗口 */
  tree(): Promise<Node>
  /** 激活它：点一下；要双击的就双击 */
  press(id: string): Promise<void>
  /** 只点一下 */
  click(id: string): Promise<void>
  hover(id: string, on: boolean): Promise<void>
  /** 右键菜单、点开的菜单，或者工具栏上的菜单；"dock" 是 Dock 图标的。子菜单写成「外层 > 里层」 */
  menu(id: string, title: string): Promise<void>
  /** 菜单里有什么：✓ 开头是打了勾，× 结尾是禁用的，- 是分隔线 */
  items(id: string): Promise<ReadonlyArray<string>>
  /** 在下拉选择里选这一项 */
  choose(id: string, title: string): Promise<void>
  slide(id: string, value: number): Promise<void>
  /** 按住滑块拖到这里，先不松手；release 才松 */
  scrub(id: string, value: number): Promise<void>
  release(): Promise<void>
  /** 在输入框里换成这段文字 */
  type(id: string, text: string): Promise<void>
  /** 用户自己滚到这里；横着滚的就是 x */
  scroll(id: string, y: number): Promise<void>
  /** 按住拿起来，拖到某个控件的中间（或某个滚动区的上下边缘），松手；escape 是反悔 */
  grab(id: string): Promise<void>
  pull(to: string, within?: string): Promise<void>
  drop(): Promise<void>
  /** 按 Esc：放下手里的、关掉弹窗，或者交给界面 */
  escape(): Promise<void>
  /** 点最前面那个小窗口的关闭按钮 */
  dismiss(): Promise<void>
  search(text: string): Promise<void>
  back(): Promise<void>
  forward(): Promise<void>
  /** 触发菜单栏里的命令 */
  command(name: string): Promise<void>
  resize(width: number, height: number): Promise<void>
  close(): Promise<void>
}

// ---- 查询 ----

export const flatten = (node: Node): Node[] => [node, ...node.children.flatMap(flatten)]
export const findNode = (node: Node, id: string) => flatten(node).find((n) => n.id === id)
export const textOf = (node: Node): string => [node.text ?? "", ...node.children.map(textOf)].filter(Boolean).join(" ")
/** 以某个前缀开头的标识，按界面顺序（从上到下、从左到右）。 */
export const idsWith = (node: Node, prefix: string) => flatten(node).flatMap((n) => (n.id?.startsWith(prefix) ? [n.id] : []))

/** 反复看界面直到条件成立；超时就把最后看到的内容写进错误里。 */
export const until = async (driver: Driver, what: string, ok: (tree: Node) => boolean, timeout = 8000): Promise<Node> => {
  const deadline = Date.now() + timeout
  for (;;) {
    const tree = await driver.tree()
    if (ok(tree)) return tree
    if (Date.now() > deadline) throw new Error(`等不到「${what}」。界面上是：${textOf(tree).slice(0, 600)}`)
    await new Promise((r) => setTimeout(r, 15))
  }
}

/** 把一行拖到另一行的位置上。 */
export const dragOnto = async (ui: Driver, id: string, onto: string) => { await ui.grab(id); await ui.pull(onto); await ui.drop() }

/** 可重放的随机数（mulberry32）。同一个种子永远走同一条路，失败了能原样复现。 */
export const random = (seed: number) => (n: number): number => {
  seed = (seed + 0x6d2b79f5) | 0
  let t = Math.imul(seed ^ (seed >>> 15), 1 | seed)
  t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t
  return ((t ^ (t >>> 14)) >>> 0) % n
}

// ---- 通用检查：任何界面在任何时刻都该成立 ----

export const lint = (tree: Node): string[] => {
  const problems: string[] = []
  const seen = new Set<string>()
  const name = (n: Node) => n.id ?? `${n.type}「${textOf(n).slice(0, 20)}」`
  const walk = (node: Node) => {
    if (node.id) {
      if (seen.has(node.id)) problems.push(`标识重复：${node.id}`)
      seen.add(node.id)
    }
    if ((node.pressable || node.type.endsWith("button") || ["slider", "toggle", "select"].includes(node.type)) && !node.label && !textOf(node)) {
      problems.push(`能操作但读屏软件念不出名字：${name(node)}`)
    }
    if (node.cut) problems.push(`字被切掉了：${name(node)}`)
    const { frame } = node
    if (frame && node.type !== "window") {
      const [x, y, w, h] = frame
      for (const child of node.children) {
        const [cx, cy, cw, ch] = child.frame!
        if (node.type !== "scroll" && (cx < x - 1 || cy < y - 1 || cx + cw > x + w + 1 || cy + ch > y + h + 1)) {
          problems.push(`${name(child)} 超出了 ${name(node)}`)
        }
      }
      if (["row", "column", "free", "glass"].includes(node.type)) {
        node.children.forEach((a, i) => node.children.slice(i + 1).forEach((b) => {
          const [ax, ay, aw, ah] = a.frame!, [bx, by, bw, bh] = b.frame!
          if (Math.min(ax + aw, bx + bw) - Math.max(ax, bx) > 1 && Math.min(ay + ah, by + bh) - Math.max(ay, by) > 1) {
            problems.push(`${name(a)} 和 ${name(b)} 重叠`)
          }
        }))
      }
    }
    node.children.forEach(walk)
  }
  walk(tree)
  return problems
}

// ---- 内存版：没有窗口，毫秒级跑完，并检查框架有没有违反 Host 的约定 ----

export class Mem {
  props: Record<string, any> = {}
  children: Mem[] = []
  parent?: Mem
  dead = false
  constructor(readonly type: string) {}
  get text(): string { return this.props.text ?? this.children.map((c) => c.text).join("") }
}
const detach = (n: Mem) => { if (n.parent) n.parent.children.splice(n.parent.children.indexOf(n), 1); n.parent = undefined }

/** 界面收到的每一段字都先过一遍它：key 是哪个属性，返回真正要用的字 */
export type Reader = (key: string, text: string) => string
const readAll = (read: Reader) => {
  const clean = (key: string, v: any): any =>
    typeof v === "string" ? read(key, v)
    : Array.isArray(v) ? v.map((one) => clean(key, one))
    // 菜单点开时才算出来
    : typeof v === "function" ? (key === "menu" || key === "open" ? (...a: any[]) => clean(key, v(...a)) : v)
    : v && Object.getPrototypeOf(v) === Object.prototype ? Object.fromEntries(Object.entries(v).map(([k, one]) => [k, clean(k, one)]))
    : v
  return clean
}

export const memory = (read?: Reader) => {
  const stats = { created: 0, sets: 0, live: 0 }, clean = read ? readAll(read) : (_: string, v: any) => v
  const kill = (n: Mem) => { n.dead = true; stats.live--; n.children.forEach(kill) }
  const ops: HostOps = {
    create: (type) => { stats.created++; stats.live++; return new Mem(type) },
    set: (n: Mem, k, v) => {
      if (n.dead) throw new Error(`改了已移除的节点：${n.type}.${k}`)
      stats.sets++
      n.props[k] = clean(k, v)
    },
    insert: (p: Mem, c: Mem, before?: Mem) => {
      if (c.dead) throw new Error("插入了已移除的节点")
      detach(c)
      const i = before ? p.children.indexOf(before) : p.children.length
      if (i < 0) throw new Error("before 不在 parent 里")
      p.children.splice(i, 0, c)
      c.parent = p
    },
    remove: (n: Mem) => { detach(n); kill(n) },
  }
  return { ops, stats, layer: Layer.mergeAll(Layer.succeed(Host, ops), Layer.succeed(Mac, ops)) }
}

const tick = () => new Promise<void>((r) => setTimeout(r, 0))

/** 把一个或几个界面挂到内存里，返回可以操作它的 Driver。 */
export const memoryDriver = async <R>(
  views: ReadonlyArray<View<never, R>>,
  services: Layer.Layer<Exclude<R, Host | Mac>>,
  size = { width: 880, height: 700 },
  read?: Reader,
): Promise<Driver & { readonly stats: { created: number; sets: number; live: number } }> => {
  const { layer, stats } = memory(read)
  const scope = Effect.runSync(Scope.make())
  const roots = views.map(() => new Mem("root"))
  const offsets = new Map<Mem, number>(), moved = new Map<Mem, unknown>()
  /** 可视区域有多大。自己写明了高度的（比如横着滚的一排）就是那么高 */
  const room = (n: Mem) => ({ width: size.width, height: typeof n.props.height === "number" ? n.props.height : size.height })
  const limit = (n: Mem, at: number) => Math.max(0, Math.min(at, n.props.sideways ? (n.children[0]?.props.width ?? 0) - size.width : (n.children[0]?.props.height ?? 0) - room(n).height))

  await Effect.runPromise(
    Effect.gen(function* () {
      const context = yield* Layer.build(services)
      for (const [i, view] of views.entries()) yield* mount(view as View, roots[i]).pipe(Effect.provideContext(context as any))
    }).pipe(Effect.provide(layer), Scope.provide(scope)) as Effect.Effect<void>,
  )

  const shown = (n: Mem) => n.props.visible !== false
  const all = (n: Mem): Mem[] => (shown(n) ? [n, ...n.children.flatMap(all)] : [])
  const every = () => roots.flatMap(all)
  const settle = async () => {
    await tick()
    for (const n of every()) {
      if (n.props.onResize && n.props.told !== size) { n.props.told = size; n.props.onResize(size) }
      if (!n.props.onViewport) continue
      // 界面要求滚到某处：和真的滚动区一样，两头会被挡住，而且一定回报实际位置
      const { offset } = n.props
      if (offset && moved.get(n) !== offset) {
        moved.set(n, offset)
        offsets.set(n, limit(n, offset.y))
        n.props.reported = undefined
      }
      const at = offsets.get(n) ?? 0
      const next = { x: n.props.sideways ? at : 0, y: n.props.sideways ? 0 : at, top: 0, ...room(n) }
      if (JSON.stringify(n.props.reported) !== JSON.stringify(next)) { n.props.reported = next; n.props.onViewport(next) }
    }
    await tick()
  }
  await settle()

  const panes = () => every().filter((n) => n.type === "pane")
  const sheet = () => panes().findLast((n) => n.props.kind === "sheet")
  const find = (id: string) => {
    const node = every().find((n) => n.props.id === id)
    if (!node) throw new Error(`界面上没有 ${id}`)
    return node
  }
  /** 用户真的够得着：弹窗开着时，后面的都不行 */
  const reach = (id: string) => {
    const node = find(id), top = sheet()
    if (top && !all(top).includes(node)) throw new Error(`${id} 被弹窗挡住了`)
    // 前面的界面要是整块盖住了，后面的也够不着；画在别的窗口里的不受影响
    const layer = roots.findIndex((r) => all(r).includes(node)), floats = (n: Mem | undefined): boolean => !!n && (n.type === "pane" || floats(n.parent))
    if (!floats(node) && roots.slice(layer + 1).some((r) => r.children.some((c) => shown(c) && c.props.solid))) throw new Error(`${id} 被盖住了`)
    return node
  }
  const above = (n: Mem | undefined, key: string): Mem | undefined => { while (n && !n.props[key]) n = n.parent; return n }
  /** 控件中间那一点离滚动区上边缘多远 */
  const middle = (node: Mem, scroll: Mem) => {
    let cell: Mem | undefined = node
    while (cell && cell.props.y === undefined) cell = cell.parent
    if (!cell) throw new Error("不知道它的位置")
    return cell.props.y + cell.props.height / 2 - (offsets.get(scroll) ?? 0)
  }
  let held: { readonly slider: Mem; readonly value: number } | undefined
  let hand: { readonly drag: (e: unknown) => void; readonly scroll: Mem; y: number } | undefined
  const tell = async (phase: string) => {
    if (!hand) throw new Error("手里没有东西")
    hand.drag({ phase, y: hand.y })
    await settle()
  }
  const chrome = () => every().find((n) => n.type === "chrome")?.props ?? {}
  const fire = (f: ((x?: any) => void) | undefined, why: string) => async (x?: unknown) => {
    if (!f) throw new Error(why)
    f(x)
    await settle()
  }
  const describe = (n: Mem): Node => ({
    type: n.type, id: n.props.id || undefined, label: n.props.label,
    // 密码框的内容不进控件树
    text: n.props.text ?? (n.type === "select" ? n.props.options.find((o: any) => o.value === n.props.value)?.title : undefined) ?? (n.type === "toggle" ? n.props.label : undefined) ?? (n.type === "input" ? n.props.value : undefined) ?? (n.type === "icon-button" || n.type === "slider" ? n.props.label : undefined),
    value: n.type === "image" ? n.props.source : n.type === "scroll" ? n.props.reveal?.id : n.type === "select" ? undefined : n.type === "password" ? undefined : n.props.selected ?? n.props.lit ?? n.props.value,
    enabled: n.type.endsWith("button") || n.type === "select" ? n.props.enabled !== false : n.props.enabled === undefined ? undefined : n.props.enabled !== false,
    pressable: n.props.onPress || n.props.onDoublePress ? true : undefined,
    opacity: typeof n.props.opacity === "number" && n.props.opacity < 1 ? n.props.opacity : undefined,
    children: n.children.filter((c) => shown(c) && c.type !== "pane").map(describe),
  })
  const menuOf = (id: string): any[] => {
    const action = chrome().bare ? undefined : (chrome().actions ?? []).find((a: any) => a.id === id)
    const items = action ? action.menu?.() : (id === "dock" ? chrome() : reach(id).props).menu?.open()
    if (!items?.length) throw new Error(`${id} 没有菜单`)
    return items
  }
  const titles = (items: any[], prefix = ""): string[] => items.flatMap((i) =>
    i.title === "-" ? ["-"] : i.items ? titles(i.items, `${prefix}${i.title} > `) : [`${i.checked ? "✓ " : ""}${prefix}${i.title}${i.enabled === false ? " ×" : ""}`])
  return {
    stats,
    tree: async () => {
      await settle()
      const { title = "", subtitle = "", canGoBack = false, canGoForward = false } = chrome()
      return { type: "window", text: title, value: subtitle, enabled: [canGoBack, canGoForward], children: [
        ...roots.flatMap((r) => r.children.filter(shown).map(describe)),
        ...(chrome().bare || !chrome().onSearch ? [] : [{ type: "search-field", id: "search-text", text: chrome().query ?? "", children: [] }]),
        ...(chrome().bare ? [] : chrome().actions ?? []).map((a: any): Node => ({ type: "toolbar-button", id: a.id, text: a.label, children: [] })),
        ...panes().map((n): Node => {
          return { ...describe(n), type: n.props.kind, text: n.props.title }
        }),
      ] }
    },
    press: async (id) => {
      const action = chrome().bare ? undefined : (chrome().actions ?? []).find((a: any) => a.id === id)
      if (action) return fire(action.onPress, `${id} 要用 menu 打开`)()
      const { type, props } = reach(id)
      if (props.enabled === false) throw new Error(`${id} 是禁用的`)
      if (type === "toggle") return fire(props.onChange, "不是开关")(!props.value)
      await fire(props.onPress ?? props.onDoublePress, `${id} 不能点`)()
    },
    click: async (id) => {
      const { props } = reach(id)
      await fire(props.onPress ?? (props.onDoublePress && (() => {})), `${id} 不能点`)()
    },
    hover: (id, on) => fire(find(id).props.onHover, "不支持悬停")(on),
    menu: async (id, title) => {
      let items = menuOf(id), item: any
      for (const step of title.split(" > ")) {
        item = items.find((i) => i.title === step)
        if (!item) throw new Error(`菜单里没有 ${step}，只有 ${titles(items)}`)
        if (item.enabled === false) throw new Error(`菜单里的 ${step} 是禁用的`)
        items = item.items ?? []
      }
      await fire(item.onSelect, `${title} 点了没有用`)()
    },
    items: async (id) => titles(menuOf(id)),
    choose: async (id, title) => {
      const { props } = reach(id), option = props.options?.find((o: any) => o.title === title)
      if (props.enabled === false) throw new Error(`${id} 是禁用的`)
      await fire(option && props.onChange, `没有 ${title}`)(option?.value)
    },
    slide: async (id, value) => fire(reach(id).props.onChange, "不是滑块")(value),
    scrub: async (id, value) => {
      const slider = held?.slider ?? reach(id)
      if (slider.type !== "slider") throw new Error("不是滑块")
      held = { slider, value }
      await fire(slider.props.onSlide ?? (() => {}), "")(value)
    },
    release: async () => {
      if (!held) throw new Error("没有按住滑块")
      const { slider, value } = held
      held = undefined
      if (slider.dead) return
      slider.props.onChange(value)
      await fire(slider.props.onSlide ?? (() => {}), "")(null)
    },
    type: async (id, text) => fire(reach(id).props.onInput, "不是输入框")(text),
    scroll: async (id, y) => {
      const node = find(id)
      node.props.onBrowse?.()
      offsets.set(node, limit(node, y))
      await settle()
    },
    grab: async (id) => {
      const node = find(id), cell = above(node, "onDrag"), scroll = above(node, "onViewport")
      if (!cell || !scroll) throw new Error(`${id} 不能拖`)
      hand = { drag: cell.props.onDrag, scroll, y: middle(node, scroll) }
      await tell("begin")
      await tell("move")
    },
    pull: async (to, within) => {
      if (!hand) throw new Error("手里没有东西")
      hand.y = to === "top" ? 0 : to === "bottom" ? size.height : middle(find(to), hand.scroll)
      if ((to === "top" || to === "bottom") && find(within!) !== hand.scroll) throw new Error(`不在 ${within} 里`)
      await tell("move")
    },
    drop: async () => { await tell("end"); hand = undefined },
    escape: async () => {
      if (hand) { await tell("cancel"); hand = undefined; return }
      const top = sheet()
      await (top ? fire(top.props.onClose, "关不掉")() : fire(chrome().onCommand, "没有菜单")("escape"))
    },
    dismiss: () => fire(panes().at(-1)?.props.onClose, "没有能关的窗口")(),
    search: (text) => fire(chrome().onSearch, "没有搜索框")(text),
    back: () => fire(chrome().canGoBack ? chrome().onBack : undefined, "back 是禁用的")(),
    forward: () => fire(chrome().canGoForward ? chrome().onForward : undefined, "forward 是禁用的")(),
    command: async (name) => {
      const { menus, onCommand } = chrome()
      const item = menus?.flatMap((m: any) => m.items).find((i: any) => i.command === name)
      if (menus && !item) throw new Error(`菜单里没有命令 ${name}`)
      if (sheet() && !item?.through) throw new Error(`${name} 是灰的`)
      await fire(onCommand, "没有菜单")(name)
    },
    resize: async (width, height) => { size = { width, height }; await settle() },
    close: async () => { await Effect.runPromise(Scope.close(scope, Exit.void)); await tick() },
  }
}

/** 把一串会出错的步骤删到不能再删，剩下的就是最短的重现方法。 */
export const shrink = <A>(steps: ReadonlyArray<A>, fails: (some: ReadonlyArray<A>) => boolean): ReadonlyArray<A> => {
  let least = steps
  for (let size = Math.ceil(steps.length / 2); size >= 1;) {
    let cut = false
    for (let i = 0; i < least.length;) {
      const some = least.toSpliced(i, size)
      if (fails(some)) { least = some; cut = true } else i += size
    }
    if (size === 1 && !cut) break
    size = size === 1 ? 1 : Math.floor(size / 2)
  }
  return least
}

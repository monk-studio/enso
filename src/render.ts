// 渲染层：组件是只执行一次的 Effect，产出一个节点。这里不知道平台是什么，
// 只通过 Host 的几个操作干活。DOM、AppKit、UIKit 各实现一份 Host。

import { Context, Effect, Exit, Scope } from "effect"
import { forker, forkWith, watch } from "./core"
import { type Read, type Signal, signal, watch as unsafeWatch } from "./signal"

// ---- 宿主接口：接一个新平台，只需要实现这些 ----

export interface HostOps {
  /** 创建平台控件，比如 "column"、"button"。 */
  create(type: string): unknown
  /** 设置属性；on 开头的是事件，值是回调函数。 */
  set(node: any, key: string, value: unknown): void
  /** 插到 before 之前，省略则放到末尾。节点已经在树里时就是移动。 */
  insert(parent: any, child: any, before?: any): void
  /** 永久移除（移动不会走到这里）。 */
  remove(node: any): void
}
/** 组件依赖它才能渲染；由各平台提供。 */
export class Host extends Context.Service<Host, HostOps>()("enso/Host") {}

// ---- 逻辑树：没有 host 的节点是片段，平台看不见它 ----

export class UINode<N = unknown> {
  parent?: UINode
  first?: UINode
  last?: UINode
  prev?: UINode
  next?: UINode
  constructor(readonly host?: N) {}
}

const unlink = (node: UINode) => {
  const { parent, prev, next } = node
  if (!parent) return
  if (prev) prev.next = next
  else parent.first = next
  if (next) next.prev = prev
  else parent.last = prev
  node.parent = node.prev = node.next = undefined
}

/** 这棵子树最外层的平台节点。 */
const eachHost = (node: UINode, f: (host: unknown) => void): void => {
  if (node.host !== undefined) return f(node.host)
  for (let c = node.first; c; c = c.next) eachHost(c, f)
}
const firstHost = (node: UINode): unknown => {
  if (node.host !== undefined) return node.host
  for (let c = node.first; c; c = c.next) {
    const found = firstHost(c)
    if (found !== undefined) return found
  }
}
const hostAfter = (node: UINode): unknown => {
  for (let n: UINode | undefined = node; n; n = n.parent) {
    for (let s = n.next; s; s = s.next) {
      const found = firstHost(s)
      if (found !== undefined) return found
    }
    if (!n.parent || n.parent.host !== undefined) return
  }
}

const insert = (ops: HostOps, parent: UINode, child: UINode, before?: UINode) => {
  unlink(child)
  child.parent = parent
  child.next = before
  child.prev = before ? before.prev : parent.last
  if (child.prev) child.prev.next = child
  else parent.first = child
  if (before) before.prev = child
  else parent.last = child

  let owner: UINode | undefined = parent
  while (owner && owner.host === undefined) owner = owner.parent
  if (!owner) return // 还没接到树上，等祖先插入时一起放进去
  const target = owner.host
  const anchor = hostAfter(child)
  eachHost(child, (host) => ops.insert(target, host, anchor))
}

const remove = (ops: HostOps, node: UINode) => {
  eachHost(node, (host) => ops.remove(host))
  unlink(node)
}

// ---- 元素 ----

export type View<E = never, R = never> = Effect.Effect<UINode, E, R | Host | Scope.Scope>
export type Child = UINode | Effect.Effect<UINode<any>, any, any>

export type ErrorOf<T> = T extends Effect.Effect<any, infer E, any> ? E : never
export type NeedsOf<T> = T extends Effect.Effect<any, any, infer R> ? R : never
export type HandlerNeeds<P> = {
  [K in keyof P]-?: NonNullable<P[K]> extends (...args: any) => infer X ? NeedsOf<X> : never
}[keyof P]

const isEvent = (key: string) => key.startsWith("on") && key.length > 2

/** 所有元素的共同实现。属性写成函数就是响应式的，变化时只更新那一个属性。 */
export const element = (
  ops: HostOps,
  context: Context.Context<any>,
  type: string,
  props: Readonly<Record<string, unknown>>,
  children: ReadonlyArray<Child>,
): Effect.Effect<UINode<any>, any> => {
  const scope = Context.get(context, Scope.Scope) as Scope.Scope
  const node = new UINode<any>(ops.create(type))
  const stops: Array<() => void> = []

  const build = () => {
    for (const key in props) {
      const value = props[key]
      if (value === undefined) continue
      if (typeof value !== "function") {
        ops.set(node.host, key, value)
      } else if (isEvent(key)) {
        ops.set(node.host, key, (payload: unknown) => {
          const result = value(payload)
          if (Effect.isEffect(result)) forkWith<any>(context, scope)(result as Effect.Effect<unknown>)
        })
      } else {
        stops.push(unsafeWatch(value as Read<unknown>, (v) => ops.set(node.host, key, v)))
      }
    }
    if (children.some(Effect.isEffect)) {
      return Effect.gen(function* () {
        for (const child of children) {
          insert(ops, node, Effect.isEffect(child) ? yield* child as Effect.Effect<UINode> : child)
        }
        return node
      }).pipe(Effect.provideContext(context))
    }
    for (const child of children) insert(ops, node, child as UINode)
    return Effect.succeed(node)
  }

  // 一个元素的所有绑定共用一个清理函数，而且先注册再绑定，中途出错也不会泄漏
  const dynamic = Object.entries(props).some(([k, v]) => typeof v === "function" && !isEvent(k))
  if (!dynamic) return build()
  const stopAll = Effect.sync(() => { for (const stop of stops) stop() })
  return Effect.flatMap(Scope.addFinalizer(scope, stopAll), build)
}

// ---- 动态结构 ----

/** 最长递增子序列，返回其中元素的下标。 */
const increasing = (xs: ReadonlyArray<number>): Set<number> => {
  const tails: number[] = []
  const previous: number[] = []
  xs.forEach((x, i) => {
    let lo = 0
    let hi = tails.length
    while (lo < hi) {
      const mid = (lo + hi) >> 1
      if (xs[tails[mid]] < x) lo = mid + 1
      else hi = mid
    }
    previous[i] = lo > 0 ? tails[lo - 1] : -1
    tails[lo] = i
  })
  const out = new Set<number>()
  for (let i = tails.at(-1) ?? -1; i >= 0; i = previous[i]) out.add(i)
  return out
}

/** 列表：每一行有自己的 Scope，按 key 复用；行被移除，它的 Scope 就关闭。 */
export const each = <A, R = never>(
  list: Read<ReadonlyArray<A>>,
  key: (item: A) => unknown,
  view: (item: Read<A>) => View<never, R>,
): View<never, R> =>
  Effect.gen(function* () {
    const ops = yield* Host
    const fork = yield* forker<R | Host>()
    const parent = yield* Effect.scope
    const rows = new Map<unknown, { item: Signal<A>; scope: Scope.Closeable; node: UINode }>()
    const fragment = new UINode()

    yield* watch(list, (items) => {
      const next = new Map(items.map((item) => [key(item), item]))
      const before = new Map<unknown, number>()
      for (const [k, row] of rows) {
        if (next.has(k)) {
          before.set(k, before.size)
          continue
        }
        rows.delete(k)
        remove(ops, row.node)
        fork(Scope.close(row.scope, Exit.void))
      }

      // 相对顺序没变的行原地不动，只搬其余的
      const kept = [...next.keys()].filter((k) => before.has(k))
      const still = increasing(kept.map((k) => before.get(k)!))
      const moved = new Set(kept.filter((_, i) => !still.has(i)))

      let cursor: UINode | undefined
      for (const [k, value] of next) {
        let row = rows.get(k)
        const after = cursor ? cursor.next : fragment.first
        if (row) {
          row.item.set(value)
          if (moved.has(k)) insert(ops, fragment, row.node, after)
          rows.delete(k) // 重新插入，让 Map 的顺序和界面一致
        } else {
          const { item, node, scope } = (row = {
            item: signal(value),
            // 一起收尾，谁也不等谁：有一个还没停下，别的也不会接着改已经拿走的界面
            scope: Scope.forkUnsafe(parent, "parallel"),
            node: new UINode(),
          })
          insert(ops, fragment, node, after)
          // 异步的行先占位，准备好了再填进去
          fork(Effect.map(view(item), (content) => insert(ops, node, content)), scope)
        }
        rows.set(k, row)
        cursor = row.node
      }
    })
    return fragment
  })

/** 条件渲染：就是一个只有一行、以条件为 key 的列表。 */
export const when = <R = never, R2 = never>(
  condition: Read<unknown>,
  yes: () => View<never, R>,
  no: () => View<never, R2> = () => Effect.sync(() => new UINode()),
): View<never, R | R2> =>
  each<boolean, R | R2>(() => [Boolean(condition())], (on) => on, (on) => (on() ? yes() : no()))

/**
 * 用一套服务渲染界面。服务换了（比如换了账号）就整个重来；没有服务时显示 otherwise。
 * 服务里要是夹带着别处的 Scope，不用它：界面里的东西得跟着自己的组件走。
 */
export const within = <S, R = never, R2 = never>(
  services: Read<Context.Context<S> | undefined>,
  view: View<never, R>,
  otherwise: () => View<never, R2> = () => Effect.sync(() => new UINode()),
): View<never, Exclude<R, S> | R2> =>
  each<Context.Context<S> | undefined, any>(() => [services()], (s) => s, (s) => { const given = s(); return given ? Effect.provideContext(view, Context.omit(Scope.Scope)(given as Context.Context<S | Scope.Scope>)) : otherwise() })

/** 挂到平台的容器上；外层 Scope 关闭时移除。 */
export const mount = <E, R>(view: View<E, R>, root: unknown): Effect.Effect<void, E, R | Host | Scope.Scope> =>
  Effect.gen(function* () {
    const ops = yield* Host
    const container = new UINode(root)
    const node = yield* view
    yield* Effect.acquireRelease(
      Effect.sync(() => insert(ops, container, node)),
      () => Effect.sync(() => remove(ops, node)),
    )
  })

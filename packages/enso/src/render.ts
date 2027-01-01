// Rendering layer: a component is an Effect that runs once and produces a node. Nothing here knows the platform;
// it works only through the few operations of Host. DOM, AppKit and UIKit each implement one.

import { Context, Effect, Exit, Scope } from "effect"
import { forker, forkWith, watch } from "./core.js"
import { fault, locate, type Where } from "./faults.js"
import { type Read, type Signal, signal, watch as unsafeWatch } from "./signal.js"

// ---- Host interface: this is all a new platform has to implement ----

export interface HostOps {
  /** Creates a platform control, such as "column" or "button". */
  create(type: string): unknown
  /** Sets a property; names starting with "on" are events, and their value is a callback. */
  set(node: any, key: string, value: unknown): void
  /** Inserts ahead of before, or at the end if it is left out. A node already in the tree is moved. */
  insert(parent: any, child: any, before?: any): void
  /** Removes for good (a move never gets here). */
  remove(node: any): void
}
/** A component needs it to render; each platform provides one. */
export class Host extends Context.Service<Host, HostOps>()("enso/Host") {}

// ---- Logical tree: a node without a host is a fragment, invisible to the platform ----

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

/** The outermost platform nodes of this subtree. */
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
  if (!owner) return // Not attached yet; goes in together with its ancestor
  const target = owner.host
  const anchor = hostAfter(child)
  eachHost(child, (host) => ops.insert(target, host, anchor))
}

const remove = (ops: HostOps, node: UINode) => {
  eachHost(node, (host) => ops.remove(host))
  unlink(node)
}

// ---- Elements ----

export type View<E = never, R = never> = Effect.Effect<UINode, E, R | Host | Scope.Scope>
export type Child = UINode | Effect.Effect<UINode<any>, any, any>

export type ErrorOf<T> = T extends Effect.Effect<any, infer E, any> ? E : never
export type NeedsOf<T> = T extends Effect.Effect<any, any, infer R> ? R : never
export type HandlerNeeds<P> = {
  [K in keyof P]-?: NonNullable<P[K]> extends (...args: any) => infer X ? NeedsOf<X> : never
}[keyof P]

const isEvent = (key: string) => key.startsWith("on") && key.length > 2

/** What all elements share. A property written as a function is reactive: a change updates that one property only. */
export const element = (
  ops: HostOps,
  context: Context.Context<any>,
  type: string,
  props: Readonly<Record<string, unknown>>,
  children: ReadonlyArray<Child>,
): Effect.Effect<UINode<any>, any> => {
  const scope = Context.get(context, Scope.Scope)
  const node = new UINode<any>(ops.create(type))
  const stops: Array<() => void> = []
  /** Only worked out once something went wrong */
  const where = (property: string): Where => {
    let id = props.id
    try { if (typeof id === "function") id = id() } catch { id = undefined }
    return { control: type, property, ...(typeof id === "string" && { id }) }
  }

  const build = () => {
    for (const key in props) {
      const value = props[key]
      if (value === undefined) continue
      if (typeof value !== "function") {
        ops.set(node.host, key, value)
      } else if (isEvent(key)) {
        ops.set(node.host, key, (payload: unknown) => {
          try {
            const result = value(payload)
            if (Effect.isEffect(result)) forkWith<any>(context, scope)(result as Effect.Effect<unknown>)
          } catch (error) { fault("event", error, where(key)) }
        })
      } else {
        try {
          stops.push(unsafeWatch(value as Read<unknown>, (v) => ops.set(node.host, key, v), () => where(key)))
        } catch (error) {
          locate(error, where(key))
          throw error
        }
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

  // All bindings of an element share one cleanup, registered before binding, so a failure halfway leaks nothing
  const dynamic = Object.entries(props).some(([k, v]) => typeof v === "function" && !isEvent(k))
  if (!dynamic) return build()
  const stopAll = Effect.sync(() => { for (const stop of stops) stop() })
  return Effect.flatMap(Scope.addFinalizer(scope, stopAll), build)
}

// ---- Dynamic structure ----

/** Longest increasing subsequence; returns the indices of its elements. */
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

/**
 * List: every row has its own Scope and is reused by key; when a row is removed, its Scope closes.
 * A row that cannot be built is reported and stays empty; the others are not affected.
 */
export const each = <A, R = never>(
  list: Read<ReadonlyArray<A>>,
  key: (item: A) => unknown,
  view: (item: Read<A>) => View<never, R>,
): View<never, R> =>
  Effect.gen(function* () {
    const ops = yield* Host
    const fork = yield* forker<R | Host>("build")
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

      // Rows whose relative order did not change stay put; only the rest move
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
          rows.delete(k) // Reinsert, so the Map's order matches the screen
        } else {
          const { item, node, scope } = (row = {
            item: signal(value),
            // Finish them together, none waiting for another: while one is still stopping, the others must not go on changing UI that is already gone
            scope: Scope.forkUnsafe(parent, "parallel"),
            node: new UINode(),
          })
          insert(ops, fragment, node, after)
          // An async row takes its place first and is filled in when ready. Suspended, because view itself may throw, and then the rows after this one must still get their turn
          fork(Effect.map(Effect.suspend(() => view(item)), (content) => insert(ops, node, content)), scope)
        }
        rows.set(k, row)
        cursor = row.node
      }
    })
    return fragment
  })

/** Conditional rendering: a list of a single row, keyed by the condition. */
export const when = <R = never, R2 = never>(
  condition: Read<unknown>,
  yes: () => View<never, R>,
  no: () => View<never, R2> = () => Effect.sync(() => new UINode()),
): View<never, R | R2> =>
  each<boolean, R | R2>(() => [Boolean(condition())], (on) => on, (on) => (on() ? yes() : no()))

/** UI for a value, once there is one. For another value it starts over */
export const given = <A, R = never>(value: Read<A | undefined>, view: (value: A) => View<never, R>): View<never, R> =>
  each<A, R>(() => { const now = value(); return now === undefined ? [] : [now] }, (now) => now, (now) => view(now()))

/**
 * Renders UI with a set of services. When they change (say, another account), it starts over; without services it shows otherwise.
 * A Scope that came along inside the services is not used: things on screen must live and die with their own component.
 */
export const within = <S, R = never, R2 = never>(
  services: Read<Context.Context<S> | undefined>,
  view: View<never, R>,
  otherwise: () => View<never, R2> = () => Effect.sync(() => new UINode()),
): View<never, Exclude<R, S> | R2> =>
  each<Context.Context<S> | undefined, any>(() => [services()], (s) => s, (s) => { const given = s(); return given ? Effect.provideContext(view, Context.omit(Scope.Scope)(given as Context.Context<S | Scope.Scope>)) : otherwise() })

/** Mounts into a platform container; removed when the outer Scope closes. */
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

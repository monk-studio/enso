// 内核：信号 + Effect 的 Scope。不碰 DOM，换个渲染层就能驱动 canvas 或游戏场景。

import { Cause, type Context, Effect, Fiber, Queue, Scope, Stream } from "effect"
import { type Read, type Signal, signal, watch as unsafeWatch } from "./signal"

// ---- 信号 ⇄ Stream：与外部世界同步的唯一出口 ----

/** 信号 → Stream。防抖、取消、重试都用 Stream 自带的操作符。 */
export const changes = <A>(read: Read<A>): Stream.Stream<A> =>
  Stream.callback<A>((queue) => watch(read, (value) => { Queue.offerUnsafe(queue, value) }), {
    bufferSize: 1,
    strategy: "sliding",
  })

/** Stream → 信号。组件卸载时自动退订。 */
export const state = <A, R>(stream: Stream.Stream<A, never, R>, initial: A): Effect.Effect<Read<A>, never, R | Scope.Scope> =>
  Effect.gen(function* () {
    const out = signal(initial)
    const fork = yield* forker<R>()
    fork(Stream.runForEach(stream, (value) => Effect.sync(() => out.set(value))))
    return out
  })

/** 等到条件成立。 */
export const settled = (ready: Read<boolean>): Effect.Effect<void> =>
  changes(ready).pipe(Stream.filter((ok) => ok), Stream.take(1), Stream.runDrain)

/** 一次加载的三种样子，附带重试。组件卸载时，没跑完的自动取消。 */
export type Loaded<A, E> = { readonly tag: "loading" } | { readonly tag: "failed"; readonly error: E } | { readonly tag: "ready"; readonly value: A }
export const load = <A, E, R>(effect: Effect.Effect<A, E, R>): Effect.Effect<{
  readonly state: Read<Loaded<A, E>>
  readonly retry: () => void
  /** 悄悄再取一次：取到之前留着旧的，没取到就算了 */
  readonly refresh: () => void
}, never, R | Scope.Scope> =>
  Effect.gen(function* () {
    const fork = yield* forker<R>()
    const state = signal<Loaded<A, E>>({ tag: "loading" })
    let turn = 0 // 只认最后一次问的
    const ask = (quiet: boolean) => {
      const mine = ++turn
      if (!quiet) state.set({ tag: "loading" })
      fork(Effect.match(effect, {
        onSuccess: (value) => { if (mine === turn) state.set({ tag: "ready", value }) },
        onFailure: (error) => { if (mine === turn && !quiet) state.set({ tag: "failed", error }) },
      }))
    }
    ask(false)
    return { state, retry: () => ask(false), refresh: () => ask(state().tag === "ready") }
  })

// ---- 以下给渲染层用 ----

export const watch = <A>(read: Read<A>, react: (value: A) => void) =>
  Effect.acquireRelease(
    Effect.sync(() => unsafeWatch(read, react)),
    (stop) => Effect.sync(stop),
  )

export type Fork<R> = (effect: Effect.Effect<unknown, never, R | Scope.Scope>, scope?: Scope.Scope) => void

/** 在给定的 Scope 里跑 Effect；Scope 关闭时自动中断。 */
export const forkWith =
  <R>(context: Context.Context<R | Scope.Scope>, parent: Scope.Scope): Fork<R> =>
  (effect, scope = parent) => {
    const logged = Effect.tapCause(effect, (cause) =>
      Cause.hasInterruptsOnly(cause) ? Effect.void : Effect.logError(cause),
    )
    Fiber.runIn(Effect.runForkWith(context)(Scope.provide(logged, scope)), scope)
  }

/** 拿到当前组件的 fork 函数：组件卸载时自动中断。 */
export const forker = <R>(): Effect.Effect<Fork<R>, never, R | Scope.Scope> =>
  Effect.contextWith((context: Context.Context<R | Scope.Scope>) =>
    Effect.map(Effect.scope, (scope) => forkWith<R>(context, scope)),
  )

/** 带记忆的派生值：结果没变就不惊动下游。滚动这类高频来源要用它挡一下。 */
export const memo = <A>(read: Read<A>): Effect.Effect<Read<A>, never, Scope.Scope> =>
  Effect.gen(function* () {
    let out: Signal<A> | undefined
    yield* watch(read, (value) => { if (out) out.set(value); else out = signal(value) })
    return out!
  })

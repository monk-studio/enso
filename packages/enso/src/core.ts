// Core: signals + Effect's Scope. No DOM here; with another rendering layer it can drive a canvas or a game scene.

import { Cause, type Context, Effect, Fiber, type Layer, Queue, Scope, Stream } from "effect"
import { fault, type FaultKind } from "./faults.js"
import { type Read, type Signal, signal, watch as unsafeWatch } from "./signal.js"

// ---- Signal ⇄ Stream: the only way in and out of the outside world ----

/** Signal → Stream. Debouncing, cancelling and retrying all use Stream's own operators. */
export const changes = <A>(read: Read<A>): Stream.Stream<A> =>
  Stream.callback<A>((queue) => watch(read, (value) => { Queue.offerUnsafe(queue, value) }), {
    bufferSize: 1,
    strategy: "sliding",
  })

/** Stream → signal. Unsubscribes when the component unmounts. */
export const state = <A, R>(stream: Stream.Stream<A, never, R>, initial: A): Effect.Effect<Read<A>, never, R | Scope.Scope> =>
  Effect.gen(function* () {
    const out = signal(initial)
    const fork = yield* forker<R>()
    fork(Stream.runForEach(stream, (value) => Effect.sync(() => out.set(value))))
    return out
  })

/** Waits until the condition holds. */
export const settled = (ready: Read<boolean>): Effect.Effect<void> =>
  changes(ready).pipe(Stream.filter((ok) => ok), Stream.take(1), Stream.runDrain)

/** The three states of one load, plus retry. Work still running is cancelled when the component unmounts. */
export type Loaded<A, E> = { readonly tag: "loading" } | { readonly tag: "failed"; readonly error: E } | { readonly tag: "ready"; readonly value: A }
export const load = <A, E, R>(effect: Effect.Effect<A, E, R>): Effect.Effect<{
  readonly state: Read<Loaded<A, E>>
  readonly retry: () => void
  /** Fetches again quietly: keeps the old value until the new one arrives, and ignores a failure */
  readonly refresh: () => void
}, never, R | Scope.Scope> =>
  Effect.gen(function* () {
    const fork = yield* forker<R>()
    const state = signal<Loaded<A, E>>({ tag: "loading" })
    let turn = 0 // Only the latest request counts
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

// ---- For the rendering layer ----

export const watch = <A>(read: Read<A>, react: (value: A) => void) =>
  Effect.acquireRelease(
    Effect.sync(() => unsafeWatch(read, react)),
    (stop) => Effect.sync(stop),
  )

export type Fork<R> = (effect: Effect.Effect<unknown, never, R | Scope.Scope>, scope?: Scope.Scope) => void

/** An Effect that dies of something nobody expected reports it. Being interrupted is no fault */
export const reporting = <A, E, R>(kind: FaultKind, effect: Effect.Effect<A, E, R>): Effect.Effect<A, E, R> =>
  Effect.tapCause(effect, (cause) => Cause.hasInterruptsOnly(cause) ? Effect.void : Effect.sync(() => fault(kind, Cause.squash(cause))))

/** Runs an Effect in the given Scope; it is interrupted when the Scope closes. */
export const forkWith =
  <R>(context: Context.Context<R | Scope.Scope>, parent: Scope.Scope, kind: FaultKind = "task"): Fork<R> =>
  (effect, scope = parent) => {
    Fiber.runIn(Effect.runForkWith(context)(Scope.provide(reporting(kind, effect), scope)), scope)
  }

/**
 * Runs a whole app until it is interrupted. If it fails there is no UI left, so that is always reported.
 * The services come separately, because they have to live as long as the app: provided to app itself, they would be gone as soon as the UI is built.
 */
export const run = <R, E, E2>(app: Effect.Effect<unknown, E, R | Scope.Scope>, services: Layer.Layer<R, E2>): Fiber.Fiber<never, E | E2> =>
  Effect.runFork(reporting("start", Effect.suspend(() => app).pipe(Effect.andThen(Effect.never), Effect.scoped, Effect.provide(services)) as Effect.Effect<never, E | E2>))

/** Gets the current component's fork function: what it starts is interrupted on unmount. */
export const forker = <R>(kind?: FaultKind): Effect.Effect<Fork<R>, never, R | Scope.Scope> =>
  Effect.contextWith((context: Context.Context<R | Scope.Scope>) =>
    Effect.map(Effect.scope, (scope) => forkWith<R>(context, scope, kind)),
  )

/** Memoized derived value: an unchanged result does not disturb anything downstream. Put it between frequent sources, such as scrolling, and what reads them. */
export const memo = <A>(read: Read<A>): Effect.Effect<Read<A>, never, Scope.Scope> =>
  Effect.gen(function* () {
    let out: Signal<A> | undefined
    yield* watch(read, (value) => { if (out) out.set(value); else out = signal(value) })
    return out!
  })

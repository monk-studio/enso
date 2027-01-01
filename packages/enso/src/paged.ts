// Paged list: the total is known up front, and content is fetched wherever you scroll to. Parts that fly past are never requested.

import { Effect, type Scope } from "effect"
import { forker } from "./core.js"
import { type Read, signal } from "./signal.js"

export interface Page<A> { readonly items: ReadonlyArray<A>; readonly total: number }
export interface Paged<A, E = never> {
  /** undefined until the first page arrives */
  readonly total: Read<number | undefined>
  /** undefined until fetched */
  readonly at: (index: number) => A | undefined
  /** Error of the latest request; cleared by the next success */
  readonly error: Read<E | undefined>
  /** The range [from, to) is wanted now */
  readonly need: (from: number, to: number) => void
  readonly retry: () => void
  /** The unbroken run already fetched around index, and where it starts */
  readonly run: (index: number) => { readonly start: number; readonly items: ReadonlyArray<A> }
}

export const paged = <A, E, R>(
  fetch: (start: number, limit: number) => Effect.Effect<Page<A>, E, R>,
  { size = 100, parallel = 3 } = {},
): Effect.Effect<Paged<A, E>, never, R | Scope.Scope> => Effect.gen(function* () {
  const fork = yield* forker<R>()
  const total = signal<number | undefined>(undefined)
  const pages = signal<ReadonlyArray<ReadonlyArray<A> | undefined>>([])
  const error = signal<E | undefined>(undefined)
  const flying = new Set<number>()
  let range: readonly [number, number] = [0, 1]

  // Each time a slot frees up, pick the page wanted most right now; pages wanted earlier but scrolled away are never fetched
  const pump = () => {
    const last = Math.ceil((total() ?? 1) / size), [from, to] = range
    const first = Math.floor(from / size), end = Math.ceil(to / size)
    // While the total is unknown, get the first page; after that, visible pages first, then one on either side
    const wanted = total() === undefined ? [0] : [...Array.from({ length: Math.max(0, end - first) }, (_, i) => first + i), end, first - 1]
    for (const page of wanted) {
      if (flying.size >= parallel) return
      if (page < 0 || page >= last || pages()[page] || flying.has(page)) continue
      flying.add(page)
      fork(Effect.match(fetch(page * size, size), {
        onSuccess: (got) => {
          flying.delete(page)
          error.set(undefined)
          total.set(got.total)
          pages.update((old) => { const next = [...old]; next[page] = got.items; return next })
          pump()
        },
        // No retry of its own: scrolling or pressing Retry asks again, so a server that is down is not hammered
        onFailure: (e) => { flying.delete(page); error.set(e) },
      }))
    }
  }
  const at = (index: number) => pages()[Math.floor(index / size)]?.[index % size]
  pump()
  return {
    total, error, at,
    need: (from, to) => { if (from !== range[0] || to !== range[1]) { range = [from, to]; pump() } },
    retry: pump,
    run: (index) => {
      const all = pages(), page = Math.floor(index / size)
      let first = page, end = page
      while (first > 0 && all[first - 1]) first--
      while (all[end]) end++
      return { start: first * size, items: all.slice(first, end).flatMap((p) => p!) }
    },
  }
})

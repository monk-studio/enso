// 分页列表：总数一开始就知道，内容滚到哪里取到哪里。飞快滚过去的部分不会去请求。

import { Effect, type Scope } from "effect"
import { forker } from "./core"
import { type Read, signal } from "./signal"

export interface Page<A> { readonly items: ReadonlyArray<A>; readonly total: number }
export interface Paged<A, E = never> {
  /** 还没有拿到第一页时是 undefined */
  readonly total: Read<number | undefined>
  /** 还没取到时是 undefined */
  readonly at: (index: number) => A | undefined
  /** 最近一次请求的错误；成功一次就清掉 */
  readonly error: Read<E | undefined>
  /** 现在要看 [from, to) 这一段 */
  readonly need: (from: number, to: number) => void
  readonly retry: () => void
  /** index 前后已经连着取到的那一段，以及它从哪里开始 */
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

  // 每空出一个名额，才看此刻最想要哪一页；早先想要、现在已经滚走的就不取了
  const pump = () => {
    const last = Math.ceil((total() ?? 1) / size), [from, to] = range
    const first = Math.floor(from / size), end = Math.ceil(to / size)
    // 不知道总数时先要第一页；知道了就先要看得见的，再要前后各一页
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
        // 不自己重试：滚动或点「重试」会再来，服务器不通时不会一直撞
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

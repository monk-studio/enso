// Reactive core: reads are recorded, writes notify.

import { fault, type Where } from "./faults"

export type Read<A> = () => A
export interface Signal<A> extends Read<A> {
  set(value: A): void
  update(f: (value: A) => A): void
}

interface Observer {
  readonly deps: Set<Set<Observer>>
  notify(): void
}

let current: Observer | undefined

const track = (subs: Set<Observer>) => {
  if (!current) return
  subs.add(current)
  current.deps.add(subs)
}

const detach = (o: Observer) => {
  for (const subs of o.deps) subs.delete(o)
  o.deps.clear()
}

const observe = <A>(o: Observer | undefined, read: Read<A>): A => {
  const previous = current
  current = o
  try {
    return read()
  } finally {
    current = previous
  }
}

/** State: a value plus a list of subscribers. */
export const signal = <A>(value: A): Signal<A> => {
  const subs = new Set<Observer>()
  const read = () => (track(subs), value)
  const set = (next: A) => {
    if (Object.is(next, value)) return
    value = next
    for (const o of [...subs]) o.notify()
  }
  return Object.assign(read, { set, update: (f: (value: A) => A) => set(f(value)) })
}

/** Derived value: an upstream change only marks it dirty; it recomputes when someone reads it. */
export const computed = <A>(read: Read<A>): Read<A> => {
  const subs = new Set<Observer>()
  let cache: { value: A } | undefined
  const self: Observer = {
    deps: new Set(),
    notify() {
      cache = undefined
      detach(self)
      for (const o of [...subs]) o.notify()
    },
  }
  return () => {
    track(subs)
    return (cache ??= { value: observe(self, read) }).value
  }
}

// ---- For the rendering layer only, not exported to component authors ----

interface Watcher extends Observer {
  readonly id: number
  readonly where?: () => Where
  run(): void
}

let nextId = 0
const queue = new Set<Watcher>()
const heap: Watcher[] = [] // Min-heap by id; stopped watchers stay in the heap and are skipped when popped

const push = (w: Watcher) => {
  let i = heap.push(w) - 1
  while (i > 0) {
    const parent = (i - 1) >> 1
    if (heap[parent].id <= w.id) break
    heap[i] = heap[parent]
    i = parent
  }
  heap[i] = w
}

const pop = (): Watcher | undefined => {
  const top = heap[0]
  const last = heap.pop()
  if (!last || heap.length === 0) return top
  let i = 0
  for (;;) {
    let child = 2 * i + 1
    if (child >= heap.length) break
    if (child + 1 < heap.length && heap[child + 1].id < heap[child].id) child++
    if (heap[child].id >= last.id) break
    heap[i] = heap[child]
    i = child
  }
  heap[i] = last
  return top
}

const flush = () => {
  // A parent is always created before its children. Running in id order lets it unmount stale children first.
  for (let next = pop(); next; next = pop()) {
    if (!queue.delete(next)) continue
    try {
      next.run()
    } catch (error) {
      fault("update", error, next.where?.())
    }
  }
}

/**
 * Runs once right away; after that, runs again in a microtask whenever the result of read changes. Returns a function that stops it.
 * If a later run throws, that is reported (with where it was) and the watcher waits for the next change.
 */
export const watch = <A>(read: Read<A>, react: (value: A) => void, where?: () => Where): (() => void) => {
  let last: { value: A } | undefined
  const self: Watcher = {
    id: nextId++,
    where,
    deps: new Set(),
    notify() {
      detach(self)
      if (heap.length === 0) queueMicrotask(flush)
      queue.add(self)
      push(self)
    },
    run() {
      const value = observe(self, read)
      if (last && Object.is(last.value, value)) return
      last = { value }
      observe(undefined, () => react(value))
    },
  }
  self.run()
  return () => {
    queue.delete(self)
    detach(self)
  }
}

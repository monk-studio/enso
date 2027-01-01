// Reactive core: reads are recorded, writes notify.

import { fault, type Where } from "./faults.js"

export type Read<A> = () => A
export interface Signal<A> extends Read<A> {
  set(value: A): void
  update(f: (value: A) => A): void
}

type Subs = Set<Observer>
interface Observer {
  /** What it read last time, in the order it was first read */
  readonly deps: Subs[]
  /** How many of them it has read again so far. Nearly always it reads the same ones in the same order, and then nothing has to be subscribed or unsubscribed */
  at: number
  notify(): void
}

let current: Observer | undefined

const cut = (o: Observer, from: number) => {
  const { deps } = o
  if (deps.length <= from) return
  for (let i = from; i < deps.length; i++) deps[i].delete(o)
  deps.length = from
}

const track = (subs: Subs) => {
  const o = current
  if (o === undefined) return
  const { deps, at } = o
  if (deps[at] === subs) { o.at = at + 1; return }
  // Read before in this run. Looking further back costs more than it saves; not finding it is only slower, never wrong
  for (let i = at - 1, end = Math.max(0, at - 8); i >= end; i--) if (deps[i] === subs) return
  cut(o, at)
  if (subs.has(o)) return
  subs.add(o)
  deps.push(subs)
  o.at = at + 1
}

/** Reads on behalf of o. Whatever it does not read any more, it no longer hears from */
const observe = <A>(o: Observer, read: Read<A>): A => {
  const previous = current
  current = o
  o.at = 0
  try {
    return read()
  } finally {
    current = previous
    cut(o, o.at)
  }
}

/** State: a value plus a list of subscribers. */
export const signal = <A>(value: A): Signal<A> => {
  const subs: Subs = new Set()
  const read = () => (track(subs), value)
  const set = (next: A) => {
    if (Object.is(next, value)) return
    value = next
    subs.forEach(tell)
  }
  return Object.assign(read, { set, update: (f: (value: A) => A) => set(f(value)) })
}

/** Derived value: an upstream change only marks it dirty; it recomputes when someone reads it. */
export const computed = <A>(read: Read<A>): Read<A> => {
  const subs: Subs = new Set()
  /** told: those who read it know that it changed, and need not hear it again until it was worked out anew, or at least tried */
  let fresh = false, told = false, value: A
  const self: Observer = {
    deps: [],
    at: 0,
    notify() {
      // Nobody is left who reads it: let go of what it read, or that would keep it alive
      fresh = false
      if (subs.size === 0) return cut(self, 0)
      if (told) return
      told = true
      subs.forEach(tell)
    },
  }
  return () => {
    track(subs)
    if (!fresh) { told = false; value = observe(self, read); fresh = true }
    return value
  }
}
/** Being told only marks and queues, so nobody subscribes or leaves meanwhile */
const tell = (o: Observer) => o.notify()

// ---- For the rendering layer only, not exported to component authors ----

interface Watcher extends Observer {
  readonly id: number
  /** It waits for its turn. One that was stopped stays in the heap, and is skipped */
  queued: boolean
  readonly where?: () => Where
  run(): void
}

let nextId = 0
const heap: Watcher[] = [] // Min-heap by id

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
    if (!next.queued) continue
    next.queued = false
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
  let ran = false, last: A
  const self: Watcher = {
    id: nextId++,
    where,
    deps: [],
    at: 0,
    queued: false,
    notify() {
      if (self.queued) return
      self.queued = true
      if (heap.length === 0) queueMicrotask(flush)
      push(self)
    },
    run() {
      const value = observe(self, read)
      if (ran && Object.is(last, value)) return
      ran = true
      last = value
      const previous = current
      current = undefined
      try { react(value) } finally { current = previous }
    },
  }
  self.run()
  return () => {
    self.queued = false
    cut(self, 0)
  }
}

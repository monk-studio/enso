// 响应式内核：读的时候记账，写的时候通知。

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

/** 状态：一个值 + 一个订阅者列表。 */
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

/** 派生值：上游变了只标脏，有人读才重算。 */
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

// ---- 以下只给渲染层用，不对组件作者导出 ----

interface Watcher extends Observer {
  readonly id: number
  run(): void
}

let nextId = 0
const queue = new Set<Watcher>()
const heap: Watcher[] = [] // 按 id 的小顶堆；已停止的 watcher 留在堆里，弹出时跳过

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
  // 父节点总比子节点先创建。按 id 执行，父级就能先卸载掉过期的子级。
  for (let next = pop(); next; next = pop()) {
    if (!queue.delete(next)) continue
    try {
      next.run()
    } catch (error) {
      reportError(error)
    }
  }
}

/** 立即执行一次；之后每当 read 的结果变化，就在微任务里再执行。返回停止函数。 */
export const watch = <A>(read: Read<A>, react: (value: A) => void): (() => void) => {
  let last: { value: A } | undefined
  const self: Watcher = {
    id: nextId++,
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

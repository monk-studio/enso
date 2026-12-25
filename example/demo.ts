import { Context, Effect, Layer, Stream } from "effect"
import { DomHost, h } from "@monk-studio/enso/dom"
import { changes, computed, each, mount, signal, state, when } from "@monk-studio/enso"

// 1. 信号与派生值
const Counter = Effect.gen(function* () {
  const count = signal(0)
  const double = computed(() => count() * 2)
  return yield* h("section", {},
    h("h2", {}, "计数器"),
    h("p", { class: "big" }, count, " × 2 = ", double),
    h("button", { onClick: () => count.update((n) => n + 1) }, "+1"),
  )
})

// 2. 生命周期：卸载时 Stream 自动停止，不用写清理函数
const Clock = Effect.gen(function* () {
  const now = () => new Date().toLocaleTimeString()
  const time = yield* state(Stream.map(Stream.tick("1 second"), now), now())
  yield* Effect.addFinalizer(() => Effect.sync(() => console.log("clock: scope closed")))
  return yield* h("p", { class: "big" }, time)
})

const ClockPanel = Effect.gen(function* () {
  const open = signal(true)
  return yield* h("section", {},
    h("h2", {}, "时钟"),
    when(open, () => Clock, () => h("p", { class: "big muted" }, "已卸载")),
    h("button", { onClick: () => open.update((o) => !o) }, () => (open() ? "卸载" : "挂载")),
  )
})

// 3. 异步：依赖写在类型里；新输入自动取消旧请求，没有竞态
class Library extends Context.Service<Library, {
  readonly search: (query: string) => Effect.Effect<ReadonlyArray<string>>
}>()("Library") {}

const Search = Effect.gen(function* () {
  const library = yield* Library
  const query = signal("")
  const results = yield* state(
    changes(query).pipe(
      Stream.debounce("150 millis"),
      Stream.switchMap((q) => Stream.fromEffect(library.search(q))),
    ),
    [],
  )
  return yield* h("section", {},
    h("h2", {}, "搜索"),
    h("input", {
      placeholder: "试试 s",
      value: query,
      onInput: (e) => query.set((e.target as HTMLInputElement).value),
    }),
    h("ul", {}, each(results, (name) => name, (name) => h("li", {}, name))),
  )
})

const App = h("main", {}, Counter, ClockPanel, Search)

const names = ["React", "Solid", "Svelte", "Vue", "Angular", "Preact", "Lit"]
const LibraryLive = Layer.succeed(Library, {
  // 输入越短越慢：没有取消机制的话，旧结果会盖掉新结果
  search: (q) =>
    Effect.sleep(q.length <= 1 ? "800 millis" : "100 millis").pipe(
      Effect.map(() => names.filter((n) => n.toLowerCase().includes(q.toLowerCase()))),
      Effect.onInterrupt(() => Effect.sync(() => console.log(`search "${q}": interrupted`))),
    ),
})

mount(App, document.querySelector("#app")!).pipe(
  Effect.andThen(Effect.never),
  Effect.scoped,
  Effect.provide(LibraryLive), // 删掉这一行就无法通过类型检查
  Effect.provide(DomHost),
  Effect.runFork,
)

import { Context, Effect, Layer, Stream } from "effect"
import { DomHost, h } from "@monk-studio/enso/dom"
import { changes, computed, each, mount, signal, state, when } from "@monk-studio/enso"

// 1. Signals and derived values
const Counter = Effect.gen(function* () {
  const count = signal(0)
  const double = computed(() => count() * 2)
  return yield* h("section", {},
    h("h2", {}, "Counter"),
    h("p", { class: "big" }, count, " × 2 = ", double),
    h("button", { onClick: () => count.update((n) => n + 1) }, "+1"),
  )
})

// 2. Lifecycle: the Stream stops by itself on unmount, with no cleanup to write
const Clock = Effect.gen(function* () {
  const now = () => new Date().toLocaleTimeString()
  const time = yield* state(Stream.map(Stream.tick("1 second"), now), now())
  yield* Effect.addFinalizer(() => Effect.sync(() => console.log("clock: scope closed")))
  return yield* h("p", { class: "big" }, time)
})

const ClockPanel = Effect.gen(function* () {
  const open = signal(true)
  return yield* h("section", {},
    h("h2", {}, "Clock"),
    when(open, () => Clock, () => h("p", { class: "big muted" }, "Unmounted")),
    h("button", { onClick: () => open.update((o) => !o) }, () => (open() ? "Unmount" : "Mount")),
  )
})

// 3. Async: dependencies are in the types; new input cancels the old request, so there are no races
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
    h("h2", {}, "Search"),
    h("input", {
      placeholder: "Try s",
      value: query,
      onInput: (e) => query.set((e.target as HTMLInputElement).value),
    }),
    h("ul", {}, each(results, (name) => name, (name) => h("li", {}, name))),
  )
})

const App = h("main", {}, Counter, ClockPanel, Search)

const names = ["React", "Solid", "Svelte", "Vue", "Angular", "Preact", "Lit"]
const LibraryLive = Layer.succeed(Library, {
  // Shorter input is slower: without cancellation, old results would overwrite new ones
  search: (q) =>
    Effect.sleep(q.length <= 1 ? "800 millis" : "100 millis").pipe(
      Effect.map(() => names.filter((n) => n.toLowerCase().includes(q.toLowerCase()))),
      Effect.onInterrupt(() => Effect.sync(() => console.log(`search "${q}": interrupted`))),
    ),
})

mount(App, document.querySelector("#app")!).pipe(
  Effect.andThen(Effect.never),
  Effect.scoped,
  Effect.provide(LibraryLive), // remove this line and it no longer type-checks
  Effect.provide(DomHost),
  Effect.runFork,
)

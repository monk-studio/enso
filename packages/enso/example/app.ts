// One codebase, three platforms: nothing in this file is specific to any of them.
// What it needs from the platform (storage) is a service dependency, and each platform provides it.

import { Context, Effect, Stream } from "effect"
import {
  button, changes, column, computed, each, input, row, scroll, signal, spacer, state, text, toggle, when,
} from "@monk-studio/enso"

/** Platform capability: loads and saves a piece of text. localStorage on the web, a file on native. */
export class Storage extends Context.Service<Storage, {
  readonly platform: string
  readonly load: Effect.Effect<string | null>
  readonly save: (data: string) => Effect.Effect<void>
}>()("app/Storage") {}

interface Task { readonly id: number; readonly title: string; readonly done: boolean }

const Clock = Effect.gen(function* () {
  const now = () => new Date().toTimeString().slice(0, 8)
  const time = yield* state(Stream.map(Stream.tick("1 second"), now), now())
  return yield* text({ id: "clock", color: "secondary" }, time)
})

export const App = Effect.gen(function* () {
  const storage = yield* Storage
  const saved = yield* storage.load
  const tasks = signal<ReadonlyArray<Task>>(saved ? JSON.parse(saved) : [])
  const draft = signal("")
  const onlyOpen = signal(false)

  const open = computed(() => tasks().filter((t) => !t.done).length)
  const shown = computed(() => (onlyOpen() ? tasks().filter((t) => !t.done) : tasks()))

  const add = () => {
    const title = draft().trim()
    if (!title) return
    const id = Math.max(0, ...tasks().map((t) => t.id)) + 1
    tasks.update((all) => [...all, { id, title, done: false }])
    draft.set("")
  }
  const setDone = (id: number, done: boolean) =>
    tasks.update((all) => all.map((t) => (t.id === id ? { ...t, done } : t)))

  // Saves half a second after the last change; a change while saving cancels the old save and starts over
  const status = yield* state(
    changes(tasks).pipe(
      Stream.drop(1),
      Stream.debounce("500 millis"),
      Stream.switchMap((all) => Stream.fromEffect(Effect.as(storage.save(JSON.stringify(all)), "Saved"))),
    ),
    "",
  )

  return yield* column({ grow: 1, padding: 20, gap: 14, align: "stretch" },
    row({ align: "center" }, text({ size: 28, weight: "bold" }, "Tasks"), spacer(), Clock),
    row({ gap: 8, align: "center" },
      input({ id: "draft", grow: 1, value: draft, placeholder: "What needs doing?", onInput: (t) => draft.set(t), onSubmit: add }),
      button({ id: "add", kind: "primary", enabled: () => draft().trim() !== "", onPress: add }, "Add"),
    ),
    scroll({ grow: 1, gap: 8, align: "stretch" },
      each(shown, (t) => t.id, (task) =>
        row({ gap: 10, padding: 10, radius: 10, align: "center", background: "card" },
          toggle({ id: `done-${task().id}`, value: () => task().done, label: () => task().title, onChange: (on) => setDone(task().id, on) }),
          text({
            grow: 1,
            strike: () => task().done,
            color: () => (task().done ? "secondary" : "label"),
          }, () => task().title),
          button({ id: `delete-${task().id}`, kind: "plain", onPress: () => tasks.update((all) => all.filter((t) => t.id !== task().id)) }, "Delete"),
        )),
      when(() => shown().length === 0, () => text({ color: "secondary" }, "No tasks yet. Add one.")),
    ),
    row({ gap: 8, align: "center" },
      text({ color: "secondary" }, open, " left"),
      button({ id: "filter", kind: "plain", onPress: () => onlyOpen.update((v) => !v) }, () => (onlyOpen() ? "Show All" : "Show Open")),
      spacer(),
      text({ color: "secondary" }, status, () => (status() ? " · " : ""), storage.platform),
    ),
  )
})

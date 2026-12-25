// 一份代码，三个平台：这个文件里没有任何平台相关的东西。
// 需要平台能力的地方（存储）写成服务依赖，由各平台提供实现。

import { Context, Effect, Stream } from "effect"
import {
  button, changes, column, computed, each, input, row, scroll, signal, spacer, state, text, toggle, when,
} from "@monk-studio/enso"

/** 平台能力：存取一段文字。网页用 localStorage，原生用 UserDefaults。 */
export class Storage extends Context.Service<Storage, {
  readonly platform: string
  readonly load: Effect.Effect<string | null>
  readonly save: (data: string) => Effect.Effect<void>
}>()("app/Storage") {}

interface Task { readonly id: number; readonly title: string; readonly done: boolean }

const Clock = Effect.gen(function* () {
  const now = () => new Date().toTimeString().slice(0, 8)
  const time = yield* state(Stream.map(Stream.tick("1 second"), now), now())
  return yield* text({ color: "secondary" }, time)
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

  // 停手半秒后保存；保存途中又改了，就取消旧的重来
  const status = yield* state(
    changes(tasks).pipe(
      Stream.drop(1),
      Stream.debounce("500 millis"),
      Stream.switchMap((all) => Stream.fromEffect(Effect.as(storage.save(JSON.stringify(all)), "已保存"))),
    ),
    "",
  )

  return yield* column({ grow: 1, padding: 20, gap: 14, align: "stretch" },
    row({ align: "center" }, text({ size: 28, weight: "bold" }, "任务"), spacer(), Clock),
    row({ gap: 8, align: "center" },
      input({ grow: 1, value: draft, placeholder: "要做什么？", onInput: (t) => draft.set(t), onSubmit: add }),
      button({ kind: "primary", enabled: () => draft().trim() !== "", onPress: add }, "添加"),
    ),
    scroll({ grow: 1, gap: 8, align: "stretch" },
      each(shown, (t) => t.id, (task) =>
        row({ gap: 10, padding: 10, radius: 10, align: "center", background: "card" },
          toggle({ value: () => task().done, label: () => task().title, onChange: (on) => setDone(task().id, on) }),
          text({
            grow: 1,
            strike: () => task().done,
            color: () => (task().done ? "secondary" : "label"),
          }, () => task().title),
          button({ kind: "plain", onPress: () => tasks.update((all) => all.filter((t) => t.id !== task().id)) }, "删除"),
        )),
      when(() => shown().length === 0, () => text({ color: "secondary" }, "没有任务，先加一个。")),
    ),
    row({ gap: 8, align: "center" },
      text({ color: "secondary" }, "剩 ", open, " 件"),
      button({ kind: "plain", onPress: () => onlyOpen.update((v) => !v) }, () => (onlyOpen() ? "显示全部" : "只看未完成")),
      spacer(),
      text({ color: "secondary" }, status, () => (status() ? " · " : ""), storage.platform),
    ),
  )
})

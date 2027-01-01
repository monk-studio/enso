import { expect, test } from "vitest"
import { Effect, Exit, Scope } from "effect"
import { button, column, each, mount, signal, text, type View, when } from "@monk-studio/enso"
import { Mem, memory, random } from "@monk-studio/enso/testing"

const render = (view: View) => {
  const root = new Mem("root")
  const scope = Effect.runSync(Scope.make())
  Effect.runSync(mount(view, root).pipe(Scope.provide(scope), Effect.provide(memory().layer)))
  return { root, close: () => Effect.runSync(Scope.close(scope, Exit.void)) }
}
const tick = () => new Promise<void>((r) => setTimeout(r, 0))

test("list: after 1500 random inserts, removals, moves and updates, order, node reuse and cleanup are right", async () => {
  const rnd = random(7)
  type Row = { id: number; t: string }
  const list = signal<Row[]>([])
  const flag = signal(true)
  const alive = new Set<number>()
  const view = column({}, text({}, "["), each(list, (x) => x.id, (x) =>
    Effect.gen(function* () {
      const id = x().id
      alive.add(id)
      yield* Effect.addFinalizer(() => Effect.sync(() => { alive.delete(id) }))
      const cell = () => text({}, () => x().t)
      return yield* id % 3 === 0 ? when(flag, cell, () => column({}, cell())) : cell()
    })), text({}, "]"))
  const { root, close } = render(view)
  let rows: Row[] = []
  let id = 0
  const nodes = new Map<number, Mem>()
  for (let k = 0; k < 1500; k++) {
    const n = rows.filter(() => rnd(5) > 0)
    for (let a = rnd(4); a > 0; a--) n.splice(rnd(n.length + 1), 0, { id: ++id, t: `x${id}` })
    for (let s = rnd(4); s > 0 && n.length > 1; s--) {
      const i = rnd(n.length), j = rnd(n.length);
      [n[i], n[j]] = [n[j], n[i]]
    }
    if (rnd(10) === 0) n.reverse()
    if (rnd(15) === 0) n.length = 0
    rows = n.map((r) => (rnd(3) ? r : { ...r, t: `${r.t}!` }))
    list.set(rows)
    if (rnd(4) === 0) flag.update((f) => !f)
    await tick()
    expect(root.text).toBe(`[${rows.map((r) => r.t).join("")}]`)
    const cells = root.children[0].children.slice(1, -1)
    rows.forEach((r, i) => {
      if (r.id % 3 === 0) return
      if (nodes.has(r.id)) expect(cells[i]).toBe(nodes.get(r.id)!)
      nodes.set(r.id, cells[i])
    })
    expect(alive).toEqual(new Set(rows.map((r) => r.id)))
  }
  close()
  await tick()
  expect(root.children.length).toBe(0)
  expect(alive.size).toBe(0)
}, 20_000) // two seconds, but more than the usual five on a busy computer

test("parents update before children: when data goes empty, children never read the empty value", async () => {
  const user = signal<{ name: string } | null>({ name: "A" })
  const { root } = render(when(user, () => text({}, () => user()!.name)))
  user.set({ name: "B" })
  await tick()
  expect(root.text).toBe("B")
  user.set(null)
  await tick()
  expect(root.text).toBe("")
})

test("an async component holds its place and appears in the right position when ready", async () => {
  const slow = Effect.sleep("5 millis").pipe(Effect.andThen(text({}, "slow")))
  const { root } = render(column({}, each(() => [1, 2, 3], (n) => n, (n) => (n() === 2 ? slow : text({}, n())))))
  expect(root.text).toBe("13")
  await new Promise((r) => setTimeout(r, 30))
  expect(root.text).toBe("1slow3")
})

test("unmounting interrupts Effects started by events", async () => {
  let interrupted = false
  const { root, close } = render(button({
    onPress: () => Effect.never.pipe(Effect.onInterrupt(() => Effect.sync(() => { interrupted = true }))),
  }, "run"))
  root.children[0].props.onPress()
  close()
  await tick()
  expect(interrupted).toBe(true)
})

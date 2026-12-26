// Every way something can go wrong in JS: it is reported once, as data, with where it was, and the rest of the UI goes on
import { afterEach, beforeEach, expect, spyOn, test } from "bun:test"
import { Context, Data, Effect, Exit, Fiber, Layer, Scope } from "effect"
import { button, column, each, type Fault, fault, forker, mount, signal, text, type View, when } from "@monk-studio/enso"
import { run } from "../src/core"
import { frames, scrub, sendFaultsTo } from "@monk-studio/enso/faults"
import { Mem, memory } from "@monk-studio/enso/testing"

let faults: Fault[] = [], quiet: ReturnType<typeof spyOn>
beforeEach(() => { faults = []; sendFaultsTo((one) => faults.push(one)); quiet = spyOn(console, "error").mockImplementation(() => {}) })
afterEach(() => { sendFaultsTo(undefined); quiet.mockRestore() })

const tick = () => new Promise<void>((r) => setTimeout(r, 0))
const render = (view: View) => {
  const root = new Mem("root"), scope = Effect.runSync(Scope.make())
  Effect.runSync(mount(view, root).pipe(Scope.provide(scope), Effect.provide(memory().layer)))
  return { root, close: () => Effect.runSync(Scope.close(scope, Exit.void)) }
}
const texts = (n: Mem): string[] => [...(typeof n.props.text === "string" ? [n.props.text] : []), ...n.children.flatMap(texts)]
const find = (n: Mem, id: string): Mem | undefined => (n.props.id === id ? n : n.children.map((c) => find(c, id)).find(Boolean))
const boom = (): never => { throw new TypeError("boom") }

test("an event handler throws: reported with the control, and the next press works", () => {
  let bad = true
  const { root } = render(button({ id: "save", onPress: () => { if (bad) boom() } }, "Save"))
  const press = find(root, "save")!.props.onPress
  press()
  bad = false
  press()
  expect(faults).toMatchObject([{ from: "js", kind: "event", name: "TypeError", message: "boom", count: 1, where: { control: "button", id: "save", property: "onPress" } }])
  expect(faults[0].stack[0]).toMatchObject({ name: "boom", file: "faults.test.ts", line: expect.any(Number), column: expect.any(Number) })
})

test("an Effect started by a handler dies, or fails with something its type did not allow", async () => {
  class Lost extends Data.TaggedError("Lost")<{ message: string }> {}
  const { root } = render(column({}, button({ id: "a", onPress: () => Effect.die(new RangeError("too far")) }, "A"), button({ id: "b", onPress: () => Effect.fail(new Lost({ message: "gone" })) as any }, "B")) as View)
  find(root, "a")!.props.onPress(); find(root, "b")!.props.onPress()
  await tick()
  expect(faults.map(({ kind, name, message }) => [kind, name, message])).toEqual([["task", "RangeError", "too far"], ["task", "Lost", "gone"]])
})

test("a property cannot be computed: it keeps its old value, the ones next to it go on, and it recovers", async () => {
  const n = signal(1)
  const { root } = render(column({}, text({ id: () => `t${n()}` }, () => (n() === 2 ? boom() : `a${n()}`)), text({}, () => `b${n()}`)))
  n.set(2); await tick()
  expect(texts(root)).toEqual(["a1", "b2"])
  expect(faults).toMatchObject([{ kind: "update", where: { control: "text", id: "t2", property: "text" } }])
  n.set(3); await tick()
  expect(texts(root)).toEqual(["a3", "b3"])
  expect(faults).toHaveLength(1)
})

test("a row cannot be built, in any way: only that row stays empty, also when it stays in the list", async () => {
  const ways: Record<string, () => View> = {
    "throws outright": boom,
    "throws inside its Effect": () => Effect.gen(function* () { yield* Effect.void; return boom() }),
    dies: () => Effect.die(new TypeError("boom")),
    "has a property that throws": () => text({ id: "broken" }, boom),
  }
  for (const [way, bad] of Object.entries(ways)) {
    faults = []; sendFaultsTo((one) => faults.push(one))
    const list = signal(["a"])
    const { root, close } = render(each(list, (x) => x, (x) => (x() === "bad" ? bad() : text({}, x()))))
    list.set(["a", "bad"]); await tick()
    list.set(["a", "bad", "c"]); await tick()
    expect([way, texts(root)]).toEqual([way, ["a", "c"]])
    list.set(["d", "c", "bad", "a"]); await tick()
    expect([way, texts(root)]).toEqual([way, ["d", "c", "a"]])
    expect(faults.map((f) => [way, f.kind, f.message, f.count])).toEqual([[way, "build", "boom", 1]])
    if (way.startsWith("has")) expect(faults[0].where).toEqual({ control: "text", id: "broken", property: "text" })
    close()
  }
})

test("being interrupted is no fault", async () => {
  const on = signal(true)
  render(when(on, () => Effect.gen(function* () {
    const fork = yield* forker()
    fork(Effect.never)
    return yield* text({}, "x")
  })) as View)
  on.set(false); await tick()
  expect(faults).toEqual([])
})

test("the app cannot start", async () => {
  run(Effect.die(new Error("first")), Layer.empty)
  run(Effect.suspend(() => boom()), Layer.empty)
  run(Effect.void, Layer.effectDiscard(Effect.die(new Error("a service"))))
  await tick()
  expect(faults.map(({ kind, message }) => [kind, message])).toEqual([["start", "first"], ["start", "boom"], ["start", "a service"]])
})

test("an app without one of its services is a type error", () => {
  class Clock extends Context.Service<Clock, { readonly now: number }>()("test/Clock") {}
  // @ts-expect-error
  const forgotten = () => run(Clock, Layer.empty)
  const complete = () => run(Clock, Layer.succeed(Clock, { now: 1 }))
  expect([forgotten, complete]).toHaveLength(2)
})

test("the services of an app live as long as the app, not just until its UI is there", async () => {
  const log: string[] = []
  const lives = (name: string) => Effect.acquireRelease(Effect.sync(() => { log.push(`+${name}`) }), () => Effect.sync(() => { log.push(`-${name}`) }))
  const app = run(lives("ui"), Layer.effectDiscard(lives("service")))
  await tick()
  expect(log).toEqual(["+service", "+ui"])
  await Effect.runPromise(Fiber.interrupt(app))
  expect(log).toEqual(["+service", "+ui", "-ui", "-service"])
  expect(faults).toEqual([])
})

test("the same fault over and over is reported at 1, 10, 100; at most 50 different ones", () => {
  for (let i = 0; i < 150; i++) fault("callback", new Error("again"))
  expect(faults.map((f) => f.count)).toEqual([1, 10, 100])
  for (let i = 0; i < 100; i++) fault("callback", new Error(`other ${"x".repeat(i)}`))
  expect(faults).toHaveLength(3 + 49)
})

test("anything can be thrown, and reporting never throws itself", () => {
  const nasty = { get message() { return boom() } }
  for (const thrown of ["text", 42, null, undefined, {}, nasty, Object.create(null)]) expect(() => fault("callback", thrown)).not.toThrow()
  sendFaultsTo(() => boom())
  expect(() => fault("callback", new Error("the sink is broken"))).not.toThrow()
  expect(faults.map(({ name, message }) => [name, message])).toEqual([["string", "text"], ["number", "42"], ["object", "null"], ["undefined", "undefined"], ["Object", ""], ["Unreadable", "an error that throws when looked at"]])
})

test("nothing in it says who the user is", () => {
  const cases: ReadonlyArray<readonly [string, string]> = [
    ["GET http://music.example.com:8096/Items/ab12?api_key=s3cr3t failed", "GET <url> failed"],
    ["cannot open file:///Users/someone/Music/a.flac", "cannot open <url>"],
    ["no such file /Users/someone/Music/a.flac", "no such file /Users/<user>/Music/a.flac"],
    ["mail to some.one@example.com", "mail to <email>"],
    ["192.168.1.20:8096 refused", "<ip> refused"],
    ["item 4f1c9a0be2d34f7c8a9b0c1d2e3f4a5b", "item <id>"],
    ["undefined is not an object (evaluating 'track.name')", "undefined is not an object (evaluating 'track.name')"],
  ]
  for (const [before, after] of cases) expect(scrub(before)).toBe(after)
  expect(scrub("x ".repeat(5000)).length).toBeLessThan(502)
  fault("callback", Object.assign(new Error("x"), { stack: "Error: x\n    at open (file:///Users/someone/app/dist/app.js?v=1:10:20)" }))
  expect(faults[0].stack).toEqual([{ name: "open", file: "app.js", line: 10, column: 20 }])
})

test("reads the stacks of both engines", () => {
  expect(frames("Error: x\n    at build (/a/b/app.js:3:14)\n    at /a/b/app.js:9:1\n    at native")).toEqual([{ name: "build", file: "app.js", line: 3, column: 14 }, { file: "app.js", line: 9, column: 1 }])
  expect(frames("vZ@file:///x/app.js:34:168001\n@file:///x/app.js:34:168481\n[native code]")).toEqual([{ name: "vZ", file: "app.js", line: 34, column: 168001 }, { file: "app.js", line: 34, column: 168481 }])
  expect(frames(undefined)).toEqual([])
})

import { expect, test } from "vitest"
import { ahead } from "../src/ahead"

/** Swift's side, writing down what reaches it */
const fake = () => {
  const calls: string[] = []
  let nodes = 0, timers = 0
  const named = (x: any) => (x && typeof x === "object" ? x.name : String(x))
  const native: Record<string, any> = {
    platform: "ios", root: { name: "root" },
    blank: () => ({ name: `n${++nodes}` }),
    make: (node: any, type: string) => { calls.push(`make ${node.name} ${type}`) },
    create: (type: string) => { calls.push(`create ${type}`); return { name: `n${++nodes}` } },
    set: (node: any, key: string, value: any) => { calls.push(`set ${named(node)} ${key} ${String(value)}`) },
    insert: (parent: any, child: any, before: any) => { calls.push(`insert ${named(parent)} ${named(child)} ${named(before)}`) },
    remove: (node: any) => { calls.push(`remove ${named(node)}`) },
    timer: (_: number, act: () => void) => { calls.push("timer"); act(); return ++timers },
    clearTimer: (id: unknown) => { calls.push(`clearTimer ${String(id)}`) },
    load: (key: string) => `saved ${key}`,
    play: (song: string) => { calls.push(`play ${song}`) },
    convert: (text: string) => { calls.push("convert"); return text.toUpperCase() },
  }
  return { native, calls }
}

test("before there is a window, only what gives an answer at once reaches Swift; then all of it, in order", () => {
  const { native, calls } = fake(), { bridge, arrive } = ahead(native, [])
  const box = bridge.create("column"), text = bridge.create("text")
  bridge.set(text, "text", "hello")
  bridge.insert(box, text, null)
  bridge.insert(bridge.root, box, null)
  expect(bridge.load("a")).toBe("saved a")
  expect(bridge.platform).toBe("ios")
  expect(calls).toEqual([])
  arrive()
  expect(calls).toEqual(["make n1 column", "make n2 text", "set n2 text hello", "insert n1 n2 null", "insert root n1 null"])
})

test("a number that Swift gives out later can already be used", () => {
  const { native, calls } = fake(), { bridge, arrive } = ahead(native, [])
  const early = bridge.timer(10, () => {})
  bridge.clearTimer(early)
  const kept = bridge.timer(10, () => {})
  arrive()
  expect(calls).toEqual(["timer", "clearTimer 1", "timer"])
  bridge.clearTimer(kept)
  bridge.clearTimer(7)
  expect(calls.slice(3)).toEqual(["clearTimer 2", "clearTimer 7"])
})

test("what is asked for while catching up comes last, and nothing is lost", () => {
  const { native, calls } = fake(), { bridge, arrive } = ahead(native, [])
  const box = bridge.create("column")
  bridge.timer(0, () => bridge.set(box, "gap", 4))
  bridge.set(box, "padding", 8)
  arrive()
  expect(calls).toEqual(["make n1 column", "timer", "set n1 padding 8", "set n1 gap 4"])
  bridge.set(box, "gap", 5)
  expect(calls.at(-1)).toBe("set n1 gap 5")
  expect(bridge.create("row")).toEqual({ name: "n2" })
  expect(calls.at(-1)).toBe("create row")
})

test("the app's own functions wait for the main thread too, unless they have to answer", () => {
  const { native, calls } = fake(), { bridge, arrive } = ahead(native, ["convert", "play"], ["convert"])
  bridge.create("column")
  expect(bridge.convert("a")).toBe("A")
  expect(bridge.play("song")).toBeUndefined()
  expect(calls).toEqual(["convert"])
  arrive()
  expect(calls).toEqual(["convert", "make n1 column", "play song"])
  bridge.play("another")
  expect(calls.at(-1)).toBe("play another")
  expect(bridge.convert("b")).toBe("B")
})

test("an answer that came too late for JS is not lost in silence", () => {
  const { native, calls } = fake(), { bridge, arrive } = ahead(native, ["convert"])
  expect(bridge.convert("a")).toBeUndefined()
  bridge.create("column")
  expect(arrive).toThrow("convert: JS asked before there was a window")
  expect(calls).toEqual(["convert", "make n1 column"])
  expect(bridge.convert("b")).toBe("B")
})

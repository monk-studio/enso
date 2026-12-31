import { expect, test, vi } from "vitest"
import { computed, type Read, type Signal, watch } from "../src/signal"
import { type Fault, signal } from "@monk-studio/enso"
import { sendFaultsTo } from "@monk-studio/enso/faults"
import { random } from "@monk-studio/enso/testing"

const tick = () => new Promise<void>((r) => setTimeout(r, 0))

test("whatever is read this time, and only that, is heard from: 400 random graphs give what plain functions give", async () => {
  const rnd = random(11)
  for (let round = 0; round < 400; round++) {
    const sources: Signal<number>[] = Array.from({ length: 2 + rnd(5) }, () => signal(rnd(10)))
    const reads: Read<number>[] = [...sources], plain: Array<() => number> = sources.map((s) => () => s())
    for (let n = 1 + rnd(8); n > 0; n--) {
      // What it reads, how often and in which order depends on what it finds on the way
      const picks = Array.from({ length: 1 + rnd(12) }, () => rnd(reads.length)), turn = rnd(3)
      const sum = (from: ReadonlyArray<() => number>) => () => {
        let total = 0
        for (const pick of total % 2 ? picks.toReversed() : picks) { total += from[pick](); if (total % 3 === turn) total += from[picks[total % picks.length]]() }
        return total % 1000
      }
      reads.push(computed(sum([...reads])))
      plain.push(sum([...plain]))
    }
    const seen: number[] = [], runs = reads.map(() => 0)
    const stops = reads.map((read, i) => watch(read, (value) => { seen[i] = value; runs[i]++ }))
    for (let k = 0; k < 6; k++) {
      for (let c = rnd(3); c >= 0; c--) sources[rnd(sources.length)].set(rnd(10))
      await Promise.resolve(); await Promise.resolve()
      expect(seen).toEqual(plain.map((f) => f()))
    }
    for (const stop of stops) stop()
    const before = [...runs]
    for (const s of sources) s.set(s() + 1)
    await Promise.resolve(); await Promise.resolve()
    expect(runs).toEqual(before)
  }
  await tick()
})

test("a value is worked out once for all who read it, and not at all while nobody does", async () => {
  const a = signal(1), on = signal(true)
  let worked = 0
  const double = computed(() => { worked++; return a() * 2 })
  const seen: number[] = [], stops = [watch(() => (on() ? double() : -1), (v) => seen.push(v)), watch(() => (on() ? double() + 1 : -1), () => {})]
  expect(worked).toBe(1)
  a.set(2); await tick()
  expect([worked, seen]).toEqual([2, [2, 4]])
  on.set(false); await tick()
  a.set(3); a.set(4); await tick()
  expect([worked, seen]).toEqual([2, [2, 4, -1]])
  on.set(true); await tick()
  expect([worked, seen]).toEqual([3, [2, 4, -1, 8]])
  for (const stop of stops) stop()
})

test("a value that could not be worked out once is tried again at the next change, however far down it is read", async () => {
  const faults: Fault[] = [], quiet = vi.spyOn(console, "error").mockImplementation(() => {})
  sendFaultsTo((one) => faults.push(one))
  const list = signal<ReadonlyArray<string> | undefined>(["a"]), first = computed(() => list()![0]), loud = computed(() => `${first()}!`)
  const seen: string[] = [], stop = watch(loud, (v) => seen.push(v))
  for (const next of [undefined, ["b"], undefined, undefined, ["c"]]) { list.set(next); await tick() }
  expect(seen).toEqual(["a!", "b!", "c!"])
  expect(faults.map((one) => one.kind)).toContain("update")
  stop()
  sendFaultsTo(undefined)
  quiet.mockRestore()
})

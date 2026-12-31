import { expect, test } from "vitest"
import { Effect, Layer } from "effect"
import { column, signal } from "@monk-studio/enso"
import { line, rowsOf, shelf, virtual } from "@monk-studio/enso/phone"
import { flatten, memoryDriver, type Node, random } from "@monk-studio/enso/testing"

const words = (tree: Node) => flatten(tree).filter((n) => n.type === "text").map((n) => n.text)

test("a long list scrolls without making another cell; each shows what belongs in its place, in order", async () => {
  const songs = signal(Array.from({ length: 5000 }, (_, i) => `Song ${i}`)), rows = rowsOf(songs)
  let built = 0
  const list = virtual({ id: "list", height: () => 50, rows: () => rows }, (song, index) =>
    Effect.suspend(() => { built++; return line({ text: () => `${index()} ${song()}` }) }))
  const ui = await memoryDriver([list], Layer.empty, { width: 400, height: 500 })
  await ui.scroll("list", 10) // the spare rows are there from now on
  const made = built, { created } = ui.stats, rnd = random(3)
  let y = 10
  for (let k = 0; k < 300; k++) {
    y = Math.max(0, Math.min(5000 * 50 - 500, rnd(20) === 0 ? rnd(5000 * 50) : y + rnd(200) - 60))
    await ui.scroll("list", y)
    const seen = words(await ui.tree()), first = Number(seen[0]!.split(" ")[0])
    expect(seen).toEqual(seen.map((_, i) => `${first + i} Song ${first + i}`))
    expect(first * 50).toBeLessThanOrEqual(y)
    expect((first + seen.length) * 50).toBeGreaterThanOrEqual(y + 500)
  }
  expect([built, ui.stats.created]).toEqual([made, created])
  // One step past one row changes the one cell that comes in: where it is, and its text
  await ui.scroll("list", 100_010)
  const { sets } = ui.stats
  await ui.scroll("list", 100_060)
  expect(ui.stats.sets - sets).toBe(2)
  // Fewer things than fit: the cells that are left over go
  songs.set(["a", "b", "c"])
  await ui.scroll("list", 0)
  expect(words(await ui.tree())).toEqual(["0 a", "1 b", "2 c"])
  songs.set([])
  await ui.scroll("list", 0)
  expect(words(await ui.tree())).toEqual([])
  songs.set(["d", "e"])
  await ui.scroll("list", 0)
  expect(words(await ui.tree())).toEqual(["0 d", "1 e"])
  await ui.close()
})

test("so does a row that scrolls sideways", async () => {
  const covers = signal(Array.from({ length: 40 }, (_, i) => `Cover ${i}`))
  const ui = await memoryDriver([column({}, shelf({ id: "shelf", items: covers, width: 100, height: 80 }, (cover) => line({ text: () => cover() ?? "" })))], Layer.empty, { width: 400, height: 500 })
  const { created } = ui.stats
  for (const x of [150, 1200, 3600, 900, 0]) {
    await ui.scroll("shelf", x)
    const seen = words(await ui.tree()), first = covers().indexOf(seen[0]!)
    expect(seen).toEqual(covers().slice(first, first + seen.length))
    expect(first * 100).toBeLessThanOrEqual(x)
  }
  expect(ui.stats.created).toBe(created)
  await ui.close()
})

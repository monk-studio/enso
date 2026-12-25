import { expect, test } from "bun:test"
import { edgePull, grid, occupant, shifted } from "../src/grid"
import { random } from "@monk-studio/enso/testing"

test("随机尺寸下：可见的格子一个不漏，不多造，也不重叠、不出界", () => {
  const rnd = random(3)
  for (let k = 0; k < 5000; k++) {
    const width = 200 + rnd(2400), viewport = 100 + rnd(1500), count = rnd(3000)
    const padding = rnd(40), gap = rnd(30), header = rnd(2) * rnd(400), footer = rnd(100)
    const extra = 1 + rnd(80)
    const g = grid(width, count, { minWidth: rnd(4) ? 120 + rnd(200) : undefined, height: () => 30 + extra, gap, padding, header, footer })
    const y = rnd(Math.max(1, Math.ceil(g.contentHeight - viewport))) - 52
    const [start, end] = g.range(y, viewport)
    expect(end - start).toBeLessThanOrEqual((Math.ceil(viewport / (g.cellHeight + gap)) + 3) * g.columns)
    // 随机抽可见区域里的格子，必须在范围内
    for (let i = 0; i < Math.min(count, 60); i++) {
      const at = rnd(count), r = g.rect(at)
      if (r.y < y + viewport && r.y + g.cellHeight > y) expect(at >= start && at < end).toBe(true)
    }
    for (const at of [start, end - 1]) {
      if (at < 0 || at >= count) continue
      const r = g.rect(at)
      expect(r.x).toBeGreaterThanOrEqual(padding)
      expect(r.x + g.cellWidth).toBeLessThanOrEqual(width - padding + 1)
      expect(r.y + g.cellHeight).toBeLessThanOrEqual(g.contentHeight)
    }
    if (g.columns > 1) expect(g.rect(1).x - g.rect(0).x).toBeGreaterThanOrEqual(g.cellWidth)
  }
})

test("拖动排序：让位后的样子，和真的把那一项搬过去一模一样", () => {
  const rnd = random(5)
  for (let round = 0; round < 3000; round++) {
    const n = 1 + rnd(30), from = rnd(n), to = rnd(n), items = Array.from({ length: n }, (_, i) => i)
    const moved = items.toSpliced(from, 1).toSpliced(to, 0, from)
    expect(items.map((slot) => occupant(slot, from, to))).toEqual(moved)
    expect(items.map((i) => shifted(i, from, to))).toEqual(items.map((i) => moved.indexOf(i)))
    expect([shifted(from, -1, -1), occupant(to, -1, -1)]).toEqual([from, to]) // 手里没东西时谁都不动
    const g = grid(300, n, { height: () => 46, padding: 12, header: 108, footer: 84 })
    expect(g.slot(g.rect(from).y)).toBe(from)
  }
})
test("拖到边缘：中间不滚，越靠外越快，有上限", () => {
  const at = (y: number) => edgePull(y, 52, 600)
  expect([at(52 + 48), at(300), at(600 - 48)].map(Math.abs)).toEqual([0, 0, 0])
  let last = 0
  for (let y = 552; y < 900; y++) { expect(at(y)).toBeGreaterThanOrEqual(last); last = at(y) }
  expect([last, at(-500)]).toEqual([40, -40])
  expect(at(70)).toBeLessThan(0)
})

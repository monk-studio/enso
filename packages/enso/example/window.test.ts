// What a window up to its top edge is made of: `pnpm test` runs it in memory, `pnpm test:mac` on the real app
import { join } from "node:path"
import { Layer } from "effect"
import { describe, expect, test } from "vitest"
import { type Driver, findNode, idsWith, lint, memoryDriver, until } from "@monk-studio/enso/testing"
import { appDriver, type NativeDriver } from "@monk-studio/enso/testing-native"
import { windowDemo } from "./window"

const app = process.env.APP
const start = async (): Promise<Driver & Partial<NativeDriver>> => {
  const ui = app ? await appDriver(app, { DEMO: "window" }) : await memoryDriver([windowDemo], Layer.empty)
  await until(ui, "the window", (t) => !!findNode(t, "draft"))
  await ui.resize(900, 560)
  return ui
}
const shot = (ui: Partial<NativeDriver>, name: string) => ui.shot?.(join(import.meta.dirname, `build/window-${name}.png`))
const node = async (ui: Driver, id: string) => findNode(await ui.tree(), id)
const box = async (ui: Driver, id: string) => (await node(ui, id))!.frame!
const clean = async (ui: Driver & Partial<NativeDriver>) => { expect(lint(await ui.tree())).toEqual([]); expect(ui.logs ?? []).toEqual([]) }

// An iPhone has neither
describe.skipIf(process.env.SIMULATOR)("a window up to its top edge", () => {
  test("the text area grows up to its limit, and shrinks again", async () => {
    const ui = await start()
    await ui.type("draft", "one\ntwo\nthree")
    expect((await node(ui, "draft"))!.text).toBe("one\ntwo\nthree")
    if (app) {
      const three = (await box(ui, "draft"))[3]
      await ui.type("draft", "one")
      const one = (await box(ui, "draft"))[3]
      expect(three).toBeGreaterThan(one * 2)
      await ui.type("draft", "one\n")
      expect((await box(ui, "draft"))[3]).toBeGreaterThan(one * 1.5)
      await ui.type("draft", "a long line that has to wrap ".repeat(12))
      await shot(ui, "wrapped")
      expect((await box(ui, "draft"))[3]).toBeGreaterThan(one * 2)
      await ui.type("draft", Array.from({ length: 40 }, (_, i) => `line ${i}`).join("\n"))
      expect((await box(ui, "draft"))[3]).toBe(120)
      await shot(ui, "limit")
      await ui.type("draft", "")
      expect((await box(ui, "draft"))[3]).toBe(one)
      expect((await box(ui, "about"))[3]).toBeGreaterThan(one * 1.5) // the placeholder takes two lines here
      await ui.type("about", Array.from({ length: 20 }, (_, i) => `line ${i}`).join("\n"))
      expect((await box(ui, "about"))[3]).toBeGreaterThan(200)
    }
    await clean(ui)
    await ui.close()
  }, 30_000)

  test.runIf(app)("Return submits where there is something to submit, and starts a new line elsewhere", async () => {
    const ui = await start()
    await ui.keys!("draft", "Buy tea\r")
    await until(ui, "the note", (t) => findNode(t, "note-1")?.text === "Buy tea" && findNode(t, "draft")?.text === "")
    await ui.keys!("about", "one\rtwo")
    await until(ui, "two lines", (t) => findNode(t, "about")?.text === "one\ntwo")
    expect(idsWith(await ui.tree(), "note-")).toHaveLength(2)
    await clean(ui)
    await ui.close()
  }, 30_000)

  test("the line between two parts is dragged, within limits, and goes away with the part beside it", async () => {
    const ui = await start()
    await shot(ui, "start")
    for (const [to, share] of [[0.6, 0.6], [0.1, 0.25], [0.95, 0.75], [0.5, 0.5]] as const) {
      await ui.slide("divide", to)
      expect((await node(ui, "divide"))!.value).toBeCloseTo(share, 2)
      if (app) {
        const [x, , width] = await box(ui, "divide"), room = 900 - 180
        expect((180 + room - x) / room).toBeCloseTo(share, 2)
        expect(width).toBe(7)
        expect((await box(ui, "beside"))[0]).toBe(x + 7)
      }
    }
    await shot(ui, "dragged")
    await clean(ui)
    await ui.press("details")
    await until(ui, "one part", (t) => !findNode(t, "divide") && !findNode(t, "beside"))
    await clean(ui)
    await ui.press("details")
    await until(ui, "both again", (t) => !!findNode(t, "beside") && Math.abs((findNode(t, "divide")!.value as number) - 0.5) < 0.01)
    await ui.close()
  }, 30_000)

  test.runIf(app)("content reaches the top edge, and the sidebar's stays clear of the window's buttons", async () => {
    const ui = await start()
    expect((await box(ui, "side")).slice(0, 2)).toEqual([0, 0])
    expect((await box(ui, "count"))[1]).toBeGreaterThan(28)
    expect((await box(ui, "details"))[1]).toBeLessThan(20)
    await ui.close()
  }, 30_000)
})

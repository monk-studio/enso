// What tvOS adds: `pnpm test` runs it in memory, `pnpm test:tv` on an Apple TV in the simulator
import { join } from "node:path"
import { Layer } from "effect"
import { describe, expect, test } from "vitest"
import { type Driver, findNode, flatten, lint, memoryDriver, until } from "@monk-studio/enso/testing"
import { appDriver, type NativeDriver } from "@monk-studio/enso/testing-native"
import { tvDemo } from "./tv"

const app = process.env.TV && process.env.APP
const start = async (): Promise<Driver & Partial<NativeDriver>> => (app ? appDriver(app, { DEMO: "tv" }) : memoryDriver([tvDemo()], Layer.empty, { width: 1920, height: 1080 }))
const shot = (ui: Partial<NativeDriver>, name: string) => ui.shot?.(join(import.meta.dirname, `build/tv-${name}.png`))
const focused = async (ui: Driver) => flatten(await ui.tree()).find((n) => n.focused)?.id
const says = async (ui: Driver, id: string) => findNode(await ui.tree(), id)?.text
const clean = async (ui: Driver & Partial<NativeDriver>) => { expect(lint(await ui.tree())).toEqual([]); expect(ui.logs ?? []).toEqual([]) }

describe.skipIf(process.env.APP && !process.env.TV)("an Apple TV", () => {
  test("one thing takes the whole remote", async () => {
    const ui = await start()
    await until(ui, "the focus", (t) => findNode(t, "frame")?.focused === true)
    await ui.remote("menu") // only the guide goes
    await until(ui, "no guide", (t) => !findNode(t, "guide"))
    await expect(ui.remote("menu")).rejects.toThrow("leave the app")
    await ui.remote("right"); await ui.remote("right"); await ui.remote("left")
    expect(await says(ui, "info")).toBe("Photo 2")
    await ui.remote("play")
    expect(await says(ui, "state")).toBe("Paused")
    await ui.remote("select")
    expect(await says(ui, "info")).toBeUndefined()
    await ui.remote("select")
    await shot(ui, "frame")
    await clean(ui)
    await ui.close()
  })

  test("the focus goes into a cover, and back to what had it", async () => {
    const ui = await start()
    await until(ui, "the focus", (t) => findNode(t, "frame")?.focused === true)
    await ui.remote("select"); await ui.remote("up")
    await until(ui, "settings", (t) => findNode(t, "side-Photos")?.focused === true)
    await expect(ui.press("frame")).rejects.toThrow("behind")
    await ui.press("shuffle")
    await until(ui, "in the options", (t) => findNode(t, "shuffle")?.value === true && findNode(t, "looking")?.text === "Focus in: options")
    await ui.focus("seconds")
    await ui.remote("right"); await ui.remote("right"); await ui.remote("left")
    expect(await says(ui, "seconds-text")).toBe("7 seconds")
    await ui.focus("side-Clock")
    expect(await says(ui, "looking")).toBe("Focus in: sides")
    await shot(ui, "settings")
    await clean(ui)
    await ui.remote("menu")
    await until(ui, "the frame again", (t) => !findNode(t, "side-Clock") && findNode(t, "frame")?.focused === true)
    await ui.close()
  })

  test("a page on top, and back with Menu", async () => {
    const ui = await start()
    await until(ui, "the focus", (t) => findNode(t, "frame")?.focused === true)
    await ui.remote("select"); await ui.remote("up")
    await until(ui, "settings", (t) => !!findNode(t, "albums"))
    await ui.press("albums")
    await until(ui, "the albums", (t) => !!findNode(t, "album-5"))
    await ui.press("album-5")
    for (let row = 1; row <= 6; row++) await ui.focus(`album-${5 + row * 3}`) // what a remote does too: one row at a time, and the list follows
    expect(await focused(ui)).toBe("album-23")
    await shot(ui, "albums")
    await clean(ui)
    await ui.remote("menu")
    await until(ui, "the first page", (t) => findNode(t, "albums")?.focused === true)
    await ui.remote("menu")
    await until(ui, "the frame", (t) => findNode(t, "frame")?.focused === true)
    await ui.close()
  })

  const more = async () => {
    const ui = await start()
    await until(ui, "the focus", (t) => findNode(t, "frame")?.focused === true)
    await ui.remote("select"); await ui.remote("up")
    await until(ui, "settings", (t) => !!findNode(t, "more"))
    await ui.press("more")
    await until(ui, "the focus on what is chosen", (t) => findNode(t, "speed-Slow")?.focused === true)
    return ui
  }

  test("a page opens with the focus where it is wanted", async () => {
    const ui = await more()
    await expect(ui.focus("off")).rejects.toThrow("cannot have the focus")
    await shot(ui, "more")
    await clean(ui)
    await ui.close()
  })

  test.skipIf(!app)("Return goes on to the next input, and from the last one back to the page", async () => {
    const ui = (await more()) as Driver & NativeDriver
    await ui.keys("name", "Ann\r")
    await until(ui, "the keyboard for the next one", (t) => findNode(t, "typing")?.text === "Typing: city")
    await ui.keys("city", "Oslo\r")
    await until(ui, "the end of typing", (t) => findNode(t, "typing")?.text === "Typing: nothing")
    expect(await says(ui, "sent")).toBe("Ann in Oslo")
    await ui.close()
  })

  test.skipIf(!app)("what the focus and scrolling look like", async () => {
    const ui = (await more()) as Driver & NativeDriver
    const size = async (id: string) => (await ui.look(id)).drawn!.map(Math.round)
    expect(await size("speed-Slow")).toEqual([1168, 75]) // 8 wider, in proportion higher, and swollen by 4 above and below
    await ui.focus("speed-Medium")
    expect(await size("speed-Slow")).toEqual([1160, 66])
    expect((await ui.look("off")).dimmed).toBe(false)
    expect([(await ui.look("name")).submit, (await ui.look("city")).submit]).toEqual(["next", "go"])
    expect((await ui.look("more-rows")).edges).toEqual([1, 0])
    await ui.scroll("more-rows", 300)
    expect((await ui.look("more-rows")).edges).toEqual([0, 0])
    await ui.scroll("more-rows", 5000)
    expect((await ui.look("more-rows")).edges).toEqual([0, 1])
    await ui.close()
  })
})

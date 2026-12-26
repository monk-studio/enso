// The drawer, pages without a bar, the cursor, glass buttons, links, sharing, iCloud and text size: `pnpm test` in memory, `pnpm test:ios` in a simulator
import { mkdtempSync } from "node:fs"
import { tmpdir } from "node:os"
import { join } from "node:path"
import { expect, test, describe } from "vitest"
import { type Driver, findNode, idsWith, lint, memoryDriver, until } from "@monk-studio/enso/testing"
import { appDriver, type NativeDriver } from "@monk-studio/enso/testing-native"
import { computer } from "@monk-studio/enso/testing-system"
import { drawerDemo } from "./drawer"

const phone = process.env.SIMULATOR, app = phone && process.env.APP, pad = process.env.DEVICE === "iPad"
const start = async (size = { width: 402, height: 874 }) => {
  const pc = computer()
  const ui: Driver & Partial<NativeDriver> = app ? await appDriver(app, { DEMO: "drawer", STORE: mkdtempSync(join(tmpdir(), "enso-")) }) : await memoryDriver([drawerDemo], pc.layer, size)
  return { ui, pc, open: async (url: string) => (ui.open ? ui.open(url) : pc.shell.follow(url)) }
}
const shot = (ui: Partial<NativeDriver>, name: string) => ui.shot?.(join(import.meta.dirname, `build/${process.env.SHOTS ?? "drawer"}-${name}.png`))
const height = async (ui: Driver) => findNode(await ui.tree(), "drawer")?.value
const clean = async (ui: Driver & Partial<NativeDriver>) => { expect(lint(await ui.tree())).toEqual([]); expect(ui.logs ?? []).toEqual([]) }

describe.skipIf(process.env.APP && !phone)("a drawer", () => {
  test.skipIf(pad)("rests low, comes up with a page, and leaves what is behind it within reach", async () => {
    const { ui } = await start()
    await until(ui, "the drawer", (t) => !!findNode(t, "find"))
    expect(await height(ui)).toBe(150)
    await shot(ui, "low")
    await ui.press("sea")
    await until(ui, "a touch", (t) => findNode(t, "status")!.text!.startsWith("touched 1"))
    await ui.lift("drawer", "medium")
    await ui.press("harbour-Hakodate")
    await until(ui, "its page", (t) => !!findNode(t, "name-1"))
    expect(await height(ui)).toBe("medium")
    await shot(ui, "page")
    await ui.press("here") // still within reach at this height
    await ui.press("next-1")
    await until(ui, "the next", (t) => findNode(t, "name-2")?.text === "Aomori")
    await ui.back() // with a swipe: there is no bar with a button
    await until(ui, "back", (t) => !findNode(t, "name-2") && !!findNode(t, "name-1"))
    await ui.press("back-1")
    await until(ui, "the list", (t) => !findNode(t, "name-1") && !!findNode(t, "harbour-Otaru"))
    await clean(ui)
    await ui.close()
  }, 60_000)

  test.skipIf(pad)("typing sends it all the way up, and dragging it down takes the cursor away", async () => {
    const { ui } = await start()
    await until(ui, "the drawer", (t) => !!findNode(t, "find"))
    await ui.type("find", "ha")
    await until(ui, "what fits", (t) => idsWith(t, "harbour-").length === 2)
    await until(ui, "all the way up", (t) => findNode(t, "drawer")?.value === "large")
    await shot(ui, "typing")
    await expect(ui.press("here")).rejects.toThrow("behind the drawer")
    await ui.lift("drawer", "medium")
    await ui.press("here")
    expect(await ui.items("more")).toEqual(["Clear"])
    await ui.menu("more", "Clear")
    await until(ui, "all of them", (t) => idsWith(t, "harbour-").length > 5)
    await clean(ui)
    await ui.close()
  }, 60_000)

  test("a link opens its page, and the page can be shared", async () => {
    const { ui, pc, open } = await start()
    await until(ui, "the screen", (t) => !!findNode(t, "find"))
    await open("https://example.com/Hagi")
    await until(ui, "its page", (t) => findNode(t, "name-1")?.text === "Hagi")
    await ui.press("share-1")
    expect(await ui.items("go-1")).toEqual(["By ship"])
    await ui.menu("go-1", "By ship")
    if (!app) {
      expect(pc.shell.shared).toEqual(["https://example.com/Hagi"])
      expect(pc.shell.opened).toEqual(["https://example.com/ship/Hagi"])
      expect(pc.defaults.get("seen")).toEqual(["Hagi"])
    }
    await clean(ui)
    await ui.close()
  }, 60_000)

  test("with room for it, a card at the side", async () => {
    if (app && !pad) return
    const { ui } = await start({ width: 834, height: 1210 })
    await until(ui, "the card", (t) => !!findNode(t, "card") && !!findNode(t, "harbour-Otaru"))
    expect(findNode(await ui.tree(), "drawer")).toBeUndefined()
    await ui.press("harbour-Otaru")
    await until(ui, "its page", (t) => !!findNode(t, "name-1"))
    await shot(ui, "card")
    await clean(ui)
    await ui.close()
  }, 60_000)

  test.skipIf(app)("the text size and iCloud reach the app", async () => {
    const pc = computer(), ui = await memoryDriver([drawerDemo], pc.layer, { width: 402, height: 874 })
    const status = async () => findNode(await ui.tree(), "status")!.text
    expect(await status()).toBe("touched 0, wind unknown, text 100%")
    await ui.rescale(1.35)
    pc.cloud.arrive("wind", "north", true)
    await until(ui, "both", (t) => findNode(t, "status")!.text === "touched 0, wind first: \"north\", text 135%")
    await ui.close()
  })
})

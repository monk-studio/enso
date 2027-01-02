// What iOS adds: `pnpm test` runs it in memory, `pnpm test:ios` in a simulator
import { join } from "node:path"
import { Layer } from "effect"
import { describe, expect, test } from "vitest"
import { dragOnto, type Driver, findNode, flatten, idsWith, lint, memoryDriver, until } from "@monk-studio/enso/testing"
import { appDriver, type NativeDriver } from "@monk-studio/enso/testing-native"
import { phoneDemo } from "./phone"

const phone = process.env.SIMULATOR, app = phone && process.env.APP
const sizes = { phone: { width: 402, height: 874 }, pad: { width: 834, height: 1210 } }
const start = async (kind: keyof typeof sizes = "phone"): Promise<Driver & Partial<NativeDriver>> => (app ? appDriver(app, { DEMO: "phone" }) : memoryDriver([phoneDemo()], Layer.empty, sizes[kind]))
const shot = (ui: Partial<NativeDriver>, name: string) => ui.shot?.(join(import.meta.dirname, `build/${process.env.SHOTS ?? "phone"}-${name}.png`))
const title = async (ui: Driver) => (await ui.tree()).text
const clean = async (ui: Driver & Partial<NativeDriver>) => { expect(lint(await ui.tree())).toEqual([]); expect(ui.logs ?? []).toEqual([]) }

// There is nothing here for a Mac
describe.skipIf(process.env.APP && !phone)("an iPhone or iPad", () => {
  test("pages: forward, back by hand, and straight to the first one", async () => {
    const ui = await start()
    await until(ui, "the list", (t) => !!findNode(t, "place-0"))
    expect(await title(ui)).toBe("Places")
    await shot(ui, "list")
    await ui.press("place-0")
    await until(ui, "the first page", (t) => t.text === "Place 1")
    await ui.press("next-1")
    await until(ui, "the second", (t) => t.text === "Place 2")
    expect(findNode(await ui.tree(), "next-1")).toBeUndefined()
    await ui.press("next-2")
    await until(ui, "the third", (t) => t.text === "Place 3")
    await shot(ui, "page")
    await clean(ui)
    await ui.back()
    await until(ui, "the second again", (t) => t.text === "Place 2" && !!findNode(t, "next-2"))
    await ui.press("star-2")
    // Another tab keeps what the first one shows
    await ui.press("plan")
    await until(ui, "the other tab", (t) => t.text === "Plan")
    await ui.press("places")
    await until(ui, "where it was", (t) => t.text === "Place 2")
    await ui.press("places")
    await until(ui, "the first page of all", (t) => t.text === "Places")
    await expect(ui.back()).rejects.toThrow("back is disabled")
    await ui.close()
  })

  test("a long list exists only where it is looked at; rows pull, swipe and have menus", async () => {
    const ui = await start()
    await until(ui, "the list", (t) => !!findNode(t, "place-0"))
    await ui.scroll("places-list", 300_000)
    const tree = await until(ui, "far down", (t) => !!findNode(t, "place-5360"))
    expect(idsWith(tree, "place-").length).toBeLessThan(30)
    await ui.scroll("places-list", 0)
    await ui.swipe("place-1", "Remove")
    await until(ui, "one less", (t) => !findNode(t, "place-1") && !!findNode(t, "place-2"))
    expect(await ui.items("place-2")).toEqual(["Play", "-", "Remove"])
    await ui.menu("place-2", "Remove")
    await until(ui, "the question", (t) => t.children.some((n) => n.type === "alert"))
    await expect(ui.press("place-3")).rejects.toThrow("behind a dialog")
    await shot(ui, "question")
    await ui.press("keep")
    await until(ui, "still there", (t) => !t.children.some((n) => n.type === "alert") && !!findNode(t, "place-2"))
    await ui.menu("place-2", "Remove")
    await until(ui, "the question again", (t) => t.children.some((n) => n.type === "alert"))
    await ui.press("remove")
    await until(ui, "gone", (t) => !findNode(t, "place-2") && !!findNode(t, "place-3"))
    await ui.refresh("places-list")
    await clean(ui)
    await ui.close()
  })

  test("the mini player, and what covers the screen", async () => {
    const ui = await start()
    await until(ui, "the list", (t) => !!findNode(t, "place-0"))
    expect(findNode(await ui.tree(), "mini")).toBeUndefined()
    await ui.menu("place-0", "Play")
    await until(ui, "the mini player", (t) => findNode(t, "playing")?.text === "Place 1")
    await shot(ui, "mini")
    await ui.press("mini-player")
    await until(ui, "the player", (t) => t.children.some((n) => n.type === "tall"))
    await expect(ui.press("place-0")).rejects.toThrow("behind")
    await ui.scrub("seek", 90)
    await ui.release()
    await until(ui, "the new position", (t) => findNode(t, "time")?.text === "90 s")
    await shot(ui, "player")
    await clean(ui)
    await ui.dismiss()
    await until(ui, "no player", (t) => !t.children.some((n) => n.type === "tall"))
    await ui.press("about")
    await until(ui, "the sheet", (t) => t.children.some((n) => n.type === "sheet"))
    await expect(ui.press("loud")).rejects.toThrow("disabled")
    await ui.press("starred")
    await until(ui, "the star", (t) => findNode(t, "starred")?.value === true)
    await ui.press("loud")
    await until(ui, "the other switch works now", (t) => findNode(t, "loud")?.value === true)
    await shot(ui, "sheet")
    await clean(ui)
    await ui.dismiss()
    await ui.press("stop")
    await until(ui, "no mini player", (t) => !findNode(t, "mini"))
    await ui.close()
  })

  test("tabs open on the one that is selected, first or not, and say nothing by themselves", async () => {
    const ui = await start()
    const open = async (shown: string, hidden: string) => {
      await ui.press("settings")
      const tree = await until(ui, shown, (t) => !!findNode(t, `${shown}-text`))
      expect(findNode(tree, `${hidden}-text`)).toBeUndefined()
      await clean(ui)
    }
    const close = async () => { await ui.dismiss(); await until(ui, "no settings", (t) => !findNode(t, "settings-sheet")) }
    await until(ui, "the list", (t) => !!findNode(t, "place-0"))
    await open("sound", "general")
    await close()
    await open("sound", "general")
    await ui.press("general")
    await until(ui, "the other one", (t) => !!findNode(t, "general-text") && !findNode(t, "sound-text"))
    await close()
    await open("general", "sound")
    await close()
    await ui.close()
  })

  test("a sheet that JS closes while the keyboard is up goes away with it", async () => {
    const ui: Driver & Partial<NativeDriver> = app ? await appDriver(app, { DEMO: "phone", ANIMATE: "1" }) : await start()
    await until(ui, "the list", (t) => !!findNode(t, "place-0"))
    for (let i = 0; i < 5; i++) {
      await ui.press("about")
      await until(ui, "the sheet", (t) => !!findNode(t, "note"))
      await ui.type("note", `note ${i}`)
      if (app) await new Promise((r) => setTimeout(r, 600)) // the keyboard comes up
      await ui.press("note-done")
      await until(ui, "closed", (t) => !findNode(t, "note"))
      if (app) await new Promise((r) => setTimeout(r, 600))
    }
    const tree = await ui.tree()
    expect(tree.children.some((n) => n.type === "sheet")).toBe(false)
    expect(findNode(tree, "place-0")).toBeDefined()
    await clean(ui)
    await ui.close()
  })

  test("rows are picked up by the handle and land where they are let go", async () => {
    const ui = await start()
    await ui.press("plan")
    const order = async () => flatten(await ui.tree()).filter((n) => n.id?.startsWith("stop-")).toSorted((a, b) => (a.frame && b.frame ? a.frame[1] - b.frame[1] : 0)).map((n) => n.text!.slice(5))
    await until(ui, "the plan", (t) => !!findNode(t, "grip-3"))
    await expect(ui.press("save")).rejects.toThrow("disabled")
    await dragOnto(ui, "grip-3", "grip-0")
    expect((await order()).slice(0, 5)).toEqual(["4", "1", "2", "3", "5"])
    await ui.grab("grip-0")
    await ui.escape()
    await shot(ui, "plan")
    await ui.press("save")
    await until(ui, "nothing left to save", (t) => findNode(t, "save")?.enabled === false)
    await clean(ui)
    await ui.close()
  })

  test.skipIf(app && process.env.DEVICE !== "iPad")("with room for a sidebar, each tab under a heading shows a page of its own", async () => {
    const ui = await start("pad")
    await until(ui, "the list", (t) => !!findNode(t, "place-0"))
    for (const name of ["visited", "wishes", "plan", "visited"]) {
      await ui.press(name)
      const tree = await until(ui, name, (t) => t.text!.toLowerCase() === name)
      expect(flatten(tree).filter((n) => n.id?.startsWith("about-")).map((n) => n.id)).toEqual(name === "plan" ? [] : [`about-${name}`])
    }
    await shot(ui, "sidebar")
    await clean(ui)
    await ui.press("places")
    await until(ui, "the places again", (t) => t.text === "Places")
    await ui.close()
  })
})

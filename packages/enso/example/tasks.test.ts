// The same scenario everywhere: `pnpm test` runs it in memory, `pnpm test:mac` and `pnpm test:ios` on the real app, `pnpm test:web` in a browser
import { mkdtempSync, readdirSync, readFileSync, rmSync } from "node:fs"
import { tmpdir } from "node:os"
import { join } from "node:path"
import { Effect, Layer } from "effect"
import { afterAll, expect, test } from "vitest"
import { type Driver, findNode, idsWith, lint, memoryDriver, textOf, until } from "@monk-studio/enso/testing"
import { appDriver, nativeDriver } from "@monk-studio/enso/testing-native"
import { App, Storage } from "./app"
import { openBrowser, type WebDriver } from "./browser"

const app = process.env.APP, web = process.env.WEB, browser = web ? await openBrowser(web) : undefined, store = mkdtempSync(join(tmpdir(), "tasks-"))
let memory: string | null = null
afterAll(async () => { rmSync(store, { recursive: true, force: true }); await browser?.close() })
const start = (): Promise<Driver | WebDriver> => (browser ? browser.open("tasks.html") : app ? appDriver(app, { STORE: store }) : memoryDriver([App], Layer.succeed(Storage, {
  platform: "Memory",
  load: Effect.sync(() => memory),
  save: (data) => Effect.sync(() => { memory = data }),
})))
const saved = async (ui: Driver | WebDriver) => ("page" in ui ? await ui.page.evaluate(() => localStorage.getItem("tasks")) : app ? readdirSync(store).includes("tasks") && readFileSync(join(store, "tasks"), "utf8") : memory) || ""
const long = "A very long task, to check that text wraps properly instead of being cut off or pushing the window wider"

test("adding, completing, filtering, deleting, and what is left the next time", async () => {
  const ui = await start()
  const shows = (what: string) => until(ui, what, (t) => textOf(t).includes(what))
  const add = async (title: string) => { await ui.type("draft", title); await ui.press("add"); await shows(title) }
  await shows("No tasks yet")
  expect(findNode(await ui.tree(), "add")!.enabled).toBe(false)
  await ui.type("draft", "Buy milk")
  await until(ui, "the button to work", (t) => findNode(t, "add")!.enabled === true)
  await ui.press("add")
  await shows("1 left")
  expect(findNode(await ui.tree(), "draft")!.text ?? "").toBe("")
  await add(long)
  await add("Write report")
  await ui.press("done-1")
  await shows("2 left")
  await ui.press("filter")
  await until(ui, "only the open ones", (t) => !textOf(t).includes("Buy milk"))
  await ui.press("filter")
  expect(idsWith(await shows("Buy milk"), "done-")).toEqual(["done-1", "done-2", "done-3"])
  await shows("Saved")
  await expect.poll(() => saved(ui), { timeout: 8000 }).toContain("Write report")
  const clock = async () => findNode(await ui.tree(), "clock")!.text, before = await clock()
  await until(ui, "the clock to go on", (t) => findNode(t, "clock")!.text !== before)
  await ui.press("delete-3")
  await until(ui, "the task to be gone", (t) => !textOf(t).includes("Write report"))
  await expect.poll(() => saved(ui), { timeout: 8000 }).not.toContain("Write report")
  expect(lint(await ui.tree())).toEqual([])
  await ui.close()

  const again = await start()
  expect(idsWith(await until(again, "1 left", (t) => textOf(t).includes("1 left")), "done-")).toEqual(["done-1", "done-2"])
  await again.close()
})

test.runIf(app && !process.env.SIMULATOR)("a real keyboard and a narrow window", async () => {
  const ui = await nativeDriver(app!)
  await ui.keys("draft", `${long}\r`)
  await until(ui, "Return to add the task", (t) => textOf(t).includes("1 left"))
  await ui.shot(join(import.meta.dirname, "build/mac.png"))
  await ui.resize(340, 360)
  expect(lint(await ui.tree())).toEqual([])
  await ui.shot(join(import.meta.dirname, "build/mac-narrow.png"))
  expect(ui.logs).toEqual([])
  await ui.close()
})

// What only a real browser can tell; `pnpm test:web` runs it, and tasks.test.ts in the browser too
import { join } from "node:path"
import { afterAll, beforeAll, describe, expect, test } from "vitest"
import { findNode, lint, textOf, until } from "@monk-studio/enso/testing"
import { openBrowser } from "./browser"

const web = process.env.WEB

describe.runIf(web)("in a browser", () => {
  let browser: Awaited<ReturnType<typeof openBrowser>>
  beforeAll(async () => { browser = await openBrowser(web!) })
  afterAll(() => browser.close())
  const controls = async () => {
    const ui = await browser.open("controls.html")
    await until(ui, "the controls", (t) => findNode(t, "heard") !== undefined)
    return { ...ui, heard: (what: string) => until(ui, what, (t) => findNode(t, "heard")!.text!.includes(what)) }
  }

  test("every control takes every property", async () => {
    const ui = await controls()
    expect(lint(await ui.tree())).toEqual([])
    expect(ui.logs).toEqual([])
    await ui.close()
  })

  test("a password is hidden while it is typed, and the app gets it", async () => {
    const ui = await controls(), secret = ui.page.locator("#secret")
    await secret.click()
    await ui.page.keyboard.type("hunter2")
    await ui.heard("a password of 7")
    // What the browser draws for each letter; a plain input has "none"
    expect(await secret.evaluate((el) => getComputedStyle(el).getPropertyValue("-webkit-text-security"))).toBe("disc")
    expect(textOf(await ui.tree())).not.toContain("hunter2")
    await ui.page.screenshot({ path: join(import.meta.dirname, "build/web-controls.png") })
    await ui.press("clear")
    await ui.heard("a password of 0")
    await ui.close()
  })

  test("a password input looks like any other", async () => {
    const ui = await controls()
    const style = (id: string) => ui.page.locator(`#${id}`).evaluate((el) => {
      const { font, padding, border, borderRadius, backgroundColor, color, height } = getComputedStyle(el)
      return { font, padding, border, borderRadius, backgroundColor, color, height }
    })
    expect(await style("secret")).toEqual(await style("name"))
    await ui.close()
  })

  test("typing, Return and the cursor", async () => {
    const ui = await controls()
    await ui.heard("the cursor is in name")
    await ui.page.keyboard.type("Ada")
    await ui.page.keyboard.press("Enter")
    await ui.heard("Ada, a password of 0, sent 1 times")
    await ui.page.keyboard.press("Tab")
    await ui.heard("the cursor is in secret")
    expect(ui.logs).toEqual([])
    await ui.close()
  })

  test("a color goes away again", async () => {
    const ui = await controls(), background = () => ui.page.locator("#row").evaluate((el) => getComputedStyle(el).backgroundColor)
    const before = await background()
    await ui.press("flip")
    await expect.poll(background).not.toBe(before)
    await ui.press("flip")
    await expect.poll(background).toBe(before)
    await ui.close()
  })

  test("the task list in a narrow window", async () => {
    const ui = await browser.open("tasks.html")
    await ui.resize(340, 360)
    await ui.page.locator("#draft").click()
    await ui.page.keyboard.type("A very long task, to check that text wraps properly instead of being cut off or pushing the window wider\n")
    await until(ui, "Return to add the task", (t) => textOf(t).includes("1 left"))
    expect(lint(await ui.tree())).toEqual([])
    await ui.page.screenshot({ path: join(import.meta.dirname, "build/web-narrow.png") })
    expect(ui.logs).toEqual([])
    await ui.close()
  })
})

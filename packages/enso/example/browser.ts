// Operates a page in the Chrome of this computer, without a window and with a profile of its own. Only for the tests here

import { existsSync } from "node:fs"
import { join } from "node:path"
import { chromium, type Page } from "playwright-core"
import type { Driver, Node } from "@monk-studio/enso/testing"

export interface WebDriver extends Pick<Driver, "tree" | "press" | "type" | "resize" | "close"> {
  readonly page: Page
  /** Warnings, errors, and exceptions nobody caught */
  readonly logs: string[]
}

/** Runs in the page: what is on screen, in the same words as on the other platforms */
const look = (): Node => {
  const kind = (el: HTMLElement) => {
    if (el instanceof HTMLInputElement) return { checkbox: "toggle", password: "password" }[el.type] ?? "input"
    if (el instanceof HTMLButtonElement) return "button"
    if (el instanceof HTMLSpanElement) return "text"
    const { overflowY, flexDirection } = getComputedStyle(el)
    return overflowY === "auto" ? "scroll" : flexDirection
  }
  const read = (el: HTMLElement): Node => {
    const type = kind(el), { x, y, width, height } = el.getBoundingClientRect(), opacity = Number(getComputedStyle(el).opacity)
    return {
      type, id: el.id || undefined, label: el.ariaLabel ?? undefined,
      text: type === "text" || type === "button" ? el.textContent : type === "toggle" ? el.ariaLabel ?? "" : type === "input" ? (el as HTMLInputElement).value : undefined,
      value: type === "toggle" ? (el as HTMLInputElement).checked : undefined,
      enabled: el instanceof HTMLButtonElement ? !el.disabled : undefined,
      pressable: el.onclick ? true : undefined,
      opacity: opacity < 1 ? opacity : undefined,
      cut: type === "text" && (el.scrollWidth > el.clientWidth + 1 || el.scrollHeight > el.clientHeight + 1) ? true : undefined,
      frame: [x, y, width, height],
      children: [...el.children].map((child) => read(child as HTMLElement)),
    }
  }
  return { type: "window", text: document.title, children: [...document.querySelector("#app")!.children].map((child) => read(child as HTMLElement)) }
}

/** built: the folder of pages. What they store stays until the browser closes, as if it were one person's */
export const openBrowser = async (built: string) => {
  // Its first start on a computer that has just been set up, such as GitHub's, can take more than ten seconds
  const chrome = await chromium.launch({ channel: "chrome", timeout: Number(process.env.TEST_TIMEOUT ?? 60_000) })
  const context = await chrome.newContext({ viewport: { width: 880, height: 700 } })
  context.setDefaultTimeout(8000)
  // There is no server: the page gets its files from here, and nothing else
  await context.route("**/*", (route) => {
    const path = join(built, new URL(route.request().url()).pathname)
    return existsSync(path) ? route.fulfill({ path }) : route.fulfill({ status: 404 })
  })
  return {
    close: () => chrome.close(),
    open: async (name: string): Promise<WebDriver> => {
      const page = await context.newPage(), logs: string[] = []
      page.on("console", (said) => { if (said.type() === "error" || said.type() === "warning") logs.push(said.text()) })
      page.on("pageerror", (error) => logs.push(String(error)))
      await page.goto(`http://localhost/${name}`)
      if (logs.length) throw new Error(`${name} did not start: ${logs.join("\n")}`)
      const at = (id: string) => page.locator(`[id="${id}"]`)
      return {
        page, logs,
        tree: () => page.evaluate(look),
        press: (id) => at(id).click(),
        type: (id, text) => at(id).fill(text),
        resize: (width, height) => page.setViewportSize({ width, height }),
        close: () => page.close(),
      }
    },
  }
}

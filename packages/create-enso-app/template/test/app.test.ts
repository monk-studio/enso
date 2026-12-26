// Every test runs on both: `pnpm test` in memory, within milliseconds; `pnpm test:mac` and `pnpm test:ios` on the real app
import { Layer } from "effect"
import { expect, test } from "vitest"
import { type Driver, findNode, lint, memoryDriver, until } from "@monk-studio/enso/testing"
import { appDriver } from "@monk-studio/enso/testing-native"
import { App } from "../app/app"

const app = process.env.APP
const start = (): Promise<Driver> => (app ? appDriver(app) : memoryDriver([App], Layer.empty))

test("the button counts", async () => {
  const ui = await start()
  await until(ui, "the count", (t) => findNode(t, "count")?.text === "Count: 0")
  await ui.press("add")
  await ui.press("add")
  await until(ui, "two more", (t) => findNode(t, "count")?.text === "Count: 2")
  expect(lint(await ui.tree())).toEqual([]) // nothing clipped, overlapping, or without a name for screen readers
  await ui.close()
})

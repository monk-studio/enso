// Services with nothing to say answer null, in memory as on the real app: `pnpm test`, `pnpm test:mac` and `pnpm test:ios`
import { expect, test } from "vitest"
import { findNode, memoryDriver, until } from "@monk-studio/enso/testing"
import { appDriver } from "@monk-studio/enso/testing-native"
import { computer } from "@monk-studio/enso/testing-system"
import { systemDemo } from "./system"

const app = process.env.APP

// iOS sometimes starts an app long before anybody opens it. Then JS waits for the window
test.each(app ? ["0", "1"] : ["0"])("what is not there is null, and the app's own function answers (started unopened: %s)", async (UNOPENED) => {
  const ui = app ? await appDriver(app, { DEMO: "system", UNOPENED }) : await memoryDriver([systemDemo("OWN")], computer().layer)
  const tree = await until(ui, "the answers", (t) => !!findNode(t, "something"))
  for (const name of ["storage", "secrets", "defaults", "cloud", "bundled"]) expect(findNode(tree, name)!.text).toBe(`${name}: null`)
  expect(findNode(tree, "something")!.text).toBe('something: "kept"')
  expect(findNode(tree, "own")!.text).toBe("OWN")
  await ui.close()
}, 30_000)

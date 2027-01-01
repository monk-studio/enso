// Services with nothing to say answer null, in memory as on the real app: `pnpm test`, `pnpm test:mac` and `pnpm test:ios`
import { createServer } from "node:http"
import type { AddressInfo } from "node:net"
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
  if ("ask" in ui) expect(await ui.ask("toldOnMain")).toEqual([true]) // although JS called it while it started, on a thread of its own
  await ui.close()
})

// Only the real apps do this: the keys to a server can then stay in Swift
test.skipIf(!app)("requests get the headers their address is dressed with, and their own win", async () => {
  const server = createServer(({ headers }, answer) => answer.end([headers["x-key"], headers["x-both"]].join(" ")))
  await new Promise<void>((ready) => server.listen(0, "127.0.0.1", ready))
  const ui = await appDriver(app!, { DEMO: "system", ECHO: `http://127.0.0.1:${(server.address() as AddressInfo).port}/` })
  expect(findNode(await until(ui, "the answer", (t) => !!findNode(t, "sent")?.text), "sent")!.text).toBe("dressed own")
  await ui.close()
  server.close()
})

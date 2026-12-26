// Creates an app the way a person would and puts it to use: its own checks and tests, on the web, the Mac and the iPhone. macOS only.
// Xcode has to build it: Apple's own library reads project files that Xcode then refuses
import { spawn } from "node:child_process"
import { mkdtempSync, readFileSync, rmSync } from "node:fs"
import { tmpdir } from "node:os"
import { join } from "node:path"
import { text } from "node:stream/consumers"
import { afterAll, beforeAll, expect, test } from "vitest"

const name = "千年 App", root = mkdtempSync(join(tmpdir(), "create-enso-app-")), app = join(root, "new-app")
const fine = { code: 0, said: expect.any(String) }
const run = async (command: string, args: string[], cwd = app, env = process.env) => {
  const child = spawn(command, args, { cwd, env, stdio: ["ignore", "pipe", "pipe"] })
  const ended = new Promise<number | null>((done) => child.once("close", done))
  const [out, err] = await Promise.all([text(child.stdout), text(child.stderr)])
  return { code: await ended, said: (out + err).slice(-6000) }
}
beforeAll(async () => {
  const { code, said } = await run(process.execPath, [join(import.meta.dirname, "../index.js"), app, "--name", name, "--id", "dev.enso.new-app", "--enso", `file:${join(import.meta.dirname, "../../enso")}`], root)
  if (code !== 0) throw new Error(said)
}, 120_000)
afterAll(() => rmSync(root, { recursive: true, force: true }))

test.concurrent.each(["check", "lint", "test", "build"])("pnpm %s", async (script) => {
  expect(await run("pnpm", [script])).toEqual(fine)
}, 60_000)

test.concurrent("pnpm test:mac: the real Mac app passes the same tests", async () => {
  expect(await run("pnpm", ["test:mac"])).toEqual({ code: 0, said: expect.stringMatching(/Tests\s+1 passed/) })
}, 180_000)

test.concurrent("the iPhone app builds, from an Xcode that was opened from the Dock", async () => {
  const { HOME, USER, SHELL, TMPDIR } = process.env, out = join(app, "build/ios")
  const built = await run("xcodebuild", ["-quiet", "-project", `${name}.xcodeproj`, "-scheme", name, "-configuration", "Debug", "-destination", "generic/platform=iOS Simulator", `SYMROOT=${out}`, `OBJROOT=${out}/parts`, "build"],
    app, { HOME, USER, SHELL, TMPDIR, PATH: "/usr/bin:/bin:/usr/sbin:/sbin" })
  expect(built).toEqual(fine)
  expect(readFileSync(join(out, "Debug-iphonesimulator", `${name}.app`, "app.js"), "utf8")).toContain(name)
}, 180_000)

// Creates an app the way a person would, from the packages that npm would get, and puts it to use: its own checks and tests, on the web, the Mac and
// the iPhone. macOS only.
// Xcode has to build it: Apple's own library reads project files that Xcode then refuses
import { spawn } from "node:child_process"
import { mkdtempSync, readdirSync, readFileSync, rmSync, writeFileSync } from "node:fs"
import { tmpdir } from "node:os"
import { join } from "node:path"
import { text } from "node:stream/consumers"
import { afterAll, beforeAll, expect, test } from "vitest"

const name = "千年 App", root = mkdtempSync(join(tmpdir(), "create-enso-app-")), app = join(root, "new-app")
const minutes = (n: number) => n * 60_000 * (process.env.CI ? 4 : 1) // GitHub's Macs are small; TEST_AT_ONCE=1 helps there too
const fine = { code: 0, said: expect.any(String) }
const run = async (command: string, args: string[], cwd = app, env = process.env) => {
  const child = spawn(command, args, { cwd, env: { ...env, NO_COLOR: "1" }, stdio: ["ignore", "pipe", "pipe"] })
  const ended = new Promise<number | null>((done) => child.once("close", done))
  const [out, err] = await Promise.all([text(child.stdout), text(child.stderr)])
  return { code: await ended, said: (out + err).slice(-6000) }
}
const must = async (...args: Parameters<typeof run>) => {
  const { code, said } = await run(...args)
  if (code !== 0) throw new Error(said)
}
const packed = async (folder: string) => {
  const to = join(root, folder)
  await must("pnpm", ["pack", "--pack-destination", to], join(import.meta.dirname, "../..", folder))
  return join(to, readdirSync(to).find((file) => file.endsWith(".tgz"))!)
}
beforeAll(async () => {
  const [enso, create] = await Promise.all([packed("enso"), packed("create-enso-app")])
  await must("tar", ["-xzf", create, "-C", root], root)
  await must(process.execPath, [join(root, "package/index.js"), app, "--name", name, "--id", "dev.enso.new-app", "--enso", `file:${enso}`], root)
}, minutes(2))
afterAll(() => rmSync(root, { recursive: true, force: true }), minutes(1))

test.concurrent.each(["check", "lint", "test", "build"])("pnpm %s", async (script) => {
  expect(await run("pnpm", [script])).toEqual(fine)
}, minutes(1))

test.concurrent("Node can load Enso without any tool", async () => {
  expect(await run(process.execPath, ["-e", 'import("@monk-studio/enso/testing-system")'])).toEqual(fine)
}, minutes(1))

test.concurrent("pnpm test:mac: the real Mac app passes the same tests", async () => {
  expect(await run("pnpm", ["test:mac"])).toEqual({ code: 0, said: expect.stringMatching(/Tests\s+1 passed/) })
}, minutes(3))

test.concurrent("pnpm test:ios: so does the real iPhone app", async () => {
  expect(await run("pnpm", ["test:ios"])).toEqual({ code: 0, said: expect.stringMatching(/Tests\s+1 passed/) })
}, minutes(3))

test.concurrent("the iPhone app builds, from an Xcode that was opened from the Dock", async () => {
  const { HOME, USER, SHELL, TMPDIR } = process.env, out = join(app, "build/ios")
  const built = await run("xcodebuild", ["-quiet", "-project", `${name}.xcodeproj`, "-scheme", name, "-configuration", "Debug", "-destination", "generic/platform=iOS Simulator", `SYMROOT=${out}`, `OBJROOT=${out}/parts`, "build"],
    app, { HOME, USER, SHELL, TMPDIR, PATH: "/usr/bin:/bin:/usr/sbin:/sbin" })
  expect(built).toEqual(fine)
  expect(readFileSync(join(out, "Debug-iphonesimulator", `${name}.app`, "app.js"), "utf8")).toContain(name)
}, minutes(3))

// Runs after the ones above, since it changes the app
test("a Mac build after only TypeScript changed is signed again", async () => {
  const source = join(app, "app/app.ts"), bundle = join(app, "build/test/Debug", `${name}.app`)
  expect(await run("pnpm", ["test:mac"])).toEqual(fine) // the first build is always signed; only a later one can go wrong
  writeFileSync(source, readFileSync(source, "utf8").replaceAll("Add one", "One more"))
  await run("pnpm", ["test:mac"]) // its own test may look for the old words; what counts here is the build
  expect(readFileSync(join(bundle, "Contents/Resources/app.js"), "utf8")).toContain("One more")
  expect(await run("codesign", ["--verify", "--strict", bundle])).toEqual(fine)
}, minutes(3))

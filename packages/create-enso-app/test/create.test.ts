// What the command writes. Whether it works as an app is in app.test.ts
import { spawnSync } from "node:child_process"
import { mkdirSync, mkdtempSync, readdirSync, readFileSync, rmSync, statSync, writeFileSync } from "node:fs"
import { tmpdir } from "node:os"
import { join } from "node:path"
import { afterAll, expect, test } from "vitest"

const root = mkdtempSync(join(tmpdir(), "create-enso-app-"))
afterAll(() => rmSync(root, { recursive: true, force: true }))
const create = (...args: string[]) => {
  const { status, stdout, stderr } = spawnSync(process.execPath, [join(import.meta.dirname, "../index.js"), ...args, "--no-install"], { cwd: root, encoding: "utf8" })
  return { status, said: stdout + stderr }
}
const files = (folder: string) => (readdirSync(join(root, folder), { recursive: true }) as string[]).filter((f) => statSync(join(root, folder, f)).isFile())
const read = (...path: string[]) => readFileSync(join(root, ...path), "utf8")
const json = (file: string) => JSON.parse(readFileSync(join(import.meta.dirname, file), "utf8"))

test("the folder's name becomes the other names", () => {
  expect(create("my-app").status).toBe(0)
  expect(files("my-app")).toEqual(expect.arrayContaining([".gitignore", ".oxlintrc.json", "My App.xcodeproj/project.xcproj", "app/app.ts"]))
  expect(JSON.parse(read("my-app/package.json"))).toMatchObject({ name: "my-app", dependencies: { "@monk-studio/enso": `^${json("../package.json").version}` } })
  expect(read("my-app/My App.xcodeproj/project.xcproj")).toContain('"PRODUCT_BUNDLE_IDENTIFIER": "com.example.my-app"')
})

test("names and places can be given, and nothing is left to fill in", () => {
  expect(create("apps/other", "--name", "千年 App", "--id", "dev.enso.other", "--enso", "file:/enso").status).toBe(0)
  const all = files("apps/other"), project = read("apps/other/千年 App.xcodeproj/project.xcproj")
  expect(all.filter((f) => /__[A-Z]+__/.test(f + read("apps/other", f)))).toEqual([])
  expect(project).toContain('"name": "千年 App"')
  expect(project).toContain('"dev.enso.other"')
  expect(JSON.parse(read("apps/other/package.json")).dependencies["@monk-studio/enso"]).toBe("file:/enso")
})

test.each([
  ["no folder", [], "Usage"],
  ["an unknown option", ["x", "--nmae", "X"], "--nmae"],
  ["a folder that cannot name a package", ["My App"], "a-z"],
  ["a name that would break the project file", ["x", "--name", 'A"B'], "letters and digits"],
  ["a name that a shell would run", ["x", "--name", "$(id)"], "letters and digits"],
  ["a bundle ID that is none", ["x", "--id", "app"], "com.example.app"],
])("refuses %s, and writes nothing", (_, args, why) => {
  const before = readdirSync(root), { status, said } = create(...args)
  expect(status).toBe(1)
  expect(said).toContain(why)
  expect(readdirSync(root)).toEqual(before)
})

test("leaves a folder alone that has something in it", () => {
  mkdirSync(join(root, "taken"))
  writeFileSync(join(root, "taken/notes.txt"), "mine")
  expect(create("taken")).toMatchObject({ status: 1, said: expect.stringContaining("already something") })
  expect(files("taken")).toEqual(["notes.txt"])
})

test("has the same version as Enso, since new apps ask for that one", () => {
  expect(json("../package.json").version).toBe(json("../../enso/package.json").version)
})

test("new apps start with the versions Enso itself is tested with", () => {
  const app = json("../template/package.json"), enso = json("../../enso/package.json"), workspace = json("../../../package.json")
  const tested = { ...workspace.devDependencies, ...enso.devDependencies }
  const { "@monk-studio/enso": _, ...used } = { ...app.dependencies, ...app.devDependencies }
  expect(used).toEqual(Object.fromEntries(Object.keys(used).map((name) => [name, tested[name]])))
  expect(app.packageManager).toBe(workspace.packageManager)
})

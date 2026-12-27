import { afterAll, beforeAll, expect, test } from "vitest"
import type { FaultKind, Report } from "@monk-studio/enso/faults"
import { KINDS, read, sameness } from "../src/faults.ts"
import { startServer } from "./server.ts"

let server: Awaited<ReturnType<typeof startServer>>
beforeAll(async () => { server = await startServer("app.one", "app.two") }, 60_000)
afterAll(() => server.stop())

let made = 0, senders = 0
const report = (over: Partial<Report> = {}): Report => ({
  version: 1, id: `id-${++made}`, at: 1_800_000_000_000 + made, run: "run-1", from: "js", kind: "event", name: "TypeError", message: "undefined is not an object",
  stack: [{ name: "press", file: "app.js", line: 34, column: 168_001 }], where: { control: "button", id: "save", property: "onPress" }, count: 1,
  app: { id: "app.one", version: "1.2", build: "34", script: "0a1b2c3d4e5f", binary: "8c1f" }, system: { name: "macOS", version: "27.2.0", model: "Mac16,1" }, ...over,
})
/** Everybody has an address of their own, unless said otherwise */
const send = async (body: unknown, from = `10.0.0.${++senders}`) => {
  const answer = await fetch(`${server.url}/v1/faults`, { method: "POST", headers: { "cf-connecting-ip": from }, body: typeof body === "string" ? body : JSON.stringify(body) })
  return { status: answer.status, body: await answer.json().catch(() => undefined) as any }
}

test("both sides mean the same by a report", async () => {
  const kinds: Record<FaultKind, true> = { start: true, build: true, update: true, event: true, task: true, callback: true, bridge: true, exception: true, crash: true }
  expect(KINDS.toSorted()).toEqual(Object.keys(kinds).toSorted())
  expect(read(report({ id: "x", at: 5 }))).toEqual({
    id: "x", at: 5, origin: "js", kind: "event", name: "TypeError", message: "undefined is not an object", control: "button", control_id: "save", property: "onPress",
    stack: '[{"name":"press","file":"app.js","line":34,"column":168001}]', count: 1, run: "run-1",
    app: "app.one", version: "1.2", build: "34", script: "0a1b2c3d4e5f", binary: "8c1f", system: "macOS", system_version: "27.2.0", model: "Mac16,1",
  })
})

test("takes reports in, and one that arrives twice counts once", async () => {
  const one = report({ message: "twice" }), other = report({ message: "twice", run: "run-2", app: { ...report().app, version: "1.3" } })
  expect(await send({ reports: [one, other] })).toEqual({ status: 200, body: { accepted: 2, refused: 0 } })
  expect((await send({ reports: [one] })).status).toBe(200)
  expect(await server.sql("SELECT id, version FROM faults WHERE message = 'twice' ORDER BY at")).toEqual([{ id: one.id, version: "1.2" }, { id: other.id, version: "1.3" }])
  const [problem] = await server.sql("SELECT * FROM problems WHERE message = 'twice'")
  expect(problem).toMatchObject({ runs: 2, last: other.at, app: "app.one", control_id: "save" })
  expect(problem.versions.split(",").toSorted()).toEqual(["1.2", "1.3"])
}, 30_000)

test("keeps the good ones when some make no sense", async () => {
  const bad = [null, 3, {}, { ...report(), version: 2 }, { ...report(), kind: "other" }, { ...report(), stack: "x" }, { ...report(), app: undefined }, { ...report(), at: "now" }]
  expect(await send({ reports: [...bad, report()] })).toEqual({ status: 200, body: { accepted: 1, refused: bad.length } })
})

test("tells an app what to do: 400 and 413 to forget it, 403 and 429 to try again later", async () => {
  expect((await send("not json")).status).toBe(400)
  expect((await send([1])).status).toBe(400)
  expect((await send({ reports: Array(51).fill(report()) })).status).toBe(400)
  expect((await send({ reports: [report({ message: "x".repeat(600_000) })] })).status).toBe(413)
  const same = await Promise.all(Array.from({ length: 30 }, () => send({ reports: [] }, "10.1.1.1")))
  expect(same.some((a) => a.status === 429)).toBe(true)
  expect((await send({ reports: [] })).status).toBe(200)
})

test("serves many apps and keeps them apart; a new one needs no deploy", async () => {
  const from = (id: string) => ({ reports: [report({ message: "same words", app: { ...report().app, id } })] })
  for (const id of ["app.one", "app.two"]) expect((await send(from(id))).status).toBe(200)
  expect((await send(from("app.three"))).status).toBe(403)
  await server.add("app.three")
  expect((await send(from("app.three"))).status).toBe(200)
  // The same words from three apps are three problems
  expect((await server.sql("SELECT app FROM problems WHERE message = 'same words' ORDER BY app")).map((r) => r.app)).toEqual(["app.one", "app.three", "app.two"])
  expect((await send({ reports: [...from("app.one").reports, ...from("app.two").reports] })).status).toBe(400)
}, 30_000)

test("an app that goes wild has to wait, the others do not", async () => {
  await server.add("app.wild")
  let refused = 0
  for (let wave = 0; wave < 70; wave++) {
    const wild = await Promise.all(Array.from({ length: 20 }, (_, i) => send({ reports: [report({ app: { ...report().app, id: "app.wild" } })] }, `10.2.${wave}.${i}`)))
    refused += wild.filter((a) => a.status === 429).length
  }
  expect(refused).toBeGreaterThan(50)
  expect((await send({ reports: [report()] })).status).toBe(200)
}, 30_000)

test("nothing that arrives can grow without end or control a terminal", () => {
  const huge = read({ ...report(), name: "n".repeat(9999), message: "\x1b[2Jm".repeat(9999), stack: Array(500).fill({ name: "f".repeat(9999), line: -1, extra: "x" }), where: { control: ["x"], id: "i".repeat(9999) } })!
  expect(JSON.stringify(huge).length).toBeLessThan(12_000)
  expect(huge.message).not.toMatch(/\p{Cc}/u)
  expect(huge.control).toBeNull()
  expect(Object.keys(JSON.parse(huge.stack)[0])).toEqual(["name"])
})

test("puts together what has the same cause, and nothing else", async () => {
  const same = async (over: Partial<Report>) => sameness(read(report(over))!)
  const base = await same({})
  // Another version: other line numbers, other minified names
  expect(await same({ run: "other", stack: [{ name: "xQ", file: "app.js", line: 2, column: 1 }], app: { ...report().app, version: "9" } })).toBe(base)
  expect(await same({ message: "row 12 is missing" })).toBe(await same({ message: "row 7 is missing" }))
  for (const over of [{ message: "other" }, { kind: "update" as const }, { where: { control: "button", id: "save", property: "text" } }, { app: { ...report().app, id: "app.two" } }]) expect(await same(over)).not.toBe(base)
  // Crashes all say the same; the app's own functions tell them apart, whatever the system calls around them
  const crash = (own: string, system: string) => same({ from: "native", kind: "crash", name: "SIGTRAP", message: "", where: undefined, stack: [{ name: system, file: "AppKit" }, { name: own, file: "Finer", offset: 4096 }] })
  expect(await crash("a", "x")).toBe(await crash("a", "y"))
  expect(await crash("a", "x")).not.toBe(await crash("b", "x"))
})

test("forgets reports after 90 days", async () => {
  await send({ reports: [report({ message: "old" }), report({ message: "new" })] })
  await server.sql(`UPDATE faults SET received = ${Date.now() - 91 * 86_400_000} WHERE message = 'old'`)
  expect((await fetch(`${server.url}/__scheduled`)).status).toBe(200)
  expect(await server.sql("SELECT message FROM faults WHERE message IN ('old', 'new')")).toEqual([{ message: "new" }])
}, 30_000)

test("has nothing else to offer", async () => {
  expect((await fetch(`${server.url}/v1/faults`)).status).toBe(405)
  expect((await fetch(`${server.url}/`)).status).toBe(404)
})

// From one end to the other: a real app breaks, and what it was arrives here. macOS only.
// The crashes are real, so macOS also makes its own reports of them, in ~/Library/Logs/DiagnosticReports
import { spawn } from "node:child_process"
import { once } from "node:events"
import { existsSync, mkdtempSync, readdirSync } from "node:fs"
import { createServer } from "node:http"
import type { AddressInfo } from "node:net"
import { tmpdir } from "node:os"
import { join } from "node:path"
import { text } from "node:stream/consumers"
import { afterAll, beforeAll, expect, test } from "vitest"
import { startServer } from "./server.ts"

const app = join(import.meta.dirname, "faulty/build/Faulty.app/Contents/MacOS/Faulty")
let server: Awaited<ReturnType<typeof startServer>>, senders = 0
/** Stands between the apps and the server, so that each request comes from somebody else, as it would outside. From one address, the server takes only so many a minute */
const world = createServer((request, answer) => void (async () => {
  const from = await fetch(server.url + request.url, { method: request.method, headers: { "cf-connecting-ip": `10.0.0.${++senders}` }, body: await text(request) })
  answer.writeHead(from.status).end(await from.text())
})())
beforeAll(async () => {
  const built = once(spawn(join(import.meta.dirname, "faulty/build.sh"), { stdio: "inherit" }), "exit")
  server = await startServer("dev.enso.faulty")
  await once(world.listen(0, "127.0.0.1"), "listening")
  if ((await built)[0] !== 0) throw new Error("the faulty app does not build")
}, 180_000)
afterAll(async () => { world.close(); world.closeAllConnections(); await server.stop() })

const newStore = () => mkdtempSync(join(tmpdir(), "faulty-"))
/** One start of the app until it ends by itself. The signal it died of, or its exit code */
const start = async (how: string, store: string, address = `http://127.0.0.1:${(world.address() as AddressInfo).port}`) => {
  // Without this, macOS asks after a crash whether to open the windows again, in a dialog that waits for whoever sits at this Mac
  const child = spawn(app, ["-ApplePersistenceIgnoreState", "YES"], { env: { ...process.env, BREAK: how, STORE: store, ...(address && { SERVER: address }) }, stdio: "ignore", timeout: 20_000 })
  const [code, signal] = await once(child, "exit")
  return { ended: signal ?? code }
}
const waiting = (store: string) => (existsSync(join(store, "faults")) ? readdirSync(join(store, "faults")).filter((f) => f.endsWith(".json") || f.endsWith(".crash")) : [])
const arrived = async () => (await server.sql("SELECT * FROM faults ORDER BY at")).map((r) => ({ ...r, stack: JSON.parse(r.stack) as Array<Record<string, any>> }) as Record<string, any>)

test("mistakes in JS and mistakes in what JS hands to Swift: all of them arrive, and the app goes on", async () => {
  const store = newStore(), { ended } = await start("js", store)
  expect(ended).toBe(0)
  expect(waiting(store)).toEqual([])
  const got = (await arrived()).filter((r) => r.run && !["crash", "start", "exception"].includes(r.kind))
  const short = got.map((r) => [r.origin, r.kind, r.name, r.message, r.control, r.control_id, r.property].map((x) => x ?? "-").join(" | ")).toSorted()
  expect(short).toEqual([
    "js | build | TypeError | in a row | - | - | -",
    "js | callback | TypeError | in a timer | - | - | -",
    "js | event | RangeError | Maximum call stack size exceeded. | button | deep | onPress",
    "js | event | TypeError | in a handler | button | event | onPress",
    "js | task | RangeError | in the background | - | - | -",
    "js | update | TypeError | in a property | text | count | text",
    "native | bridge | NotAControl | insert with something that is no control | - | - | -",
    "native | bridge | NotAControl | set text on something that is no control | - | - | -",
    "native | bridge | UnknownControl | native does not know the control hologram | - | - | -",
    "native | bridge | UnknownProperty | native does not know this property | column | - | glow",
    "native | bridge | WrongType | expected String, got __NSCFNumber | column | - | align",
  ])
  expect(new Set(got.map((r) => r.run)).size).toBe(1)
  const [one] = got.filter((r) => r.kind === "event")
  expect(one).toMatchObject({ app: "dev.enso.faulty", version: "1.2", build: "7", system: "macOS", script: expect.stringMatching(/^[0-9a-f]{12}$/), binary: expect.stringMatching(/^[0-9a-f-]{36}$/) })
  expect(one.system_version).toMatch(/^\d+\.\d+/)
  expect(one.stack[0]).toMatchObject({ file: "app.js", line: expect.any(Number), column: expect.any(Number) })
}, 60_000)

test("every kind of crash: nothing is lost, and the next start sends it", async () => {
  const kinds: Record<string, { died: string; name: string; own?: string }> = {
    cast: { died: "SIGABRT", name: "SIGABRT", own: "breakSwift" },
    memory: { died: "SIGSEGV", name: "SIGSEGV", own: "breakSwift" },
    stack: { died: "SIGSEGV", name: "SIGSEGV", own: "deeper" },
    abort: { died: "SIGABRT", name: "SIGABRT", own: "breakSwift" },
    thread: { died: "SIGTRAP", name: "SIGTRAP" },
    uncaught: { died: "SIGABRT", name: "NSRangeException" },
  }
  await Promise.all(Object.entries(kinds).map(async ([how, { died, name, own }]) => {
    const store = newStore(), first = await start(how, store)
    // It still dies of what it would have died of
    expect([how, first.ended]).toEqual([how, died])
    expect([how, waiting(store).length]).toEqual([how, 1])
    const before = Date.now()
    expect((await start("", store)).ended).toBe(0)
    expect([how, waiting(store)]).toEqual([how, []])
    const reports = (await arrived()).filter((r) => r.kind === "crash" && r.name === name && r.received >= before)
    const mine = reports.find((r) => r.stack.length >= 5 && (!own || r.stack.some((f: any) => f.name?.includes(own))))
    expect([how, mine && "arrived"]).toEqual([how, "arrived"])
    expect(mine!.at).toBeLessThanOrEqual(before)
    expect(mine!.stack.some((f: any) => f.file === "Faulty" && f.offset > 0)).toBe(true)
  }))
  expect((await arrived()).filter((r) => r.kind === "crash")).toHaveLength(Object.keys(kinds).length)
}, 60_000)

test("an exception AppKit catches is reported, and the app goes on", async () => {
  expect((await start("exception", newStore())).ended).toBe(0)
  expect((await arrived()).filter((r) => r.kind === "exception")).toMatchObject([{ name: "NSInvalidArgumentException", message: expect.stringContaining("nobodyKnowsThis") }])
}, 30_000)

test("the app does not even start: the script is broken, or its first Effect fails", async () => {
  await Promise.all(["script", "launch"].map((how) => start(how, newStore())))
  expect((await arrived()).filter((r) => r.kind === "start").map((r) => r.message as string).toSorted()).toEqual(["no services", "while the script loads"])
}, 30_000)

test("offline, or without an address, reports stay on disk; once it can, it sends them", async () => {
  const store = newStore(), before = (await arrived()).length
  await start("js", store, "http://127.0.0.1:9")
  const kept = waiting(store).length
  expect(kept).toBe(11)
  await start("", store, "")
  expect(waiting(store)).toHaveLength(kept)
  expect(await arrived()).toHaveLength(before)
  await start("", store)
  expect(waiting(store)).toEqual([])
  expect(await arrived()).toHaveLength(before + kept)
}, 60_000)

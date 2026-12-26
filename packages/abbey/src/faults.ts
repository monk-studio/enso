// Takes in error reports. What they look like is defined by packages/enso/src/faults.ts; test/abbey.test.ts makes sure both sides agree.
// The answer tells an app what to do with what it sent: 2xx, 400 and 413 mean forget it, anything else means try again later.
import type { Env } from "./worker"

export const KINDS = ["start", "build", "update", "event", "task", "callback", "bridge", "exception", "crash"]
const MOST_BYTES = 512 * 1024, MOST_REPORTS = 50, DAYS = 90

type Fields = Record<string, unknown>
const object = (x: unknown): Fields => (typeof x === "object" && x !== null && !Array.isArray(x) ? (x as Fields) : {})
/** Anyone can send anything here: nothing is stored longer than in a real report, and nothing that would do something to the terminal it is printed in */
const string = (x: unknown, most: number): string | undefined => (typeof x === "string" && x !== "" ? x.slice(0, most).replace(/[\x00-\x1f\x7f-\x9f]+/g, " ") : undefined)
const whole = (x: unknown): number | undefined => (Number.isSafeInteger(x) && (x as number) >= 0 ? (x as number) : undefined)

export interface Row {
  id: string; at: number; origin: string; kind: string; name: string; message: string
  control: string | null; control_id: string | null; property: string | null
  stack: string; count: number; run: string
  app: string; version: string; build: string; script: string | null; binary: string | null
  system: string; system_version: string; model: string | null
}
interface Frame { name?: string; file?: string; line?: number; column?: number; offset?: number }

const frame = (x: unknown): Frame => {
  const { name, file, line, column, offset } = object(x)
  return JSON.parse(JSON.stringify({ name: string(name, 300), file: string(file, 100), line: whole(line), column: whole(column), offset: whole(offset) }))
}
/** Undefined if it is not a report this version understands */
export const read = (x: unknown): Row | undefined => {
  const r = object(x), app = object(r.app), system = object(r.system), where = object(r.where)
  const id = string(r.id, 64), at = whole(r.at), name = string(r.name, 200), run = string(r.run, 64), bundle = string(app.id, 200), os = string(system.name, 50)
  if (r.version !== 1 || !id || at === undefined || !name || !run || !bundle || !os) return
  if ((r.from !== "js" && r.from !== "native") || !KINDS.includes(r.kind as string) || !Array.isArray(r.stack)) return
  return {
    id, at, origin: r.from, kind: r.kind as string, name, message: string(r.message, 600) ?? "",
    control: string(where.control, 100) ?? null, control_id: string(where.id, 200) ?? null, property: string(where.property, 100) ?? null,
    stack: JSON.stringify(r.stack.slice(0, 30).map(frame)), count: whole(r.count) ?? 1, run,
    app: bundle, version: string(app.version, 50) ?? "?", build: string(app.build, 50) ?? "?", script: string(app.script, 64) ?? null, binary: string(app.binary, 64) ?? null,
    system: os, system_version: string(system.version, 300) ?? "?", model: string(system.model, 100) ?? null,
  }
}

/**
 * Reports with the same cause should end up together, also from different versions. So no line numbers and no names of JS functions:
 * those change with every build. Crashes all say much the same, and there it is the app's own functions that tell them apart.
 */
export const sameness = async (row: Row): Promise<string> => {
  const own = row.origin === "native" ? (JSON.parse(row.stack) as Frame[]).filter((f) => f.offset !== undefined).slice(0, 3).map((f) => f.name) : []
  const text = JSON.stringify([row.app, row.kind, row.name, row.message.replace(/\d+/g, "#"), row.control, row.property, own])
  const hash = new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text)))
  return [...hash.slice(0, 6)].map((b) => b.toString(16).padStart(2, "0")).join("")
}

const answer = (status: number, body: object) => Response.json(body, { status })

export const collect = async (request: Request, env: Env): Promise<Response> => {
  // The address is only counted against for a minute, never stored
  const { success } = await env.PER_SENDER.limit({ key: request.headers.get("cf-connecting-ip") ?? "?" })
  if (!success) return answer(429, { error: "too many at once" })
  if (Number(request.headers.get("content-length")) > MOST_BYTES) return answer(413, { error: "too large" })
  const text = await request.text()
  if (text.length > MOST_BYTES) return answer(413, { error: "too large" })
  let sent: unknown
  try { sent = object(JSON.parse(text)).reports } catch { return answer(400, { error: "not JSON" }) }
  if (!Array.isArray(sent) || sent.length > MOST_REPORTS) return answer(400, { error: `expected { reports: [...] } with at most ${MOST_REPORTS}` })

  const rows = sent.map(read).filter((row) => row !== undefined), app = rows[0]?.app
  if (app === undefined) return answer(200, { accepted: 0, refused: sent.length })
  if (rows.some((row) => row.app !== app)) return answer(400, { error: "one app at a time" })
  if (!(await env.PER_APP.limit({ key: app })).success) return answer(429, { error: "too many from this app" })
  // It may be added any moment, so the app keeps its reports and tries again
  if (!(await env.DB.prepare("SELECT 1 FROM apps WHERE id = ?").bind(app).first())) return answer(403, { error: `${app} is not one of the apps here` })
  const received = Date.now()
  await env.DB.batch(await Promise.all(rows.map(async (row) => {
    const all = { ...row, same: await sameness(row), received }
    // One that was sent before, because the answer got lost on the way, changes nothing
    return env.DB.prepare(`INSERT OR IGNORE INTO faults (${Object.keys(all).join(", ")}) VALUES (${Object.keys(all).map(() => "?").join(", ")})`).bind(...Object.values(all))
  })))
  return answer(200, { accepted: rows.length, refused: sent.length - rows.length })
}

export const forget = async (db: D1Database, now = Date.now()) => {
  await db.prepare("DELETE FROM faults WHERE received < ?").bind(now - DAYS * 86_400_000).run()
}

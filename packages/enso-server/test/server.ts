// Runs the real thing on this machine: Cloudflare's own runtime and a real D1 database, in a folder of its own
import { execFile, spawn } from "node:child_process"
import { once } from "node:events"
import { mkdtempSync } from "node:fs"
import { createServer } from "node:net"
import { tmpdir } from "node:os"
import { join } from "node:path"
import { setTimeout as sleep } from "node:timers/promises"
import { promisify } from "node:util"

const root = join(import.meta.dirname, "..")
const env = { ...process.env, CI: "1", WRANGLER_SEND_METRICS: "false", WRANGLER_HIDE_BANNER: "true", PATH: `${root}/node_modules/.bin:${process.env.PATH}` }

const freePort = () => new Promise<number>((resolve) => {
  const server = createServer().listen(0, "127.0.0.1", () => { const { port } = server.address() as { port: number }; server.close(() => resolve(port)) })
})

export const startServer = async (...apps: string[]) => {
  const store = mkdtempSync(join(tmpdir(), "enso-server-")), port = await freePort()
  const d1 = (...args: string[]) => promisify(execFile)("wrangler", ["d1", ...args, "--local", "--persist-to", store], { cwd: root, env })
    .then((done) => done.stdout, (e) => { throw new Error(`${e.message}\n${e.stdout}`) })
  await d1("migrations", "apply", "DB")
  const server = spawn("wrangler", ["dev", "--port", String(port), "--inspector-port", String(await freePort()), "--persist-to", store, "--test-scheduled"], { cwd: root, env, stdio: ["ignore", "pipe", "pipe"] })
  let log = ""
  for (const said of [server.stdout, server.stderr]) said.on("data", (some) => { log += String(some) })
  const url = `http://127.0.0.1:${port}`
  for (let i = 0; ; i++) {
    if (await fetch(url).then(() => true, () => false)) break
    if (i > 200 || server.exitCode !== null) throw new Error(`the server did not start: ${log}`)
    await sleep(100)
  }
  const sql = async (command: string): Promise<Array<Record<string, any>>> => JSON.parse(await d1("execute", "DB", "--json", "--command", command))[0].results
  const add = (app: string) => sql(`INSERT INTO apps (id, name, added) VALUES ('${app}', '${app}', 0)`)
  for (const app of apps) await add(app)
  return {
    url, sql, add,
    stop: async () => { server.kill(); await once(server, "exit") },
  }
}

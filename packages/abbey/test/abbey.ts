// Runs the real thing on this machine: Cloudflare's own runtime and a real D1 database, in a folder of its own
import { mkdtempSync } from "node:fs"
import { createServer } from "node:net"
import { tmpdir } from "node:os"
import { join } from "node:path"

const root = join(import.meta.dir, "..")
const env = { ...process.env, CI: "1", WRANGLER_SEND_METRICS: "false", WRANGLER_HIDE_BANNER: "true", PATH: `${root}/node_modules/.bin:${process.env.PATH}` }

const freePort = () => new Promise<number>((resolve) => {
  const server = createServer().listen(0, "127.0.0.1", () => { const { port } = server.address() as { port: number }; server.close(() => resolve(port)) })
})

export const startAbbey = async (...apps: string[]) => {
  const store = mkdtempSync(join(tmpdir(), "abbey-")), port = await freePort()
  const wrangler = (...args: string[]) => Bun.spawn(["wrangler", ...args], { cwd: root, env, stdout: "pipe", stderr: "pipe" })
  const migrated = wrangler("d1", "migrations", "apply", "DB", "--local", "--persist-to", store)
  if (await migrated.exited) throw new Error(await new Response(migrated.stderr).text())
  const server = wrangler("dev", "--port", String(port), "--inspector-port", String(await freePort()), "--persist-to", store, "--test-scheduled")
  const url = `http://127.0.0.1:${port}`
  for (let i = 0; ; i++) {
    if (await fetch(url).then(() => true, () => false)) break
    if (i > 200 || server.exitCode !== null) throw new Error(`abbey did not start: ${await new Response(server.stderr).text()}`)
    await Bun.sleep(100)
  }
  const sql = async (command: string): Promise<Array<Record<string, any>>> => {
    const asked = wrangler("d1", "execute", "DB", "--local", "--persist-to", store, "--json", "--command", command)
    const [out, err] = await Promise.all([new Response(asked.stdout).text(), new Response(asked.stderr).text()])
    if (await asked.exited) throw new Error(out + err)
    return JSON.parse(out)[0].results
  }
  const add = (app: string) => sql(`INSERT INTO apps (id, name, added) VALUES ('${app}', '${app}', 0)`)
  for (const app of apps) await add(app)
  return {
    url, sql, add,
    stop: async () => { server.kill(); await server.exited },
  }
}

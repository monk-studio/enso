// Looks after the apps, through wrangler with the login it already has. So the server has no address for reading anything, and no key to lose.
//   pnpm enso-server                          all apps, and how they have been this week
//   pnpm enso-server add <bundle id> <name>   from now on takes in what this app sends; nothing to deploy
//   pnpm enso-server remove <bundle id>       no longer does. What is already there stays until it is 90 days old
//   pnpm enso-server <bundle id>              the problems of one app, latest first
//   pnpm enso-server <problem>                one problem, with its latest report
// --local asks the database of `pnpm dev` instead
import { execFileSync } from "node:child_process"

type Row = Record<string, any>
const all: string[] = process.argv.slice(2), local = all.includes("--local"), [first, id, ...name] = all.filter((a) => a !== "--local")
const ask = (sql: string): Row[] =>
  JSON.parse(execFileSync("wrangler", ["d1", "execute", "DB", local ? "--local" : "--remote", "--json", "--command", sql], { encoding: "utf8" }))[0].results
const stop = (why: string): never => { console.error(why); return process.exit(1) }
const quoted = (text: string) => `'${text.replaceAll("'", "''")}'`
const app = (text: string | undefined) => (text && /^[\w.-]+$/.test(text) ? quoted(text) : stop("expected a bundle identifier, such as com.example.app"))
const time = (ms: number) => new Date(ms).toLocaleString("sv")
const place = (r: Row) => (r.control ? `  ${r.control}${r.control_id ? `#${r.control_id}` : ""}${r.property ? `.${r.property}` : ""}` : "")

if (first === "add") {
  const called = name.join(" ") || stop("expected a name after the bundle identifier")
  ask(`INSERT INTO apps (id, name, added) VALUES (${app(id)}, ${quoted(called)}, ${Date.now()}) ON CONFLICT (id) DO UPDATE SET name = excluded.name`)
  console.log(`${called} can send its reports now`)
} else if (first === "remove") {
  ask(`DELETE FROM apps WHERE id = ${app(id)}`)
  console.log(`${id} is no longer one of the apps`)
} else if (first === undefined) {
  const apps = ask(`SELECT apps.id, apps.name, COUNT(DISTINCT same) AS problems, COUNT(DISTINCT run) AS runs, COUNT(DISTINCT CASE WHEN kind = 'crash' THEN run END) AS crashed, MAX(at) AS last
    FROM apps LEFT JOIN faults ON faults.app = apps.id AND faults.at > ${Date.now() - 7 * 86_400_000} GROUP BY apps.id ORDER BY last DESC, apps.name`)
  if (!apps.length) console.log("no apps yet: pnpm enso-server add <bundle id> <name>")
  for (const r of apps) console.log(`${r.name}  ${r.id}\n  ${r.problems ? `${r.problems} problems in ${r.runs} runs this week, ${r.crashed} of them crashed; last ${time(r.last)}` : "nothing this week"}`)
} else if (/^[0-9a-f]{12}$/.test(first)) {
  const r = ask(`SELECT * FROM faults WHERE same = ${quoted(first)} ORDER BY at DESC LIMIT 1`)[0] ?? stop(`no problem ${first}`)
  console.log(`${r.kind}  ${r.name}: ${r.message}${place(r)}\n${r.app} ${r.version} (${r.build})  ${r.system} ${r.system_version}  ${r.model ?? ""}  ${time(r.at)}\nscript ${r.script ?? "-"}  binary ${r.binary ?? "-"}\n`)
  for (const f of JSON.parse(r.stack)) console.log(`  ${f.name ?? "?"}  ${f.file ?? ""}${f.line === undefined ? "" : `:${f.line}:${f.column}`}${f.offset === undefined ? "" : ` +0x${f.offset.toString(16)}`}`)
} else {
  const problems = ask(`SELECT * FROM problems WHERE app = ${app(first)} ORDER BY last DESC LIMIT 50`)
  if (!problems.length) console.log(`nothing from ${first}`)
  for (const r of problems) console.log(`${r.same}  ${time(r.last)}  ${String(r.runs).padStart(4)} runs  ${r.versions}\n              ${r.kind}  ${r.name}: ${r.message.slice(0, 160)}${place(r)}`)
}

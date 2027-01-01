#!/usr/bin/env node
// Copies the template and fills in the names. Plain JavaScript, because pnpm runs it out of node_modules, where Node does not take TypeScript

import { spawnSync } from "node:child_process"
import { cpSync, existsSync, readdirSync, readFileSync, renameSync, writeFileSync } from "node:fs"
import { basename, join, resolve } from "node:path"
import { parseArgs } from "node:util"

const usage = `Usage: create-enso-app <folder> [options]

  --name <name>    What people see, such as "My App". Otherwise it comes from the folder's name
  --id <id>        Bundle ID. Otherwise com.example.<folder>
  --enso <where>   Another Enso than the one on npm, such as file:/path/to/enso/packages/enso
  --no-install     Only write the files`

/** @type {(why: string) => never} */
const stop = (why) => { console.error(why); process.exit(1) }

const read = () => {
  try {
    return parseArgs({ allowPositionals: true, options: {
      name: { type: "string" }, id: { type: "string" }, enso: { type: "string" }, "no-install": { type: "boolean" }, help: { type: "boolean", short: "h" },
    } })
  } catch (error) { return stop(`${/** @type {Error} */ (error).message}\n\n${usage}`) }
}
const { values, positionals } = read()
if (values.help) { console.log(usage); process.exit() }
if (positionals.length !== 1) stop(usage)

const folder = resolve(positionals[0]), slug = basename(folder)
if (!/^[a-z][a-z0-9]*(-[a-z0-9]+)*$/.test(slug)) stop(`The folder's name also names the package, so it takes only a-z, 0-9 and "-": ${slug}\nWhat people see can be anything: --name "…"`)
const name = values.name ?? slug.split("-").map((word) => word[0].toUpperCase() + word.slice(1)).join(" ")
// It goes into JSON, HTML, file names and shell commands, so nothing that means something there
if (!/^[\p{L}\p{N}]([\p{L}\p{M}\p{N} _-]*[\p{L}\p{M}\p{N}])?$/u.test(name)) stop(`A name takes letters and digits of any language, spaces, "-" and "_": ${name}`)
const id = values.id ?? `com.example.${slug}`
if (!/^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$/.test(id)) stop(`A bundle ID looks like com.example.app: ${id}`)
if (existsSync(folder) && readdirSync(folder).length) stop(`There is already something in ${folder}`)

cpSync(join(import.meta.dirname, "template"), folder, { recursive: true })
// In the template, npm would leave .gitignore out of the package, and this repository's own lint would trip over the other
for (const file of ["gitignore", "oxlintrc.json"]) renameSync(join(folder, `_${file}`), join(folder, `.${file}`))
renameSync(join(folder, "__NAME__.xcodeproj"), join(folder, `${name}.xcodeproj`))
// Both are released together, with the same version
const { version } = JSON.parse(readFileSync(join(import.meta.dirname, "package.json"), "utf8"))
/** @type {Record<string, string>} */
const words = { __NAME__: name, __SLUG__: slug, __ID__: id, __ENSO__: values.enso ?? `^${version}` }
for (const file of readdirSync(folder, { recursive: true, withFileTypes: true })) {
  if (!file.isFile()) continue
  const path = join(file.parentPath, file.name), text = readFileSync(path, "utf8")
  writeFileSync(path, text.replace(/__(NAME|SLUG|ID|ENSO)__/g, (word) => words[word]))
}

if (!values["no-install"]) {
  /** @type {(command: string, args: string[], stdio: "inherit" | "ignore") => boolean} */
  const run = (command, args, stdio) => spawnSync(command, args, { cwd: folder, stdio }).status === 0
  if (!run("git", ["rev-parse", "--is-inside-work-tree"], "ignore")) run("git", ["init", "--quiet"], "inherit")
  if (!run("pnpm", ["install"], "inherit")) stop(`\nThe files are in ${folder}, but pnpm install did not work.`)
}
const next = [
  ["pnpm dev", "the web version"],
  [`open "${name}.xcodeproj"`, "the Mac and iPhone app; choose which next to the Run button"],
  ["pnpm test", "operates the app in memory"],
  ["pnpm test:mac", "operates the real Mac app"],
]
const wide = Math.max(...next.map(([command]) => command.length))
console.log(`\n${name} is in ${folder}. From there:\n\n${next.map(([command, what]) => `  ${command.padEnd(wide)}   ${what}`).join("\n")}`)

// Measures every version in turn, over and over, and prints the medians. Usage: DEVICE=<simulator> node run.mjs [launches] [scrolls] [version]...
// On an iPhone: PHONE=<its ID> instead of DEVICE, after phone.sh. It has to be unlocked, and nobody may touch it.
// For the grids on an Apple TV simulator: TV=1, here and for build.sh. There the focus is also moved down, 5 and 10 rows a second.
// Build with build.sh first. Leave the computer alone meanwhile; with 12 and 5 it takes ten minutes
import { execFileSync as sh } from "node:child_process"
import { existsSync, readFileSync, rmSync, writeFileSync } from "node:fs"
import { setTimeout as sleep } from "node:timers/promises"

const device = process.env.DEVICE, phone = process.env.PHONE, tv = !!process.env.TV, out = phone ? "build/phone" : tv ? "build/tv" : "build", [launches, scrolls] = [process.argv[2] ?? 12, process.argv[3] ?? 5].map(Number)
const all = ["uikit", "swiftui", "enso", ...(tv ? [] : ["rn"])], versions = process.argv.length > 4 ? process.argv.slice(4) : all, runs = Object.fromEntries(versions.map((v) => [v, { launch: [], scroll: [], fast: [], moves: [], movesFast: [] }]))
const simctl = (...args) => sh("xcrun", ["simctl", ...args], { encoding: "utf8", stdio: ["ignore", "pipe", "ignore"], env })
const env = { ...process.env }
const devicectl = (...args) => sh("xcrun", ["devicectl", "device", ...args], { encoding: "utf8", stdio: ["ignore", "pipe", "pipe"] })

/** With busy, it runs on the fast cores all the time (see shared/busy.c); that is for the main thread's times, and its CPU says nothing */
const run = async (version, speeds, idle, busy, paces = "") => {
  const id = `com.monk-studio.bench.${tv ? "tv." : ""}${version}`
  const wishes = { BENCH_SPEEDS: speeds, BENCH_PACES: paces, BENCH_SECONDS: "3", BENCH_IDLE: String(idle) }
  if (phone) {
    // It prints the result and ends by itself. The text size is the usual one, whatever the phone is set to
    const more = busy ? { DYLD_INSERT_LIBRARIES: "@executable_path/Frameworks/busy.dylib" } : {}
    const said = devicectl("process", "launch", "--device", phone, "--console", "--terminate-existing", "--timeout", "60",
      "--environment-variables", JSON.stringify({ ...wishes, ...more, BENCH_PRINT: "1" }), id, "--", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryL")
    const line = said.split("\n").find((l) => l.startsWith("BENCH "))
    if (!line) throw new Error(`${version} did not finish: ${said}`)
    const result = JSON.parse(line.slice(6))
    if (result.saving_power) throw new Error("the iPhone is in Low Power Mode")
    if (result.accessibility) throw new Error("something on the iPhone looks into apps (VoiceOver, Voice Control...), and then every text is drawn with notes for it")
    await sleep(1000)
    return result
  }
  const file = `${simctl("get_app_container", device, id, "data").trim()}/Documents/bench.json`
  rmSync(file, { force: true })
  Object.assign(env, { ...Object.fromEntries(Object.entries(wishes).map(([key, value]) => [`SIMCTL_CHILD_${key}`, value])), SIMCTL_CHILD_DYLD_INSERT_LIBRARIES: busy ? new URL(`${out}/busy.dylib`, import.meta.url).pathname : "" })
  simctl("launch", "--terminate-running-process", device, id)
  for (let i = 0; !existsSync(file); i++) { if (i > 300) throw new Error(`${version} did not finish`); await sleep(100) }
  simctl("terminate", device, id)
  await sleep(300)
  return JSON.parse(readFileSync(file, "utf8"))
}

// Tools that look into apps switch this on in the simulator, and then every text is drawn with notes for them. On a phone it is off
const looking = !phone && (() => { try { return simctl("spawn", device, "defaults", "read", "com.apple.Accessibility", "ApplicationAccessibilityEnabled").trim() === "1" } catch { return false } })()
if (looking) throw new Error("accessibility is on in this simulator; turn it off: xcrun simctl spawn $DEVICE defaults write com.apple.Accessibility ApplicationAccessibilityEnabled -bool false")
for (const v of versions) {
  const path = new URL(`${out}/${v}.app`, import.meta.url).pathname
  if (phone) devicectl("install", "app", "--device", phone, path); else simctl("install", device, path)
}
for (const v of versions) await run(v, "", 0.2) // the first launch after installing is slower, and does not count
for (let i = 0; i < launches; i++) for (const v of i % 2 ? versions.toReversed() : versions) runs[v].launch.push(await run(v, "", 0.2))
for (let i = 0; i < scrolls; i++) for (const v of i % 2 ? versions.toReversed() : versions) {
  runs[v].scroll.push(await run(v, "3000,10000", 2.5))
  runs[v].fast.push(await run(v, "3000,10000", 0.5, true))
  // On its own, so that the focus starts at the top
  if (tv) { runs[v].moves.push(await run(v, "", 0.5, false, "5,10")); runs[v].movesFast.push(await run(v, "", 0.5, true, "5,10")) }
}
writeFileSync(new URL(`${out}/runs.json`, import.meta.url), JSON.stringify(runs, null, 1))

const middle = (list) => list.toSorted((a, b) => a - b)[Math.floor(list.length / 2)], range = (list) => `${Math.min(...list).toFixed(1)}–${Math.max(...list).toFixed(1)}`
const table = (rows) => console.table(Object.fromEntries(versions.map((v) => [v, rows(runs[v])])))
const cell = (list) => (list.length ? `${middle(list).toFixed(1)} (${range(list)})` : "–")
// At 120 Hz most frames bring no new row, and then the median says little; the mean has all of them in it
const ms = (list) => middle(list).toFixed(2), mean = (x) => x.main_cpu * x.seconds * 1000 / x.frames
table((r) => ({ "start ms": cell(r.launch.map((x) => x.start_ms)), "load ms": cell(r.launch.map((x) => x.load_ms)), "memory MB": cell(r.scroll.map((x) => x.memory_mb)), "after scrolling": cell(r.scroll.map((x) => x.memory_after_mb)) }))
if (scrolls) for (const [kind, n] of tv ? [["scrolls", 0], ["scrolls", 1], ["moves", 0], ["moves", 1]] : [["scrolls", 0], ["scrolls", 1]]) table((r) => {
  const moving = kind === "moves", all = (moving ? r.moves : r.scroll).map((x) => x[kind][n]), fast = (moving ? r.movesFast : r.fast).map((x) => x[kind][n])
  return { [moving ? "rows/s" : "points/s"]: all[0].speed, ...(moving && { "moved, of": `${middle(all.map((x) => x.moved))} (${Math.min(...all.map((x) => x.moved))}–${Math.max(...all.map((x) => x.moved))}), ${all[0].asked}` }), "worst ms": ms(all.map((x) => x.main_max_ms)), "main mean ms": ms(fast.map(mean)), "p50": ms(fast.map((x) => x.main_p50_ms)), "p95": ms(fast.map((x) => x.main_p95_ms)), "on any core: mean": ms(all.map(mean)), "p50 ": ms(all.map((x) => x.main_p50_ms)), "p95 ": ms(all.map((x) => x.main_p95_ms)), ...(phone && { warmest: Math.max(...[...r.scroll, ...r.fast].map((x) => x.heat)) }), "CPU %": cell(all.map((x) => x.cpu * 100)), "missed frames": cell(all.map((x) => x.late)), "blank %": cell(all.map((x) => x.blank_mean * 100)) }
})

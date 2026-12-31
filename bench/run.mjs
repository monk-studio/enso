// Measures every version in turn, over and over, and prints the medians. Usage: DEVICE=<simulator> node run.mjs [launches] [scrolls] [version]...
// Build with build.sh first. Leave the computer alone meanwhile; with 12 and 5 it takes ten minutes
import { execFileSync as sh } from "node:child_process"
import { existsSync, readFileSync, rmSync, writeFileSync } from "node:fs"
import { setTimeout as sleep } from "node:timers/promises"

const device = process.env.DEVICE, [launches, scrolls] = [process.argv[2] ?? 12, process.argv[3] ?? 5].map(Number)
const all = ["uikit", "swiftui", "enso", "rn-flat", "rn-flash"], versions = process.argv.length > 4 ? process.argv.slice(4) : all, runs = Object.fromEntries(versions.map((v) => [v, { launch: [], scroll: [], fast: [] }]))
const simctl = (...args) => sh("xcrun", ["simctl", ...args], { encoding: "utf8", stdio: ["ignore", "pipe", "ignore"], env })
// On an iPhone, JavaScriptCore has no JIT; in the simulator it would
const env = { ...process.env, SIMCTL_CHILD_JSC_useJIT: "0" }

/** With busy, it runs on the fast cores all the time (see shared/busy.c); that is for the main thread's times, and its CPU says nothing */
const run = async (version, speeds, idle, busy) => {
  const [app, list] = version.split("-"), id = `com.monk-studio.bench.${app}`
  const file = `${simctl("get_app_container", device, id, "data").trim()}/Documents/bench.json`
  rmSync(file, { force: true })
  Object.assign(env, { SIMCTL_CHILD_BENCH_LIST: list ?? "", SIMCTL_CHILD_BENCH_SPEEDS: speeds, SIMCTL_CHILD_BENCH_SECONDS: "3", SIMCTL_CHILD_BENCH_IDLE: String(idle), SIMCTL_CHILD_DYLD_INSERT_LIBRARIES: busy ? new URL("build/busy.dylib", import.meta.url).pathname : "" })
  simctl("launch", "--terminate-running-process", device, id)
  for (let i = 0; !existsSync(file); i++) { if (i > 300) throw new Error(`${version} did not finish`); await sleep(100) }
  simctl("terminate", device, id)
  await sleep(300)
  return JSON.parse(readFileSync(file, "utf8"))
}

// Tools that look into apps switch this on in the simulator, and then every text is drawn with notes for them. On a phone it is off
const looking = (() => { try { return simctl("spawn", device, "defaults", "read", "com.apple.Accessibility", "ApplicationAccessibilityEnabled").trim() === "1" } catch { return false } })()
if (looking) throw new Error("accessibility is on in this simulator; turn it off: xcrun simctl spawn $DEVICE defaults write com.apple.Accessibility ApplicationAccessibilityEnabled -bool false")
for (const app of new Set(versions.map((v) => v.split("-")[0]))) simctl("install", device, new URL(`build/${app}.app`, import.meta.url).pathname)
for (const v of versions) await run(v, "", 0.2) // the first launch after installing is slower, and does not count
for (let i = 0; i < launches; i++) for (const v of i % 2 ? versions.toReversed() : versions) runs[v].launch.push(await run(v, "", 0.2))
for (let i = 0; i < scrolls; i++) for (const v of i % 2 ? versions.toReversed() : versions) {
  runs[v].scroll.push(await run(v, "3000,10000", 2.5))
  runs[v].fast.push(await run(v, "3000,10000", 0.5, true))
}
writeFileSync(new URL("build/runs.json", import.meta.url), JSON.stringify(runs, null, 1))

const middle = (list) => list.toSorted((a, b) => a - b)[Math.floor(list.length / 2)], range = (list) => `${Math.min(...list).toFixed(1)}–${Math.max(...list).toFixed(1)}`
const table = (rows) => console.table(Object.fromEntries(versions.map((v) => [v, rows(runs[v])])))
const cell = (list) => (list.length ? `${middle(list).toFixed(1)} (${range(list)})` : "–")
table((r) => ({ "start ms": cell(r.launch.map((x) => x.start_ms)), "load ms": cell(r.launch.map((x) => x.load_ms)), "memory MB": cell(r.scroll.map((x) => x.memory_mb)), "after scrolling": cell(r.scroll.map((x) => x.memory_after_mb)) }))
if (scrolls) for (const n of [0, 1]) table((r) => {
  const all = r.scroll.map((x) => x.scrolls[n]), fast = r.fast.map((x) => x.scrolls[n])
  return { "points/s": all[0].speed, "main p50 ms": cell(fast.map((x) => x.main_p50_ms)), "main p95 ms": cell(fast.map((x) => x.main_p95_ms)), "p50 on any core": cell(all.map((x) => x.main_p50_ms)), "p95 on any core": cell(all.map((x) => x.main_p95_ms)), "CPU %": cell(all.map((x) => x.cpu * 100)), "missed frames": cell(all.map((x) => x.late)), "blank %": cell(all.map((x) => x.blank_mean * 100)) }
})

import { make, type Row, type Subject } from "./data"
import { start as enso } from "./enso"
import { start as react } from "./react"

type Case = { before: (s: Subject) => Promise<Row[]>; run: (s: Subject, rows: Row[]) => void | Promise<void>; expect: (rows: Row[]) => number }
const load = (n: number) => async (s: Subject) => { const r = make(n); await s.setRows([]); await s.setRows(r); return r }

const cases: Record<string, Case> = {
  "create 1,000 rows": { before: load(0), run: (s) => s.setRows(make(1000)), expect: () => 1000 },
  "replace all 1,000 rows": { before: load(1000), run: (s) => s.setRows(make(1000)), expect: () => 1000 },
  "update every 10th row": { before: load(1000), run: (s, r) => s.setRows(r.map((x, i) => (i % 10 ? x : { ...x, label: x.label + "!" }))), expect: () => 1000 },
  "update all 1,000 rows": { before: load(1000), run: (s, r) => s.setRows(r.map((x) => ({ ...x, label: x.label + "!" }))), expect: () => 1000 },
  "select 1 row": { before: load(1000), run: (s, r) => s.select(r[500].id), expect: () => 1000 },
  "swap 2 rows": { before: load(1000), run: (s, r) => { const n = [...r]; [n[1], n[998]] = [n[998], n[1]]; return s.setRows(n) }, expect: () => 1000 },
  "remove 1 row": { before: load(1000), run: (s, r) => s.setRows(r.filter((_, i) => i !== 500)), expect: () => 999 },
  "clear 1,000 rows": { before: load(1000), run: (s) => s.setRows([]), expect: () => 0 },
  "drag, 1,000 moves": { before: load(1000), run: async (s) => { for (let i = 1; i <= 1000; i++) await s.move(i) }, expect: () => 1000 },
  "create 10,000 rows": { before: load(0), run: (s) => s.setRows(make(10000)), expect: () => 10000 },
}

const settle = () => new Promise<void>((r) => { const c = new MessageChannel(); c.port1.onmessage = () => r(); c.port2.postMessage(0) })
const median = (xs: number[]) => xs.length === 0 ? NaN : xs.sort((a, b) => a - b)[xs.length >> 1]

const roots = { react: document.querySelector("#react")!, enso: document.querySelector("#enso")! }
const subjects = { react: react(roots.react), enso: enso(roots.enso) }

;(window as any).bench = async (rounds = 15, warm = 5, only?: "react" | "enso") => {
  const out: Record<string, { react: number; enso: number; layoutReact: number; layoutEnso: number }> = {}
  for (const [name, c] of Object.entries(cases)) {
    const big = name.includes("10,000")
    const t = { react: [] as number[], enso: [] as number[] }, l = { react: [] as number[], enso: [] as number[] }
    for (let i = 0; i < (big ? 7 : rounds + warm); i++) {
      for (const k of i % 2 ? (["react", "enso"] as const) : (["enso", "react"] as const)) {
        if (only && k !== only) continue
        const s = subjects[k]
        const rows = await c.before(s)
        void roots[k].getBoundingClientRect(); await settle()
        const t0 = performance.now()
        await c.run(s, rows)
        const t1 = performance.now()
        void (roots[k] as HTMLElement).offsetHeight
        const t2 = performance.now()
        const n = roots[k].querySelectorAll("tr").length
        if (n !== c.expect(rows)) throw new Error(`${k} ${name}: ${n} rows`)
        if (i >= (big ? 2 : warm)) { t[k].push(t1 - t0); l[k].push(t2 - t1) }
        await s.setRows([]); await settle()
      }
    }
    out[name] = { react: median(t.react), enso: median(t.enso), layoutReact: median(l.react), layoutEnso: median(l.enso) }
  }
  return out
}

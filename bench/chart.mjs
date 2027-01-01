// Draws the picture in the README from what run.mjs measured on an iPhone. Usage: node chart.mjs
import { readFileSync, writeFileSync } from "node:fs"

const runs = JSON.parse(readFileSync(new URL("build/phone/runs.json", import.meta.url), "utf8"))
const names = { enso: "Enso", uikit: "UIKit", swiftui: "SwiftUI", rn: "RN FlatList" }
const middle = (list) => list.toSorted((a, b) => a - b)[Math.floor(list.length / 2)]
const fast = (get) => (v) => middle(runs[v].scroll.map((x) => get(x.scrolls[1]))), of = (kind, key) => (v) => middle(runs[v][kind].map((x) => x[key]))

const panels = [
  { title: "CPU", when: "scrolling fast", get: fast((x) => x.cpu * 100), form: (n) => `${n.toFixed(0)}%` },
  { title: "Missed frames", when: "scrolling fast, of 360", get: fast((x) => x.late), form: (n) => n.toFixed(0) },
  { title: "Main thread per frame", when: "scrolling fast, 95th percentile", get: fast((x) => x.main_p95_ms), form: (n) => `${n.toFixed(1)} ms` },
  { title: "Memory", when: "after scrolling", get: of("scroll", "memory_after_mb"), form: (n) => `${n.toFixed(0)} MB` },
  { title: "Launch", when: "the app's own part", get: of("launch", "start_ms"), form: (n) => `${n.toFixed(0)} ms` },
  { title: "Memory", when: "on the first screen", get: of("scroll", "memory_mb"), form: (n) => `${n.toFixed(0)} MB` },
]

// GitHub's own text colors, on its page. Enso has the amber of its logo; everybody else is there to compare with
const looks = {
  light: { text: "#1f2328", quiet: "#59636e", line: "#d1d9e0", enso: "#d97706", others: "#a8b2bd" },
  dark: { text: "#f0f6fc", quiet: "#9198a1", line: "#3d444d", enso: "#d9871c", others: "#59636e" },
}
const wide = 880, between = 56, column = (wide - between) / 2, label = 92, number = 64, step = 27, thick = 16, tall = 172

const bar = (x, y, length, color) => {
  const r = Math.min(4, length)
  return length < 0.5 ? "" : `<path fill="${color}" d="M${x} ${y}h${(length - r).toFixed(1)}a${r} ${r} 0 0 1 ${r} ${r}v${thick - 2 * r}a${r} ${r} 0 0 1 ${-r} ${r}H${x}z"/>`
}
const draw = (look) => panels.map(({ title, when, get, form }, i) => {
  const left = (i % 2) * (column + between), top = Math.floor(i / 2) * tall, x = left + label, room = column - label - number
  const most = Math.max(...Object.keys(names).map(get))
  const rows = Object.entries(names).map(([v, name], row) => {
    const y = top + 38 + row * step, length = (get(v) / most) * room, mine = v === "enso", ink = `fill="${mine ? look.text : look.quiet}"${mine ? ' font-weight="600"' : ""}`
    return `<text x="${x - 12}" y="${y + 12.5}" text-anchor="end" ${ink}>${name}</text>${bar(x, y, length, mine ? look.enso : look.others)}<text x="${(x + length + 8).toFixed(1)}" y="${y + 12.5}" ${ink}>${form(get(v))}</text>`
  })
  return `<text x="${left}" y="${top + 16}" font-size="15" font-weight="600" fill="${look.text}">${title}<tspan dx="7" font-size="13" font-weight="400" fill="${look.quiet}">${when}</tspan></text>
<path stroke="${look.line}" d="M${x - 0.5} ${top + 34}v${4 * step - 3}"/>` + rows.join("\n")
}).join("\n")

const high = 3 * tall - 22
for (const [name, look] of Object.entries(looks)) writeFileSync(new URL(`chart-${name}.svg`, import.meta.url), `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${wide} ${high}" width="${wide}" height="${high}" font-family="-apple-system, BlinkMacSystemFont, 'Segoe UI', 'Noto Sans', Helvetica, Arial, sans-serif" font-size="13">
${draw(look)}
</svg>
`)

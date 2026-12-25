import { Effect } from "effect"
import { DomHost, h } from "@monk-studio/enso/dom"
import { each, mount, signal } from "@monk-studio/enso"
import type { Row, Subject } from "./data"

export const start = (root: Element): Subject => {
  const rows = signal<ReadonlyArray<Row>>([])
  const selected = signal(0)
  const x = signal(0)
  const App = h("div", {},
    h("div", { class: "ghost", style: () => `left: ${x()}px` }, x),
    h("table", {}, h("tbody", {},
      each(rows, (r) => r.id, (row) =>
        h("tr", { class: () => (selected() === row().id ? "on" : "") },
          h("td", {}, row().id),
          h("td", { onClick: () => selected.set(row().id) }, () => row().label))))),
  )
  mount(App, root).pipe(Effect.andThen(Effect.never), Effect.scoped, Effect.provide(DomHost), Effect.runFork)
  // Updates are flushed in a microtask, so waiting for one is enough
  const flushed = () => Promise.resolve()
  return {
    setRows: (r) => (rows.set(r), flushed()),
    select: (id) => (selected.set(id), flushed()),
    move: (n) => (x.set(n), flushed()),
  }
}

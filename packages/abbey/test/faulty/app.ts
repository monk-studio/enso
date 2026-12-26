// An app that goes wrong in every way it can. BREAK says how
import { bridge, launch, NativeHost } from "@monk-studio/enso/native"
import { Effect } from "effect"
import { button, column, each, mount, signal, text, type View } from "@monk-studio/enso"

const boom = (what: string): never => { throw new TypeError(what) }
const wait = (ms: number, then: () => void) => setTimeout(then, ms)
const how = bridge.env("BREAK")

if (how === "script") boom("while the script loads")

const js: View = Effect.gen(function* () {
  const n = signal(1), rows = signal(["a"])
  const press = (what: string, act: () => unknown) => button({ id: what, onPress: act as () => void }, what)
  const ui = yield* column({},
    press("event", () => boom("in a handler")),
    press("deep", () => { const f = (): number => 1 + f(); f() }),
    press("task", () => Effect.die(new RangeError("in the background"))),
    text({ id: "count" }, () => (n() === 2 ? boom("in a property") : String(n()))),
    each(rows, (x) => x, (x) => (x() === "bad" ? boom("in a row") : text({ id: x() }, x()))),
  )
  wait(50, () => { n.set(2); rows.set(["a", "bad", "b"]) })
  wait(100, () => boom("in a timer"))
  // What TypeScript would not let through, but a mistake in a cast would
  wait(150, () => {
    const box = bridge.create("column") as any
    bridge.create("hologram"); bridge.set(box, "align", 7); bridge.set(box, "glow", true); bridge.set({} as any, "text", "x"); bridge.insert(box, {} as any, null)
  })
  return ui
})

launch(mount(how === "launch" ? Effect.die(new Error("no services")) : how === "js" ? js : text({}, "fine"), bridge.root), NativeHost)

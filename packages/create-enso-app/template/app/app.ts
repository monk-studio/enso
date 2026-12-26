// The app itself, the same on every platform

import { button, column, signal, text } from "@monk-studio/enso"
import { Effect } from "effect"

export const App = Effect.gen(function* () {
  const count = signal(0)
  return yield* column({ grow: 1, padding: 24, gap: 12, align: "stretch" },
    text({ size: 28, weight: "bold" }, "__NAME__"),
    text({ id: "count", color: "secondary" }, () => `Count: ${count()}`),
    button({ id: "add", kind: "primary", onPress: () => count.update((n) => n + 1) }, "Add one"),
  )
})

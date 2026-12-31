// A Mac window up to its top edge: a sidebar the desktop shows through, an input that grows with its text, and two parts with a line to drag in between.

import { Effect } from "effect"
import { each, signal, text } from "@monk-studio/enso"
import { bar, hairline, iconButton, line, panel, sidebar, split, textArea, viewport } from "@monk-studio/enso/mac"

export const windowDemo = Effect.gen(function* () {
  const notes = signal([{ id: 0, text: "Water the garden" }]), draft = signal(""), share = signal(0.4), open = signal(true), about = signal("")
  const add = () => { if (draft().trim()) { notes.update((all) => [...all, { id: all.length, text: draft() }]); draft.set("") } }
  return yield* bar({ grow: 1, align: "stretch" },
    sidebar({ id: "side", width: 180, belowToolbar: true, padding: 12, gap: 8 },
      line({ id: "count", text: () => `Notes (${notes().length})`, weight: "semibold" }),
      bar({ background: "fill", radius: 6, height: 28, padding: [0, 8] }, line({ text: "Garden" }))),
    split({ id: "divide", label: "Resize the details", share, onShare: (now) => share.set(now), open },
      panel({ grow: 1 },
        bar({ height: 40, padding: [0, 16] },
          line({ text: "Notes", weight: "semibold", grow: 1 }),
          iconButton({ id: "details", symbol: "sidebar.right", label: "Details", onPress: () => open.update((on) => !on) })),
        hairline({}),
        viewport({ id: "notes", grow: 1 }, panel({ padding: 16, gap: 10 }, each(notes, (note) => note.id, (note) => text({ id: `note-${note().id}` }, () => note().text)))),
        panel({ padding: [0, 16, 16] }, panel({ background: "card", radius: 12, padding: 12 },
          textArea({ id: "draft", label: "New note", placeholder: "Write something", value: draft, most: 120, focus: true, onInput: (now) => draft.set(now), onSubmit: add })))),
      panel({ id: "beside", grow: 1, padding: 16 },
        textArea({ id: "about", label: "Details", placeholder: "Without a limit, and Return starts a new line", value: about, onInput: (now) => about.set(now) }))))
})

// Every control a browser has, with every property it can be given. Required makes the next new property a type error
// here until it is shown too, and then web.test.ts finds out whether src/dom.ts knows it.

import { Effect } from "effect"
import { button, column, input, mount, password, row, scroll, signal, text, toggle } from "@monk-studio/enso"
import { DomHost, launch } from "@monk-studio/enso/dom"
import type { BoxProps, ButtonProps, InputProps, TextProps, ToggleProps } from "../src/ui"

const Controls = Effect.gen(function* () {
  const name = signal(""), secret = signal(""), sent = signal(0), on = signal(false), cursor = signal("name")
  const common = (id: string, height: number) => ({ id, grow: 1, width: 200, height, opacity: 1 })
  const box = (id: string, height: number): Required<BoxProps> => ({
    ...common(id, height), gap: 8, padding: [6, 12], align: "center", justify: "between", background: () => (on() ? "accent" : "clear"), radius: 8,
  })
  const letters: Required<TextProps> = {
    ...common("letters", 22), size: "body", weight: "semibold", color: "secondary", strike: on, serif: false, mono: true, selectable: true, centered: true,
  }
  const field = (id: string, value: typeof name): Required<InputProps> => ({
    ...common(id, 34), value, placeholder: id, expects: "username", size: "body", weight: "regular", submit: "next",
    onInput: (now) => value.set(now),
    onSubmit: () => sent.update((n) => n + 1),
    focus: () => cursor() === id,
    onFocus: (has) => { if (has) cursor.set(id) },
  })
  const press: Required<ButtonProps> = {
    ...common("clear", 34), kind: "primary", large: false, symbol: "trash", enabled: () => secret() !== "", onPress: () => secret.set(""),
  }
  const flip: Required<ToggleProps> = { ...common("flip", 17), grow: 0, value: on, enabled: true, label: "Colored", onChange: (to) => on.set(to) }

  return yield* column({ grow: 1, padding: 20, gap: 14, align: "stretch" },
    row({}, row(box("row", 40), text(letters, "All letters are equally wide"))),
    row({ gap: 8 }, input(field("name", name)), password(field("secret", secret))),
    row({ gap: 8 }, button(press, "Clear the password"), toggle(flip)),
    row({ height: 80 }, column(box("column", 80), text({}, "A column"))),
    row({ height: 80 }, scroll(box("scroll", 80), text({}, "A list"))),
    text({ id: "heard" }, () => `${name()}, a password of ${secret().length}, sent ${sent()} times, the cursor is in ${cursor()}`),
  )
})

launch(mount(Controls, document.querySelector("#app")!), DomHost)

// Host for the web, plus h, which only the web has (writes HTML tags directly).

import { Context, Effect, Layer, type Scope } from "effect"
import { type Child as NodeChild, element, type ErrorOf, type HandlerNeeds, Host, type HostOps, type NeedsOf, UINode } from "./render.js"
import { type Read } from "./signal.js"
import { run, watch } from "./core.js"
import { fault, type Report, sendFaultsTo } from "./faults.js"

const tree: Pick<HostOps, "insert" | "remove"> = {
  insert: (parent: Element, child: ChildNode, before?: ChildNode) => void parent.insertBefore(child, before ?? null),
  remove: (node: ChildNode) => node.remove(),
}

// ---- How the cross-platform controls look on the web ----

const COLORS: Record<string, string> = {
  label: "CanvasText",
  secondary: "color-mix(in srgb, CanvasText 55%, transparent)",
  tertiary: "color-mix(in srgb, CanvasText 30%, transparent)",
  fill: "color-mix(in srgb, CanvasText 9%, transparent)",
  accent: "light-dark(#007aff, #0a84ff)",
  danger: "light-dark(#d70015, #ff453a)",
  card: "color-mix(in srgb, CanvasText 6%, Canvas)",
  separator: "color-mix(in srgb, CanvasText 15%, transparent)",
  clear: "transparent",
}
const color = (c: string) => COLORS[c] ?? (c.includes("/") ? `light-dark(${c.replace("/", ", ")})` : c)
const px = (n: unknown) => `${String(n)}px`
/** Named text sizes, as the Mac has them */
const SIZES: Record<string, number> = { small: 11, medium: 12, body: 13, large: 17, title: 22 }
const FLEX: Record<string, string> = { start: "flex-start", end: "flex-end", between: "space-between" }

const TAGS: Record<string, string> = { text: "span", button: "button", input: "input", password: "input", toggle: "input" }
const FIELD = "font:inherit;padding:6px 10px;border:1px solid color-mix(in srgb, CanvasText 20%, transparent);border-radius:7px;background:Canvas;color:CanvasText;min-width:0;box-sizing:border-box"
/** As on the other platforms, a width or height has the padding in it */
const BOX = "display:flex;box-sizing:border-box"
const BASE: Record<string, string> = {
  column: `${BOX};flex-direction:column;min-width:0`,
  row: `${BOX};align-items:center;min-width:0`,
  scroll: `${BOX};flex-direction:column;overflow-y:auto;min-height:0`,
  text: "min-width:0;overflow-wrap:anywhere;font-variant-numeric:tabular-nums",
  button: "font:inherit;padding:5px 12px;border:0;border-radius:7px;cursor:pointer;background:color-mix(in srgb, CanvasText 10%, transparent);color:CanvasText",
  input: FIELD,
  password: FIELD,
  toggle: "width:17px;height:17px;margin:0",
}
const KINDS: Record<string, string> = {
  primary: `background:${COLORS.accent};color:#fff`,
  "glass-primary": `background:${COLORS.accent};color:#fff`,
  plain: `background:none;padding:5px 4px;color:${COLORS.accent}`,
}

const portable: HostOps = {
  ...tree,
  create(type) {
    const el = document.createElement(TAGS[type] ?? "div")
    el.style.cssText = BASE[type] ?? ""
    if (type === "toggle") (el as HTMLInputElement).type = "checkbox"
    if (type === "password") (el as HTMLInputElement).type = "password"
    return el
  },
  set(el: HTMLInputElement, key, value: any) {
    const s = el.style
    switch (key) {
      case "grow": s.flex = `${value} 1 0`; break
      case "padding": s.padding = [value].flat().map(px).join(" "); break
      case "gap": case "width": case "height": s[key] = px(value); break
      case "radius": s.borderRadius = px(value); break
      case "align": s.alignItems = FLEX[value] ?? value; break
      case "justify": s.justifyContent = FLEX[value] ?? value; break
      case "background": s.background = color(value); break
      case "color": s.color = color(value); break
      case "opacity": s.opacity = value; break
      case "size": s.fontSize = px(typeof value === "number" ? value : SIZES[value]); break
      case "weight": s.fontWeight = { regular: "400", medium: "500", semibold: "600", bold: "700" }[value as string]!; break
      case "serif": s.fontFamily = value ? "ui-serif, serif" : ""; break
      case "large": s.padding = value ? "10px 20px" : ""; break
      case "mono": s.fontFamily = value ? "ui-monospace, monospace" : ""; break
      case "selectable": break // all text on a page can be selected
      case "centered": s.textAlign = value ? "center" : ""; break
      case "strike": s.textDecoration = value ? "line-through" : ""; break
      case "kind": s.cssText += `;${KINDS[value] ?? ""}`; break
      case "enabled": el.disabled = !value; s.opacity = value ? "" : "0.4"; break
      case "id": el.id = value; break
      case "text": el.textContent = value; break
      case "label": el.ariaLabel = value; break
      case "symbol": break
      case "placeholder": el.placeholder = value; break
      case "submit": el.enterKeyHint = value as string; break
      case "expects": el.inputMode = { url: "url", email: "email", search: "search", code: "numeric" }[value as string] ?? "text"; el.autocapitalize = "none"; el.spellcheck = false; if (value === "username" || value === "email") el.autocomplete = "username"; break
      case "value":
        if (el.type === "checkbox") el.checked = value
        else if (el.value !== value) el.value = value
        break
      case "onPress": el.onclick = () => value(); break
      case "focus": if (value) queueMicrotask(() => el.focus()); else el.blur(); break
      case "onFocus": el.onfocus = () => value(true); el.onblur = () => value(false); break
      case "onInput": el.oninput = () => value(el.value); break
      case "onChange": el.onchange = () => value(el.checked); break
      case "onSubmit": el.onkeydown = (e) => { if (e.key === "Enter" && !e.isComposing) value() }; break
      default: throw new Error(`the web does not know the property ${key}`)
    }
  },
}

// ---- Web only ----

/** Only the web provides it. A component that uses h carries this dependency, so building it for native is a type error. */
export class Dom extends Context.Service<Dom, HostOps>()("enso/Dom") {}

const html: HostOps = {
  ...tree,
  create: (tag) => document.createElement(tag),
  set(el: HTMLElement, key, value) {
    if (typeof value === "function") el.addEventListener(key.slice(2).toLowerCase(), value as EventListener)
    else if (key in el) Reflect.set(el, key, value)
    else if (value === false || value == null) el.removeAttribute(key)
    else el.setAttribute(key, String(value)) // oxlint-disable-line typescript/no-base-to-string -- h takes any attribute
  },
}

type Tags = HTMLElementTagNameMap
type Handlers = {
  [K in keyof HTMLElementEventMap as `on${Capitalize<K>}`]?: (
    event: HTMLElementEventMap[K],
  ) => void | Effect.Effect<unknown, never, any>
}
type Props = Handlers & { readonly [attribute: string]: unknown }
type Child = NodeChild | string | number | Read<string | number>

const textNode = (child: string | number | Read<string | number>): NodeChild => {
  if (typeof child !== "function") return new UINode(new Text(String(child)))
  return Effect.gen(function* () {
    const text = new Text()
    yield* watch(child, (v) => { text.data = String(v) })
    return new UINode(text)
  })
}
const isNode = (child: Child): child is NodeChild => child instanceof UINode || Effect.isEffect(child)

/** Writes HTML elements directly. */
export const h = <K extends keyof Tags, P extends Props, C extends ReadonlyArray<Child>>(
  tag: K,
  props: P,
  ...children: C
): Effect.Effect<UINode<Tags[K]>, ErrorOf<C[number]>, HandlerNeeds<P> | NeedsOf<C[number]> | Dom | Host | Scope.Scope> =>
  Effect.contextWith((context: Context.Context<any>) =>
    element(Context.get(context, Dom), context, tag, props, children.map((c) => (isNode(c) ? c : textNode(c)))),
  ) as any

export const DomHost = Layer.mergeAll(Layer.succeed(Host, portable), Layer.succeed(Dom, html))

// ---- Starting ----

/** Runs a web app with its services. With a server, unexpected errors go there. There is no disk here as in a native app: a report that does not get through is lost */
export const launch = <R, E, E2>(app: Effect.Effect<unknown, E, R | Scope.Scope>, services: Layer.Layer<R, E2>, report?: { readonly server: string; readonly app: Report["app"] }) => {
  window.addEventListener("error", (event) => fault("callback", event.error ?? event.message))
  window.addEventListener("unhandledrejection", (event) => fault("callback", event.reason))
  if (report) {
    const same = { version: 1, run: crypto.randomUUID(), app: report.app, system: { name: "web", version: navigator.userAgent } } as const
    let waiting: Report[] = []
    sendFaultsTo((fault) => {
      if (waiting.push({ ...fault, ...same, id: crypto.randomUUID(), at: Date.now() }) > 1) return
      setTimeout(() => {
        const body = JSON.stringify({ reports: waiting.slice(0, 50) })
        waiting = []
        // As plain text it needs no permission from the server first. Nobody is told if it fails: that would be the next fault
        fetch(new URL("v1/faults", report.server), { method: "POST", body, mode: "no-cors", keepalive: true }).catch(() => {})
      }, 1000)
    })
  }
  return run(app, services)
}

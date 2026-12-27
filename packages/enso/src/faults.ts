// Unexpected errors as data. An error the code expects is in the type of its Effect and gets handled there; whatever ends up here is a bug.
// Swift's side of this is native/Faults.swift. The server (packages/enso-server) receives what both of them send.

export type FaultKind =
  /** The app could not start */
  | "start"
  /** A part of the UI could not be built, and stays empty */
  | "build"
  /** A property that follows signals could not be computed, and keeps its old value */
  | "update"
  /** An event handler threw */
  | "event"
  /** An Effect running in the background died */
  | "task"
  /** Something the system calls later threw: a timer, a menu item, an answer from the network */
  | "callback"
  /** Swift was handed something it does not understand, and skipped it */
  | "bridge"
  /** The system raised an exception and the app went on */
  | "exception"
  /** The app died. Reported the next time it starts */
  | "crash"

/** One call on the stack. JS has a line and a column, native code an offset into its binary */
export interface Frame {
  readonly name?: string
  readonly file?: string
  readonly line?: number
  readonly column?: number
  readonly offset?: number
}
/** The control it happened on */
export interface Where { readonly control: string; readonly id?: string; readonly property?: string }

export interface Fault {
  readonly from: "js" | "native"
  readonly kind: FaultKind
  readonly name: string
  readonly message: string
  readonly stack: ReadonlyArray<Frame>
  readonly where?: Where
  /** How often this same fault has happened since the app started. Reported at 1, 10, 100 and so on */
  readonly count: number
}

/** What is sent: the fault, and what it happened in */
export interface Report extends Fault {
  readonly version: 1
  /** Unique, so a report that arrives twice counts once */
  readonly id: string
  /** Milliseconds since 1970 */
  readonly at: number
  /** The same for everything from one start of the app to the next */
  readonly run: string
  readonly app: {
    readonly id: string
    readonly version: string
    readonly build: string
    /** Which script this was, to find its source map */
    readonly script?: string
    /** Which binary this was, to find its debug symbols */
    readonly binary?: string
  }
  readonly system: { readonly name: string; readonly version: string; readonly model?: string }
}

// ---- Leaving out what is the user's ----

/** Addresses, names in paths and long identifiers say who somebody is, not what went wrong. native/Faults.swift has the same list */
const personal: ReadonlyArray<readonly [RegExp, string]> = [
  [/\b[a-z][a-z0-9+.-]*:\/\/[^\s"'`<>)\]]+/gi, "<url>"],
  [/[^\s"'`<>@]+@[^\s"'`<>@]+\.[a-z]{2,}/gi, "<email>"],
  [/\b\d{1,3}(?:\.\d{1,3}){3}(?::\d+)?\b/g, "<ip>"],
  [/\/(Users|home)\/[^/\s"'`]+/g, "/$1/<user>"],
  [/\b(?=[\w-]*\d)[\w-]{16,}/g, "<id>"],
]
export const scrub = (text: string, most = 500): string => {
  const clean = personal.reduce((s, [what, instead]) => s.replace(what, instead), text.slice(0, 4 * most))
  return clean.length > most ? `${clean.slice(0, most)}…` : clean
}

// ---- Reading an error ----

const tail = (path: string) => path.replace(/[?#].*$/, "").split("/").at(-1)!
/** V8 writes "    at name (file:1:2)", JavaScriptCore "name@file:1:2" */
export const frames = (stack: unknown): ReadonlyArray<Frame> => {
  if (typeof stack !== "string") return []
  const out: Frame[] = []
  for (const line of stack.split("\n")) {
    const v8 = /^\s*at (?:(.*?) \()?(.*?):(\d+):(\d+)\)?$/.exec(line), jsc = v8 ?? /^(?:(.*?)@)?(.*?):(\d+):(\d+)$/.exec(line.trim())
    if (jsc) out.push({ ...(jsc[1] && { name: scrub(jsc[1], 100) }), file: scrub(tail(jsc[2]), 100), line: Number(jsc[3]), column: Number(jsc[4]) })
    if (out.length === 30) break
  }
  return out
}

const described = (error: unknown): Pick<Fault, "name" | "message" | "stack"> => {
  try { return read(error) } catch { return { name: "Unreadable", message: "an error that throws when looked at", stack: [] } }
}
const read = (error: unknown): Pick<Fault, "name" | "message" | "stack"> => {
  if (typeof error === "object" && error !== null) {
    const { _tag, name = error.constructor?.name ?? "Object", message = "", stack } = error as Record<string, unknown>
    return {
      name: scrub(String(_tag ?? name), 100),
      message: scrub(String(message)),
      stack: frames(stack),
    }
  }
  return { name: typeof error, message: scrub(String(error)), stack: [] }
}

// ---- Reporting ----

export type Sink = (fault: Fault, error: unknown) => void
const print: Sink = ({ kind, name, message, where, stack }) =>
  console.error(`${kind} fault: ${name}: ${message}${where ? ` (${where.control}${where.id ? `#${where.id}` : ""}${where.property ? `.${where.property}` : ""})` : ""}`
    + stack.slice(0, 8).map((f) => `\n  ${f.name ?? "?"} ${f.file}:${f.line}:${f.column}`).join(""))

let sink: Sink | undefined
/** Where faults go, besides the console. The platform's entry file sets it */
export const sendFaultsTo = (to: Sink | undefined) => { sink = to; seen.clear() }

const seen = new Map<string, number>()
const places = new WeakMap<object, Where>()
/** Remembers where an error came from while it is still on its way up. The innermost place wins */
export const locate = (error: unknown, where: Where) => {
  if (typeof error === "object" && error !== null && !places.has(error)) places.set(error, where)
}

/** Reports an unexpected error. Never throws: it is called where nobody is left to catch anything */
export const fault = (kind: FaultKind, error: unknown, at?: Where): void => {
  try {
    const { name, message, stack } = described(error)
    const place = at ?? (typeof error === "object" && error !== null ? places.get(error) : undefined)
    const where = place && { control: place.control, ...(place.id && { id: scrub(place.id, 100) }), ...(place.property && { property: place.property }) }
    const top = stack[0], same = [kind, name, message, where?.control, where?.property, top?.file, top?.line, top?.column].join("|")
    // Something that breaks on every frame must not send thousands of reports; neither must an app where everything breaks
    const count = (seen.get(same) ?? 0) + 1
    if (count === 1 && seen.size >= 50) return
    seen.set(same, count)
    if (!Number.isInteger(Math.log10(count))) return
    const one: Fault = { from: "js", kind, name, message, stack, ...(where && { where }), count }
    print(one, error)
    sink?.(one, error)
  } catch { /* a report that cannot be made is lost; the app goes on */ }
}

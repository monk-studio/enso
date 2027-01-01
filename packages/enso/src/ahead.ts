// On iOS, JS does not wait for the system to get the app ready: it starts on a thread of its own meanwhile (see native/Bridge.swift).
// Until there is a window it must not touch what belongs to the main thread, so whatever it asks of Swift is written down here, and done in the same order once there is one.

type Native = Record<string, any>

/** Stands in for the number of a timer or a request that has not started yet */
class Stand { real: unknown }
const real = (x: unknown) => (x instanceof Stand ? x.real : x)

/** These give an answer JS cannot go on without, or have to be there for the one that does. Swift can do them on any thread */
const atOnce = new Set(["blank", "env", "load", "save", "loadSecret", "saveSecret", "loadKept", "saveKept", "resource", "words", "about", "fileUrl", "now", "log", "report"])

/** The bridge to use from now on, and what to call when there is a window. `own` are the functions the app has added in Swift, and `early` the ones of those that answer at once */
export const ahead = (native: Native, own: ReadonlyArray<string>, early: ReadonlyArray<string> = []): { readonly bridge: Native; readonly arrive: () => void } => {
  let waiting: Array<() => void> | undefined = []
  const bridge: Native = { ...native }, unheard = new Set<string>()
  for (const name in native) {
    const call = native[name]
    if (typeof call !== "function" || atOnce.has(name) || early.includes(name)) continue
    if (own.includes(name)) {
      bridge[name] = (...args: unknown[]) => { waiting!.push(() => { if (call(...args.map(real)) !== undefined) unheard.add(name) }) }
      continue
    }
    bridge[name] = (...args: unknown[]) => {
      const stand = new Stand()
      waiting!.push(() => { stand.real = call(...args.map(real)) })
      return stand
    }
  }
  // JS can have the node right away; what it stands for is made later
  bridge.create = (type: string) => {
    const node = native.blank()
    waiting!.push(() => native.make(node, type))
    return node
  }
  return {
    bridge,
    arrive: () => {
      // Doing one can lead to more, which then come last
      for (const work of waiting!) work()
      waiting = undefined
      // From here on straight to Swift. Only a number can still have its stand
      for (const name in native) bridge[name] = native[name]
      for (const name of ["clearTimer", "cancelHttp", "cancelFetch"]) bridge[name] = (it: unknown) => native[name](real(it))
      // Otherwise JS would have gone on without, which is hard to find
      if (unheard.size) throw new Error(`${[...unheard].join(", ")}: JS asked before there was a window, and so never got the answer. Expose it with expose.atOnce in Swift, and let it work on any thread; or let it return nothing`)
    },
  }
}

const g = globalThis as any
if (g.__native?.own) {
  const { bridge, arrive } = ahead(g.__native, g.__native.own, g.__native.early)
  g.__native.onWindow(arrive)
  g.__native = bridge
}

// JavaScriptCore is only the language, without the globals a browser has; this adds the few that Effect and signals need.
const g = globalThis as any
const native = g.__native
g.setTimeout ??= (f: () => void, ms = 0) => native.setTimer(f, ms)
g.clearTimeout ??= (id: number) => native.clearTimer(id)
g.setInterval ??= (f: () => void, ms = 0) => {
  const handle = { id: 0 }
  const loop = () => { handle.id = native.setTimer(() => { loop(); f() }, ms) }
  loop()
  return handle
}
g.clearInterval ??= (handle: { id: number }) => native.clearTimer(handle.id)
g.queueMicrotask ??= (f: () => void) => void Promise.resolve().then(f)
g.reportError ??= (e: unknown) => native.log(`error: ${e instanceof Error ? `${e.message}\n${e.stack}` : e}`)
g.performance ??= { now: () => native.now(), timeOrigin: Date.now() }
const print = (...args: unknown[]) => native.log(args.map(String).join(" "))
g.console = { log: print, info: print, debug: print, warn: print, error: print, trace: print, group: print, groupCollapsed: print, groupEnd: () => {} }
export {}

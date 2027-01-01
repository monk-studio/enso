// Drivers for the real app: start the test build and talk to it in JSON, one message per line (see native/Driver.swift and native/PhoneDriver.swift).

import { execFile, spawn } from "node:child_process"
import { once } from "node:events"
import { createServer, type Socket } from "node:net"
import { join } from "node:path"
import type { Readable, Writable } from "node:stream"
import { promisify } from "node:util"
import { type Driver, flatten, type Node } from "./testing.js"

export interface NativeDriver extends Driver {
  /** pane: capture the frontmost dialog instead of the main window */
  shot(path: string, pane?: boolean): Promise<void>
  /** Puts the mouse at this point in the window and leaves it there */
  point(x: number, y: number): Promise<void>
  /** Types key by key like a person; \r is Return */
  keys(id: string, text: string): Promise<void>
  /** Looks that the control tree does not show: how far it is scaled, the icon's color, how many frames an animated image has played, how thick the progress bar is, how many animations are running */
  look(id: string): Promise<{ readonly scale: number; readonly moving: number; /** What the key that ends typing in an input says */ readonly submit?: string; /** tvOS: how wide and high the focus has it drawn */ readonly drawn?: readonly number[]; readonly dimmed?: boolean; /** tvOS: how much is left to see at the top and the bottom of what scrolls */ readonly edges?: readonly number[]; readonly tint?: string; readonly frames?: number; /** Whether the image is in the screen's own color format; if not, scrolling has to convert it on the main thread */ readonly suited?: boolean; readonly thick?: number }>
  /** Checks the app registered itself, such as the real state of its audio device */
  ask(name: string): Promise<any>
  /** Quits normally, running all the cleanup */
  quit(): Promise<void>
  scrollBench(id: string, frames: number, step: number): Promise<{ work: number[]; gaps: number[]; refresh: number }>
  /** Opens the app with this address */
  open(url: string): Promise<void>
  /** What the app printed; JS exceptions and layout warnings all end up here */
  readonly logs: string[]
}

/** Talks to an app that is already running. ended: it is gone for good; leave: lets it go */
const talk = (from: Readable, to: Writable, ended: Promise<unknown>, leave: () => void, shoot?: (path: string) => Promise<unknown>): NativeDriver => {
  to.on("error", () => {}) // it quit in the middle of a command: whoever waits for the answer hears about it below
  const waiting = new Map<number, { resolve: (v: any) => void; reject: (e: Error) => void }>()
  const logs: string[] = []
  void (async () => {
    let rest = ""
    for await (const chunk of from.setEncoding("utf8")) {
      const lines = (rest + chunk).split("\n")
      rest = lines.pop()!
      for (const line of lines) {
        if (!line.startsWith("@{")) { logs.push(line); continue } // the brace matters: a line of a JS stack may start with "@" too
        const { seq, value, error } = JSON.parse(line.slice(1))
        const call = waiting.get(seq)
        waiting.delete(seq)
        if (error) call?.reject(new Error(error))
        else call?.resolve(value)
      }
    }
  })().catch(() => {}).finally(() => { for (const call of waiting.values()) call.reject(new Error(`App exited. Log: ${logs.join("\n")}`)) })

  let seq = 0
  const send = <A = void>(name: string, args: object = {}) =>
    new Promise<A>((resolve, reject) => {
      waiting.set(++seq, { resolve, reject })
      to.write(`${JSON.stringify({ seq, do: name, ...args })}\n`)
    })
  return {
    logs,
    // Every look at the control tree also checks for clipped text: for a dialog that opens and closes again, checking at the end is too late
    tree: async () => {
      const tree = await send<Node>("tree")
      for (const node of flatten(tree)) if (node.cut) { const line = `text is clipped: ${node.id ?? node.text}`; if (!logs.includes(line)) logs.push(line) }
      return tree
    },
    press: (id) => send("press", { id }),
    click: (id) => send("click", { id }),
    hover: (id, value) => send("hover", { id, value }),
    menu: (id, title) => send("menu", { id, title }),
    items: (id) => send<string[]>("items", { id }),
    choose: (id, title) => send("choose", { id, title }),
    slide: (id, value) => send("slide", { id, value }),
    scrub: (id, value) => send("scrub", { id, value }),
    release: () => send("release"),
    look: (id) => send("look", { id }),
    type: (id, text) => send("type", { id, text }),
    point: (x, y) => send("point", { x, y }),
    keys: (id, text) => send("keys", { id, text }),
    ask: (name) => send("ask", { name }),
    quit: async () => { await send("quit").catch(() => {}); await ended },
    grab: (id) => send("grab", { id }),
    pull: (to, within) => send("pull", { to, within }),
    drop: () => send("drop"),
    escape: () => send("escape"),
    dismiss: () => send("dismiss"),
    scroll: (id, y) => send("scroll", { id, y }),
    search: (text) => send("search", { text }),
    focus: (id) => send("focus", { id }),
    remote: (key) => send("remote", { key }),
    back: () => send("back"),
    forward: () => send("forward"),
    command: (name) => send("command", { name }),
    resize: (width, height) => send("resize", { width, height }),
    shot: async (path, pane) => { await (shoot?.(path) ?? send("shot", { path, pane })) },
    scrollBench: (id, frames, step) => send("scroll-bench", { id, frames, step }),
    swipe: (id, title) => send("swipe", { id, title }),
    lift: (id, height) => send("lift", { id, height }),
    tell: (id, handler, value = null) => send("tell", { id, handler, value }),
    open: (url) => send("open", { url }),
    refresh: (id) => send("refresh", { id }),
    close: async () => { leave(); await ended },
  }
}

export const nativeDriver = async (app: string, env: Record<string, string> = {}, args: ReadonlyArray<string> = []): Promise<NativeDriver> => {
  // After a crash macOS asks whether to reopen the windows, and nothing runs until someone answers. Not here
  const child = spawn(app, [...args, "-ApplePersistenceIgnoreState", "YES"], { stdio: ["pipe", "pipe", "ignore"], env: { ...process.env, ...env } })
  const exited = new Promise<void>((done) => child.once("exit", () => done()))
  await once(child, "spawn")
  return talk(child.stdout, child.stdin, exited, () => child.stdin.end())
}

const call = promisify(execFile)
/** The same on an iOS or tvOS simulator, which has to be running. app is the .app folder; it is installed again each time, so it is always the one just built */
export const phoneDriver = async (app: string, simulator: string, env: Record<string, string> = {}, args: ReadonlyArray<string> = []): Promise<NativeDriver> => {
  const id = (await call("plutil", ["-extract", "CFBundleIdentifier", "raw", join(app, "Info.plist")])).stdout.trim()
  await call("xcrun", ["simctl", "install", simulator, app])
  const server = createServer()
  await new Promise<void>((ready) => server.listen(0, "127.0.0.1", ready))
  const { port } = server.address() as { port: number }
  const late = new AbortController()
  const arrived = once(server, "connection", { signal: AbortSignal.any([late.signal, AbortSignal.timeout(Number(process.env.TEST_TIMEOUT ?? 60_000))]) })
  arrived.catch(() => {})
  const inside = Object.fromEntries(Object.entries({ ...env, DRIVER_PORT: String(port) }).map(([key, value]) => [`SIMCTL_CHILD_${key}`, value]))
  const { stdout } = await call("xcrun", ["simctl", "launch", "--terminate-running-process", simulator, id, ...args], { env: { ...process.env, ...inside } })
  // What runs in a simulator is a process of this Mac: one that dies while starting is told at once, instead of waited for
  const pid = Number(stdout.trim().split(" ").pop()), pulse = setInterval(() => {
    try { process.kill(pid, 0) } catch { late.abort(new Error("The app stopped while it was starting; Console has its crash report")) }
  }, 500)
  try {
    const [line] = await arrived as [Socket]
    return talk(line, line, new Promise((done) => line.once("close", done)), () => line.end(), (path) => call("xcrun", ["simctl", "io", simulator, "screenshot", path]))
  } catch (cause) { throw late.signal.aborted ? late.signal.reason : cause } finally { clearInterval(pulse); server.close() }
}

/** What the app's own tests start: the Mac app, or the one in a simulator if SIMULATOR says which. xcode/test-mac.sh and xcode/test-ios.sh set both */
export const appDriver = (app: string, env: Record<string, string> = {}, args: ReadonlyArray<string> = []): Promise<NativeDriver> => {
  const simulator = process.env.SIMULATOR
  return simulator ? phoneDriver(app, simulator, env, args) : nativeDriver(app, env, args)
}

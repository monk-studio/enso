// Driver for the real app: starts the test build and talks to it in JSON, one message per line (see native/Driver.swift).

import { spawn } from "node:child_process"
import { once } from "node:events"
import { type Driver, flatten, type Node } from "./testing"

export interface NativeDriver extends Driver {
  /** pane: capture the frontmost dialog instead of the main window */
  shot(path: string, pane?: boolean): Promise<void>
  /** Puts the mouse at this point in the window and leaves it there */
  point(x: number, y: number): Promise<void>
  /** Types key by key like a person; \r is Return */
  keys(id: string, text: string): Promise<void>
  /** Looks that the control tree does not show: how far it is scaled, the icon's color, how many frames an animated image has played, how thick the progress bar is, how many animations are running */
  look(id: string): Promise<{ readonly scale: number; readonly moving: number; readonly tint?: string; readonly frames?: number; /** Whether the image is in the screen's own color format; if not, scrolling has to convert it on the main thread */ readonly suited?: boolean; readonly thick?: number }>
  /** Checks the app registered itself, such as the real state of its audio device */
  ask(name: string): Promise<any>
  /** Quits normally, running all the cleanup */
  quit(): Promise<void>
  scrollBench(id: string, frames: number, step: number): Promise<{ work: number[]; gaps: number[]; refresh: number }>
  /** What the app printed; JS exceptions and layout warnings all end up here */
  readonly logs: string[]
}

export const nativeDriver = async (app: string, env: Record<string, string> = {}, args: ReadonlyArray<string> = []): Promise<NativeDriver> => {
  const child = spawn(app, args, { stdio: ["pipe", "pipe", "ignore"], env: { ...process.env, ...env } })
  const exited = new Promise<void>((done) => child.once("exit", () => done()))
  child.stdin.on("error", () => {}) // it quit in the middle of a command: whoever waits for the answer hears about it below
  await once(child, "spawn")
  const waiting = new Map<number, { resolve: (v: any) => void; reject: (e: Error) => void }>()
  const logs: string[] = []
  void (async () => {
    let rest = ""
    for await (const chunk of child.stdout.setEncoding("utf8")) {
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
    for (const call of waiting.values()) call.reject(new Error(`App exited. Log: ${logs.join("\n")}`))
  })()

  let seq = 0
  const send = <A = void>(name: string, args: object = {}) =>
    new Promise<A>((resolve, reject) => {
      waiting.set(++seq, { resolve, reject })
      child.stdin.write(`${JSON.stringify({ seq, do: name, ...args })}\n`)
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
    quit: async () => { await send("quit").catch(() => {}); await exited },
    grab: (id) => send("grab", { id }),
    pull: (to, within) => send("pull", { to, within }),
    drop: () => send("drop"),
    escape: () => send("escape"),
    dismiss: () => send("dismiss"),
    scroll: (id, y) => send("scroll", { id, y }),
    search: (text) => send("search", { text }),
    back: () => send("back"),
    forward: () => send("forward"),
    command: (name) => send("command", { name }),
    resize: (width, height) => send("resize", { width, height }),
    shot: (path, pane) => send("shot", { path, pane }),
    scrollBench: (id, frames, step) => send("scroll-bench", { id, frames, step }),
    close: async () => { child.stdin.end(); await exited },
  }
}

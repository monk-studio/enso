// 真 App 版的 Driver：启动测试版 App，用一行一条的 JSON 跟它对话（见 native/Driver.swift）。

import { type Driver, flatten, type Node } from "./testing"

export interface NativeDriver extends Driver {
  /** pane：拍最前面的弹窗，而不是主窗口 */
  shot(path: string, pane?: boolean): Promise<void>
  /** 把鼠标放在窗口里的这个位置，之后不动 */
  point(x: number, y: number): Promise<void>
  /** 像人一样逐个按键输入，\r 是回车 */
  keys(id: string, text: string): Promise<void>
  /** 控件树里没有的样子：放大了多少、图标的颜色、动图播了几帧、进度条有多粗、有几个动画在跑 */
  look(id: string): Promise<{ readonly scale: number; readonly moving: number; readonly tint?: string; readonly frames?: number; /** 图是不是屏幕自己的颜色格式；不是的话滚动时要在主线程上换 */ readonly suited?: boolean; readonly thick?: number }>
  /** App 自己登记的检查项，比如声音设备的真实状态 */
  ask(name: string): Promise<any>
  /** 正常退出，走完收尾 */
  quit(): Promise<void>
  scrollBench(id: string, frames: number, step: number): Promise<{ work: number[]; gaps: number[]; refresh: number }>
  /** App 打印的日志；JS 异常和布局警告都在这里 */
  readonly logs: string[]
}

export const nativeDriver = async (app: string, env: Record<string, string> = {}, args: ReadonlyArray<string> = []): Promise<NativeDriver> => {
  const child = Bun.spawn([app, ...args], { stdin: "pipe", stdout: "pipe", stderr: "ignore", env: { ...process.env, ...env } })
  const waiting = new Map<number, { resolve: (v: any) => void; reject: (e: Error) => void }>()
  const logs: string[] = []
  void (async () => {
    let rest = ""
    const decoder = new TextDecoder()
    for await (const chunk of child.stdout) {
      const lines = (rest + decoder.decode(chunk, { stream: true })).split("\n")
      rest = lines.pop()!
      for (const line of lines) {
        if (!line.startsWith("@")) { logs.push(line); continue }
        const { seq, value, error } = JSON.parse(line.slice(1))
        const call = waiting.get(seq)
        waiting.delete(seq)
        if (error) call?.reject(new Error(error))
        else call?.resolve(value)
      }
    }
    for (const call of waiting.values()) call.reject(new Error(`App 退出了。日志：${logs.join("\n")}`))
  })()

  let seq = 0
  const send = <A = void>(name: string, args: object = {}) =>
    new Promise<A>((resolve, reject) => {
      waiting.set(++seq, { resolve, reject })
      child.stdin.write(`${JSON.stringify({ seq, do: name, ...args })}\n`)
      child.stdin.flush()
    })
  return {
    logs,
    // 每次看控件树都顺便看有没有字被切掉：弹窗开一下就关的，最后再查就晚了
    tree: async () => {
      const tree = await send<Node>("tree")
      for (const node of flatten(tree)) if (node.cut) { const line = `字被切掉了：${node.id ?? node.text}`; if (!logs.includes(line)) logs.push(line) }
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
    quit: async () => { await send("quit").catch(() => {}); await child.exited },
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
    close: async () => { child.stdin.end(); await child.exited },
  }
}

// 测试用的系统能力。数据库是真的 SQLite（bun 自带的），文件和网络状态在内存里。只给测试用，别的代码不要引用。

import { Database as Sqlite } from "bun:sqlite"
import { Effect, Layer } from "effect"
import { FetchHttp } from "./fetch-http"
import { type Cell, Database, DatabaseFailure, Files, HttpFailure, inMemory, Network, type NetworkPath, type Note, Notifier, Pictures, type Product, Secrets, Shell, Shop, ShopFailure, type Sql, Storage } from "./system"

/** 在后台做完再回话，和真的一样不是当场就有 */
const later = Effect.promise(() => new Promise<void>((done) => setImmediate(done)))

export const memoryDatabase = (open = new Map<string, Sqlite>()) => {
  const of = (name: string) => {
    if (!open.has(name)) { const db = new Sqlite(":memory:"); db.run("PRAGMA foreign_keys = ON"); open.set(name, db) }
    return open.get(name)!
  }
  const under = (name: string) => [...open.keys()].filter((n) => n === name || n.startsWith(`${name}/`))
  return Layer.succeed(Database, {
    run: (name, work) => Effect.andThen(later, Effect.try({
      try: () => {
        const db = of(name)
        return db.transaction((all: ReadonlyArray<Sql>) => all.map(({ sql, args = [], each = [args] }) => each.flatMap((a) => db.query(sql).values(...a as Cell[]) as Cell[][])))(work)
      },
      catch: (e) => new DatabaseFailure({ detail: String(e) }),
    })),
    drop: (name) => Effect.andThen(later, Effect.sync(() => under(name).forEach((n) => { open.get(n)!.close(); open.delete(n) }))),
    size: (name) => Effect.andThen(later, Effect.sync(() => under(name).reduce((all, n) => all + (open.get(n)!.query("SELECT page_count * page_size FROM pragma_page_count, pragma_page_size").values()[0][0] as number), 0))),
  })
}

export const memoryFiles = (files = new Map<string, Uint8Array>()) => {
  const under = (path: string) => [...files.keys()].filter((f) => f === path || f.startsWith(`${path}/`))
  return Layer.succeed(Files, {
    fetch: ({ urls, headers }, to) => Effect.tryPromise({
      try: async (signal) => {
        const parts: Uint8Array[] = []
        let type = ""
        for (const url of urls) {
          const answer = await fetch(url, { headers, signal })
          type ||= answer.headers.get("content-type") ?? ""
          if (!answer.ok) return { status: answer.status, bytes: 0, type }
          parts.push(await answer.bytes())
        }
        const whole = new Uint8Array(Buffer.concat(parts))
        if (signal.aborted) throw new Error("cancelled") // 取消了的，刚好取完也不留下
        files.set(to, whole)
        return { status: 200, bytes: whole.length, type }
      },
      catch: (e) => new HttpFailure({ detail: String(e) }),
    }),
    move: (from, to) => Effect.andThen(later, Effect.sync(() => { const it = files.get(from); if (it) { files.delete(from); files.set(to, it) } })),
    remove: (path) => Effect.andThen(later, Effect.sync(() => under(path).forEach((f) => files.delete(f)))),
    size: (path) => Effect.andThen(later, Effect.sync(() => under(path).reduce((n, f) => n + files.get(f)!.length, 0))),
    url: (path) => `memory:/${path}`,
  })
}

/** 可以随时拔掉的网线 */
export class FakeNetwork {
  private readonly heard = new Set<(path: NetworkPath) => void>()
  constructor(private path: NetworkPath = { on: true, via: "wifi" }) {}
  set(path: NetworkPath) { this.path = path; for (const tell of [...this.heard]) tell(path) }
  readonly layer = Layer.succeed(Network, { listen: (heard) => { this.heard.add(heard); heard(this.path); return () => this.heard.delete(heard) } })
}

/** 剪贴板里有什么、打开过哪些网址；系统自己取图片时会带什么请求头 */
export class FakeShell {
  copied: string | undefined
  readonly opened: string[] = []
  headers: (url: string) => Readonly<Record<string, string>> = () => ({})
  readonly layer = Layer.succeed(Shell, {
    about: { device: "Test Mac", version: "1.0", build: "7", system: "macOS 99.0" },
    copy: (text) => { this.copied = text }, open: (url) => { this.opened.push(url) }, dress: (headers) => { this.headers = headers },
  })
}

/** 发出去的通知；用户不让发，就一条也没有 */
export class FakeNotifier {
  readonly sent: Note[] = []
  allows = true
  readonly layer = Layer.succeed(Notifier, { allowed: Effect.sync(() => this.allows), show: (note) => { if (this.allows) this.sent.push(note) } })
}
/** 留着的图占多少 */
export class FakePictures {
  bytes = 2_500_000
  readonly layer = Layer.succeed(Pictures, { size: Effect.sync(() => this.bytes), clear: Effect.sync(() => { this.bytes = 0 }) })
}
/** 假的商店：最贵的那样会取消，中间的买不成，别的一买就成 */
export class FakeShop {
  goods: ReadonlyArray<Product> = [["3", "Big Tip", 9.99], ["1", "Small Tip", 0.99], ["2", "Medium Tip", 4.99]].map(([n, name, amount]) =>
    ({ id: `com.monk_studio.jellyfin_music.donation_${n}`, name: name as string, detail: `${name} for the developer`, price: `$${amount}`, amount: amount as number }))
  readonly past: string[] = []
  reviews = 0
  private readonly heard = new Set<(id: string) => void>()
  /** 别处买的，现在才到 */
  arrive(id: string) { this.past.push(id); for (const tell of [...this.heard]) tell(id) }
  readonly layer = Layer.succeed(Shop, {
    products: (ids) => Effect.delay(Effect.suspend(() => (this.goods.length ? Effect.succeed(this.goods.filter((g) => ids.includes(g.id))) : Effect.fail(new ShopFailure({ detail: "The store is closed" })))), 20),
    buy: (id) => Effect.delay(Effect.suspend(() => {
      if (id.endsWith("3")) return Effect.succeed("cancelled" as const)
      if (id.endsWith("2")) return Effect.fail(new ShopFailure({ detail: "Card declined" }))
      this.past.push(id)
      return Effect.succeed("bought" as const)
    }), 20),
    listen: (tell) => { this.heard.add(tell); return () => this.heard.delete(tell) },
    bought: Effect.sync(() => [...this.past]), review: () => { this.reviews++ },
  })
}

/** 一台假的电脑：盘上有什么、网通不通都看得到，关了 App 再开还是这些 */
export const computer = () => {
  const disk = new Map<string, string>(), vault = new Map<string, string>(), databases = new Map<string, Sqlite>(), files = new Map<string, Uint8Array>(), network = new FakeNetwork(), shell = new FakeShell(), notifier = new FakeNotifier(), pictures = new FakePictures(), shop = new FakeShop()
  return { disk, vault, databases, files, network, shell, notifier, pictures, shop, layer: Layer.mergeAll(notifier.layer, pictures.layer, shop.layer, FetchHttp, Layer.succeed(Storage, inMemory(disk)), Layer.succeed(Secrets, inMemory(vault)), memoryDatabase(databases), memoryFiles(files), network.layer, shell.layer) }
}

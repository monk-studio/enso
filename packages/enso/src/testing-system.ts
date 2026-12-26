// System capabilities for tests. The database is real SQLite (built into Node); files and network state live in memory. Tests only: no other code should import this.

import { DatabaseSync as Sqlite } from "node:sqlite"
import { Effect, Layer } from "effect"
import { FetchHttp } from "./fetch-http"
import { Bundled, type Cell, Cloud, Database, DatabaseFailure, Defaults, Files, HttpFailure, inMemory, Network, type NetworkPath, type Note, Notifier, Pictures, type Plain, type Product, Secrets, Shell, Shop, ShopFailure, type Sql, Storage } from "./system"

/** Works in the background and answers later, never on the spot, just like the real one */
const later = Effect.promise(() => new Promise<void>((done) => setImmediate(done)))

/** Rows as lists of cells, in the order of the columns */
const prepare = (db: Sqlite, sql: string) => {
  const statement = db.prepare(sql)
  statement.setReturnArrays(true)
  return (args: ReadonlyArray<Cell>) => statement.all(...args) as unknown as Cell[][]
}
/** All of it or nothing */
const together = (db: Sqlite, work: ReadonlyArray<Sql>) => {
  db.exec("BEGIN")
  try {
    const rows = work.map(({ sql, args = [], each = [args] }) => each.flatMap(prepare(db, sql)))
    db.exec("COMMIT")
    return rows
  } catch (e) { db.exec("ROLLBACK"); throw e }
}

export const memoryDatabase = (open = new Map<string, Sqlite>()) => {
  const of = (name: string) => {
    if (!open.has(name)) { const db = new Sqlite(":memory:"); db.exec("PRAGMA foreign_keys = ON"); open.set(name, db) }
    return open.get(name)!
  }
  const under = (name: string) => [...open.keys()].filter((n) => n === name || n.startsWith(`${name}/`))
  return Layer.succeed(Database, {
    run: (name, work) => Effect.andThen(later, Effect.try({
      try: () => together(of(name), work),
      catch: (e) => new DatabaseFailure({ detail: String(e) }),
    })),
    drop: (name) => Effect.andThen(later, Effect.sync(() => under(name).forEach((n) => { open.get(n)!.close(); open.delete(n) }))),
    size: (name) => Effect.andThen(later, Effect.sync(() => under(name).reduce((all, n) => all + (prepare(open.get(n)!, "SELECT page_count * page_size FROM pragma_page_count, pragma_page_size")([])[0][0] as number), 0))),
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
        if (signal.aborted) throw new Error("cancelled") // cancelled: even if it just finished, nothing is kept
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

/** A network cable you can pull at any time */
export class FakeNetwork {
  private readonly heard = new Set<(path: NetworkPath) => void>()
  constructor(private path: NetworkPath = { on: true, via: "wifi" }) {}
  set(path: NetworkPath) { this.path = path; for (const tell of [...this.heard]) tell(path) }
  readonly layer = Layer.succeed(Network, { listen: (heard) => { this.heard.add(heard); heard(this.path); return () => this.heard.delete(heard) } })
}

/** A copy, as every other store hands one out */
const values = (all: Map<string, Plain>) => ({
  load: (key: string) => (all.has(key) ? structuredClone<Plain>(all.get(key)!) : null),
  save: (key: string, value: Plain | null) => { if (value === null) all.delete(key); else all.set(key, structuredClone<Plain>(value)) },
})
/** iCloud's key-value store, and the user's other devices */
export class FakeCloud {
  readonly all = new Map<string, Plain>()
  private readonly heard = new Set<(first: boolean) => void>()
  /** Another device changed this; first says this one has only just got to know what is there */
  arrive(key: string, value: Plain | null, first = false) { values(this.all).save(key, value); for (const tell of [...this.heard]) tell(first) }
  readonly layer = Layer.succeed(Cloud, { ...values(this.all), listen: (heard) => { this.heard.add(heard); return () => { this.heard.delete(heard) } } })
}

/** What is on the clipboard, which URLs were opened, and which headers the system would send when it fetches images */
export class FakeShell {
  copied: string | undefined
  readonly opened: string[] = []
  readonly shared: string[] = []
  private waiting: string[] = []
  private readonly links = new Set<(url: string) => void>()
  /** Opens the app with this address */
  follow(url: string): void { if (this.links.size) for (const one of [...this.links]) one(url); else this.waiting.push(url) }
  readonly felt: string[] = []
  headers: (url: string) => Readonly<Record<string, string>> = () => ({})
  private readonly resting = new Set<() => void>()
  /** The app leaves the screen, as on iOS */
  rest(): void { for (const one of [...this.resting]) one() }
  readonly layer = Layer.succeed(Shell, {
    about: { device: "Test Mac", version: "1.0", build: "7", system: "macOS 99.0" },
    copy: (text) => { this.copied = text }, open: (url) => { this.opened.push(url) }, share: (what) => { this.shared.push(what) },
    links: (heard) => { this.links.add(heard); this.waiting.splice(0).forEach(heard); return () => { this.links.delete(heard) } }, dress: (headers) => { this.headers = headers },
    resting: (react) => { this.resting.add(react); return () => { this.resting.delete(react) } }, feel: (what) => { this.felt.push(what) },
  })
}

/** Notifications sent; none at all if the user does not allow them */
export class FakeNotifier {
  readonly sent: Note[] = []
  allows = true
  readonly layer = Layer.succeed(Notifier, { allowed: Effect.sync(() => this.allows), show: (note) => { if (this.allows) this.sent.push(note) } })
}
/** How much the kept pictures take up */
export class FakePictures {
  bytes = 2_500_000
  readonly layer = Layer.succeed(Pictures, { size: Effect.sync(() => this.bytes), clear: Effect.sync(() => { this.bytes = 0 }) })
}
/** A fake store: the most expensive item gets cancelled, the middle one fails, the rest succeed at once */
export class FakeShop {
  goods: ReadonlyArray<Product> = [["3", "Big Tip", 9.99], ["1", "Small Tip", 0.99], ["2", "Medium Tip", 4.99]].map(([n, name, amount]) =>
    ({ id: `com.monk_studio.jellyfin_music.donation_${n}`, name: name as string, detail: `${name} for the developer`, price: `$${amount}`, amount: amount as number }))
  readonly past: string[] = []
  reviews = 0
  private readonly heard = new Set<(id: string) => void>()
  /** Bought elsewhere, arriving only now */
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

/** A fake computer: what is on disk and whether the network is up are both visible, and they survive closing and reopening the app. bundled holds the text files that come with the app */
export const computer = (bundled: Readonly<Record<string, string>> = {}) => {
  const defaults = new Map<string, Plain>(), cloud = new FakeCloud()
  const disk = new Map<string, string>(), vault = new Map<string, string>(), databases = new Map<string, Sqlite>(), files = new Map<string, Uint8Array>(), network = new FakeNetwork(), shell = new FakeShell(), notifier = new FakeNotifier(), pictures = new FakePictures(), shop = new FakeShop()
  return { disk, defaults, cloud, vault, databases, files, network, shell, notifier, pictures, shop, layer: Layer.mergeAll(Layer.succeed(Defaults, values(defaults)), cloud.layer, Layer.succeed(Bundled, { read: (file) => bundled[file] ?? null }), notifier.layer, pictures.layer, shop.layer, FetchHttp, Layer.succeed(Storage, inMemory(disk)), Layer.succeed(Secrets, inMemory(vault)), memoryDatabase(databases), memoryFiles(files), network.layer, shell.layer) }
}

// Host for native: forwards the operations to Swift (see native/). A node is the NSView / UIView itself,
// wrapped by JavaScriptCore as an opaque object that lives as long as JS refers to it.

import "./native-env"
import { Effect, Fiber, Layer, type Scope } from "effect"
import { run } from "./core"
import { fault, sendFaultsTo } from "./faults"
import { Kit } from "./kit"
import { Mac } from "./mac"
import { Phone } from "./phone"
import { Host, type HostOps } from "./render"
import { Bundled, Cloud, Database, DatabaseFailure, Defaults, Files, Http, HttpFailure, Network, Notifier, Pictures, type Plain, type Purchase, Secrets, Shell, Shop, ShopFailure, Storage } from "./system"

interface Bridge {
  readonly platform: string
  readonly root: unknown
  readonly sidebar: unknown
  readonly front: unknown
  env(name: string): string | null
  create(type: string): unknown
  set(node: unknown, key: string, value: unknown): void
  insert(parent: unknown, child: unknown, before: unknown): void
  remove(node: unknown): void
  load(key: string): string | null
  save(key: string, value: string | null): void
  loadSecret(key: string): string | null
  saveSecret(key: string, value: string | null): void
  /** done(0, reason) means no answer came; bytes is then 1 if it took too long */
  http(method: string, url: string, headers: object, body: string | null, timeout: number, done: (status: number, body: string, headers: Record<string, string>, bytes: number) => void): number
  cancelHttp(id: number): void
  /** work and the answer are JSON; failure is done(null, reason) */
  database(name: string, work: string, done: (rows: string | null, why: string) => void): void
  databaseDrop(name: string, done: () => void): void
  databaseSize(name: string, done: (bytes: number) => void): void
  /** No answer is done(0, 0, reason) */
  fileFetch(urls: ReadonlyArray<string>, headers: object, to: string, done: (status: number, bytes: number, type: string) => void): number
  cancelFetch(id: number): void
  fileMove(from: string, to: string, done: () => void): void
  fileRemove(path: string, done: () => void): void
  fileSize(path: string, done: (bytes: number) => void): void
  fileUrl(path: string): string
  networkListen(heard: ((on: boolean, via: string) => void) | null): void
  about(): { readonly device: string; readonly version: string; readonly build: string; readonly system: string }
  /** The user's language, and the translations for it (JSON) */
  words(): readonly [language: string, words: string]
  copy(text: string): void
  openUrl(url: string): void
  share(what: string, from: string): void
  onLink(heard: (url: string) => void): void
  resource(file: string): string | null
  loadKept(cloud: boolean, key: string): Plain | null | undefined
  saveKept(cloud: boolean, key: string, value: Plain | null): void
  listenCloud(heard: (first: boolean) => void): void
  dress(headers: (url: string) => object): void
  notifyAllowed(done: (yes: boolean) => void): void
  notify(title: string, subtitle: string, image: string): void
  picturesSize(done: (bytes: number) => void): void
  picturesClear(done: () => void): void
  /** The answer is JSON; failure is done(null, reason) */
  shopProducts(ids: ReadonlyArray<string>, done: (products: string | null, why: string) => void): void
  shopBuy(id: string, done: (what: Purchase | null, why: string) => void): void
  shopBought(done: (ids: ReadonlyArray<string>) => void): void
  shopListen(heard: (id: string) => void): void
  shopReview(): void
  /** One fault, as JSON. Swift adds what it happened in, keeps it on disk and sends it */
  report(fault: string): void
  /** The app is about to quit; call done when everything is wrapped up */
  onQuit(react: (done: () => void) => void): void
  /** iOS only: the app went to the background */
  onRest?(react: () => void): void
  feel?(what: string): void
}
export const bridge = (globalThis as unknown as { __native: Bridge }).__native

sendFaultsTo((fault) => bridge.report(JSON.stringify(fault)))
// Swift hands over what a function it called has thrown
Object.assign(globalThis, { __fault: fault })

/** Runs the app with its services, and closes every Scope before it quits */
export const launch = <R, E, E2>(app: Effect.Effect<unknown, E, R | Scope.Scope>, services: Layer.Layer<R, E2>): void => {
  const fiber = run(app, services)
  bridge.onQuit((done) => { Effect.runFork(Fiber.interrupt(fiber).pipe(Effect.ensuring(Effect.sync(done)))) })
}

export const nativeOps: HostOps = {
  create: (type) => bridge.create(type),
  set: (node, key, value) => bridge.set(node, key, value),
  insert: (parent, child, before) => bridge.insert(parent, child, before ?? null),
  remove: (node) => bridge.remove(node),
}
export const NativeHost = Layer.succeed(Host, nativeOps)
/** What macOS and iOS both have */
const KitHost = Layer.merge(NativeHost, Layer.succeed(Kit, nativeOps))
export const MacHost = Layer.merge(KitHost, Layer.succeed(Mac, nativeOps))
export const PhoneHost = Layer.merge(KitHost, Layer.succeed(Phone, nativeOps))
const wait = <A>(start: (done: (value: A) => void) => void) => Effect.callback<A>((resume) => start((value) => resume(Effect.succeed(value))))
/** Something Swift reports to a single listener, for any number of them. What came while nobody listened goes to the first one */
const spread = <A>(start: (heard: (value: A) => void) => void) => {
  const all = new Set<(value: A) => void>()
  let started = false
  return (heard: (value: A) => void) => {
    all.add(heard)
    if (!started) { started = true; start((value) => { for (const one of [...all]) one(value) }) }
    return () => { all.delete(heard) }
  }
}
const kept = (cloud: boolean) => ({ load: (key: string) => bridge.loadKept(cloud, key) ?? null, save: (key: string, value: Plain | null) => bridge.saveKept(cloud, key, value) })
/** Network, storage, keychain, database, files, and a few small things the system does */
export const NativeSystem = Layer.mergeAll(
  Layer.succeed(Storage, { load: (key) => bridge.load(key), save: (key, value) => bridge.save(key, value) }),
  Layer.succeed(Secrets, { load: (key) => bridge.loadSecret(key), save: (key, value) => bridge.saveSecret(key, value) }),
  Layer.succeed(Defaults, kept(false)),
  Layer.sync(Cloud, () => ({ ...kept(true), listen: spread<boolean>((heard) => bridge.listenCloud(heard)) })),
  Layer.succeed(Bundled, { read: (file) => bridge.resource(file) }),
  Layer.succeed(Http, {
    send: ({ method, url, headers = {}, body, timeout = 10_000 }) => Effect.callback((resume) => {
      const id = bridge.http(method, url, headers, body ?? null, timeout, (status, text, headers, bytes) =>
        resume(status ? Effect.succeed({ status, body: text, bytes, headers }) : Effect.fail(new HttpFailure({ detail: text, late: bytes === 1 }))))
      return Effect.sync(() => bridge.cancelHttp(id))
    }),
  }),
  Layer.succeed(Database, {
    run: (name, work) => Effect.callback((resume) => {
      bridge.database(name, JSON.stringify(work), (rows, why) => resume(rows === null ? Effect.fail(new DatabaseFailure({ detail: why })) : Effect.succeed(JSON.parse(rows))))
    }),
    drop: (name) => wait<void>((done) => bridge.databaseDrop(name, done)),
    size: (name) => wait((done) => bridge.databaseSize(name, done)),
  }),
  Layer.succeed(Files, {
    fetch: ({ urls, headers = {} }, to) => Effect.callback((resume) => {
      const id = bridge.fileFetch(urls, headers, to, (status, bytes, type) => resume(status ? Effect.succeed({ status, bytes, type }) : Effect.fail(new HttpFailure({ detail: type }))))
      return Effect.sync(() => bridge.cancelFetch(id))
    }),
    move: (from, to) => wait<void>((done) => bridge.fileMove(from, to, done)),
    remove: (path) => wait<void>((done) => bridge.fileRemove(path, done)),
    size: (path) => wait((done) => bridge.fileSize(path, done)),
    url: (path) => bridge.fileUrl(path),
  }),
  Layer.sync(Shell, () => {
    const resting = new Set<() => void>()
    bridge.onRest?.(() => { for (const one of [...resting]) one() })
    return {
      about: bridge.about(), copy: (text: string) => bridge.copy(text), open: (url: string) => bridge.openUrl(url),
      share: (what: string, from = "") => bridge.share(what, from), links: spread<string>((heard) => bridge.onLink(heard)), dress: (headers: (url: string) => object) => bridge.dress(headers),
      resting: (react: () => void) => { resting.add(react); return () => { resting.delete(react) } }, feel: (what: string) => bridge.feel?.(what),
    }
  }),
  Layer.succeed(Notifier, { allowed: wait<boolean>((done) => bridge.notifyAllowed(done)), show: ({ title, subtitle, image = "" }) => bridge.notify(title, subtitle, image) }),
  Layer.succeed(Pictures, { size: wait<number>((done) => bridge.picturesSize(done)), clear: wait<void>((done) => bridge.picturesClear(done)) }),
  Layer.sync(Shop, () => {
    const heard = new Set<(id: string) => void>()
    let listening = false
    return {
      products: (ids) => Effect.callback((resume) => bridge.shopProducts(ids, (all, why) => resume(all === null ? Effect.fail(new ShopFailure({ detail: why })) : Effect.succeed(JSON.parse(all))))),
      buy: (id) => Effect.callback((resume) => bridge.shopBuy(id, (what, why) => resume(what === null ? Effect.fail(new ShopFailure({ detail: why })) : Effect.succeed(what)))),
      listen: (tell) => {
        heard.add(tell)
        if (!listening) { listening = true; bridge.shopListen((id) => { for (const one of [...heard]) one(id) }) }
        return () => { heard.delete(tell) }
      },
      bought: wait<ReadonlyArray<string>>((done) => bridge.shopBought(done)), review: () => bridge.shopReview(),
    }
  }),
  Layer.succeed(Network, { listen: (heard) => { bridge.networkListen((on, via) => heard({ on, via })); return () => bridge.networkListen(null) } }),
)

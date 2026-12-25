// 原生端的 Host：把几个操作转给 Swift（见 native/）。节点就是 NSView / UIView 本身，
// 由 JavaScriptCore 包成不透明对象，生命周期跟着 JS 的引用走。

import "./native-env"
import { Effect, Layer } from "effect"
import { Mac } from "./mac"
import { Host, type HostOps } from "./render"
import { Database, DatabaseFailure, Files, Http, HttpFailure, Network, Notifier, Pictures, type Purchase, Secrets, Shell, Shop, ShopFailure, Storage } from "./system"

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
  /** done(0, 原因) 是没得到回答；bytes 这时是 1 就是等太久了 */
  http(method: string, url: string, headers: object, body: string | null, timeout: number, done: (status: number, body: string, headers: Record<string, string>, bytes: number) => void): number
  cancelHttp(id: number): void
  /** work 和回答都是 JSON；没做成是 done(null, 原因) */
  database(name: string, work: string, done: (rows: string | null, why: string) => void): void
  databaseDrop(name: string, done: () => void): void
  databaseSize(name: string, done: (bytes: number) => void): void
  /** 没得到回答是 done(0, 0, 原因) */
  fileFetch(urls: ReadonlyArray<string>, headers: object, to: string, done: (status: number, bytes: number, type: string) => void): number
  cancelFetch(id: number): void
  fileMove(from: string, to: string, done: () => void): void
  fileRemove(path: string, done: () => void): void
  fileSize(path: string, done: (bytes: number) => void): void
  fileUrl(path: string): string
  networkListen(heard: ((on: boolean, via: string) => void) | null): void
  about(): { readonly device: string; readonly version: string; readonly build: string; readonly system: string }
  /** 用户的语言，和这种语言的译文（JSON） */
  words(): readonly [language: string, words: string]
  copy(text: string): void
  openUrl(url: string): void
  dress(headers: (url: string) => object): void
  notifyAllowed(done: (yes: boolean) => void): void
  notify(title: string, subtitle: string, image: string): void
  picturesSize(done: (bytes: number) => void): void
  picturesClear(done: () => void): void
  /** 回答是 JSON；没做成是 done(null, 原因) */
  shopProducts(ids: ReadonlyArray<string>, done: (products: string | null, why: string) => void): void
  shopBuy(id: string, done: (what: Purchase | null, why: string) => void): void
  shopBought(done: (ids: ReadonlyArray<string>) => void): void
  shopListen(heard: (id: string) => void): void
  shopReview(): void
  /** App 要退出了；收拾完调用 done */
  onQuit(react: (done: () => void) => void): void
}
export const bridge = (globalThis as unknown as { __native: Bridge }).__native

export const nativeOps: HostOps = {
  create: (type) => bridge.create(type),
  set: (node, key, value) => bridge.set(node, key, value),
  insert: (parent, child, before) => bridge.insert(parent, child, before ?? null),
  remove: (node) => bridge.remove(node),
}
export const NativeHost = Layer.succeed(Host, nativeOps)
/** macOS：跨端控件加上 Mac 专属控件 */
export const MacHost = Layer.mergeAll(NativeHost, Layer.succeed(Mac, nativeOps))
const wait = <A>(start: (done: (value: A) => void) => void) => Effect.callback<A>((resume) => start((value) => resume(Effect.succeed(value))))
/** 网络、存盘、钥匙串、数据库、文件，和系统的几件小事 */
export const NativeSystem = Layer.mergeAll(
  Layer.succeed(Storage, { load: (key) => bridge.load(key), save: (key, value) => bridge.save(key, value) }),
  Layer.succeed(Secrets, { load: (key) => bridge.loadSecret(key), save: (key, value) => bridge.saveSecret(key, value) }),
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
  Layer.sync(Shell, () => ({ about: bridge.about(), copy: (text: string) => bridge.copy(text), open: (url: string) => bridge.openUrl(url), dress: (headers: (url: string) => object) => bridge.dress(headers) })),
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

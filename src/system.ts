// 系统能力：网络、存盘、钥匙串、数据库、文件、通知、App Store。各端各自实现，测试里换成内存版（见 testing-system.ts）。

import { Context, Data, Effect } from "effect"

export interface HttpRequest {
  readonly method: "GET" | "POST" | "DELETE"
  readonly url: string
  readonly headers?: Readonly<Record<string, string>>
  readonly body?: string
  /** 毫秒 */
  readonly timeout?: number
}
/** 头的名字都是小写；bytes 是正文有多大 */
export interface HttpResponse {
  readonly status: number; readonly body: string; readonly bytes: number; readonly headers: Readonly<Record<string, string>>
  /** 正文看不懂时说一声，记日志的人要听；item 是看不懂的那一条 */
  readonly misread?: (why: string, item?: string) => void
}
/** 请求没得到回答：断网、服务器没开、超时。有回答但状态码不好不算。 */
export class HttpFailure extends Data.TaggedError("HttpFailure")<{ readonly detail: string; /** 是等太久了 */ readonly late?: boolean }> {}
/** 被中断时，正在进行的请求也会取消。 */
export class Http extends Context.Service<Http, {
  readonly send: (request: HttpRequest) => Effect.Effect<HttpResponse, HttpFailure>
}>()("enso/Http") {}

interface KeyValue {
  readonly load: (key: string) => string | null
  /** null 是删除 */
  readonly save: (key: string, value: string | null) => void
}
export class Storage extends Context.Service<Storage, KeyValue>()("enso/Storage") {}
/** 放令牌这类不能明文存盘的东西 */
export class Secrets extends Context.Service<Secrets, KeyValue>()("enso/Secrets") {}

// ---- 数据库 ----

export type Cell = string | number | null
/** 一句 SQL。给了 each 就每一组参数各做一遍 */
export interface Sql { readonly sql: string; readonly args?: ReadonlyArray<Cell>; readonly each?: ReadonlyArray<ReadonlyArray<Cell>> }
export type Rows = ReadonlyArray<ReadonlyArray<Cell>>
export class DatabaseFailure extends Data.TaggedError("DatabaseFailure")<{ readonly detail: string }> {}
/** 本地的 SQLite，一个名字一个文件，写了东西才有。在后台按先后顺序做，不卡界面。 */
export class Database extends Context.Service<Database, {
  /** 几句放在一个事务里，要么都成，要么都不成；返回每一句查到的行 */
  readonly run: (name: string, work: ReadonlyArray<Sql>) => Effect.Effect<ReadonlyArray<Rows>, DatabaseFailure>
  /** 连文件一起删掉。名字用 / 分层，给上面一层就是下面的全部 */
  readonly drop: (name: string) => Effect.Effect<void>
  /** 占多少字节；没有就是 0 */
  readonly size: (name: string) => Effect.Effect<number>
}>()("enso/Database") {}

// ---- 文件 ----

/** 存下来的东西是什么：服务器说的类型，没说就是空的 */
export interface Fetched { readonly status: number; readonly bytes: number; readonly type: string }
export interface Fetch { readonly urls: ReadonlyArray<string>; readonly headers?: Readonly<Record<string, string>> }
/** App 自己的一个文件夹。路径都是相对它的，用 / 分开，中间的文件夹自动建。 */
export class Files extends Context.Service<Files, {
  /** 下载到一个文件；几个网址就按顺序接成一个。状态码不好、断了、被中断，都不留下文件 */
  readonly fetch: (from: Fetch, to: string) => Effect.Effect<Fetched, HttpFailure>
  readonly move: (from: string, to: string) => Effect.Effect<void>
  /** 文件或者整个文件夹；本来就没有也算删好了 */
  readonly remove: (path: string) => Effect.Effect<void>
  /** 文件或者整个文件夹占多少字节 */
  readonly size: (path: string) => Effect.Effect<number>
  /** 能交给播放器和图片的地址 */
  readonly url: (path: string) => string
}>()("enso/Files") {}

// ---- 网络通不通 ----

/** via 是走的哪条路，换了 Wi-Fi、插了网线它就变 */
export interface NetworkPath { readonly on: boolean; readonly via: string }
export class Network extends Context.Service<Network, {
  /** 一开始说一次，之后每次变了再说 */
  readonly listen: (heard: (path: NetworkPath) => void) => () => void
}>()("enso/Network") {}

// ---- 这台电脑，和 App 自己 ----

export interface About { /** 这台电脑叫什么 */ readonly device: string; readonly version: string; readonly build: string; /** "macOS 26.1" */ readonly system: string }
export class Shell extends Context.Service<Shell, {
  readonly about: About
  /** 放到剪贴板里 */
  readonly copy: (text: string) => void
  /** 用默认的 App 打开一个网址 */
  readonly open: (url: string) => void
  /** 图片和声音是系统自己去取的；告诉它取这个网址要带什么请求头 */
  readonly dress: (headers: (url: string) => Readonly<Record<string, string>>) => void
}>()("enso/Shell") {}

// ---- 通知 ----

/** image 是图片的地址，和界面上的图片一样写 */
export interface Note { readonly title: string; readonly subtitle: string; readonly image?: string }
export class Notifier extends Context.Service<Notifier, {
  /** 能不能发。没问过用户就由系统去问 */
  readonly allowed: Effect.Effect<boolean>
  readonly show: (note: Note) => void
}>()("enso/Notifier") {}

// ---- 从网上取来的图，本机留着的那份 ----

export class Pictures extends Context.Service<Pictures, {
  /** 占多少字节 */
  readonly size: Effect.Effect<number>
  readonly clear: Effect.Effect<void>
}>()("enso/Pictures") {}

// ---- App Store ----

/** price 是按用户的地区写好的；amount 只用来排先后 */
export interface Product { readonly id: string; readonly name: string; readonly detail: string; readonly price: string; readonly amount: number }
/** later：还要等别人同意 */
export type Purchase = "bought" | "cancelled" | "later"
export class ShopFailure extends Data.TaggedError("ShopFailure")<{ readonly detail: string }> {}
export class Shop extends Context.Service<Shop, {
  readonly products: (ids: ReadonlyArray<string>) => Effect.Effect<ReadonlyArray<Product>, ShopFailure>
  readonly buy: (id: string) => Effect.Effect<Purchase, ShopFailure>
  /** 等同意的、上次没办完的，成了就说一声 */
  readonly listen: (heard: (id: string) => void) => () => void
  /** 以前买过哪些 */
  readonly bought: Effect.Effect<ReadonlyArray<string>>
  /** 请系统问用户要不要评分；问不问由系统定 */
  readonly review: () => void
}>()("enso/Shop") {}

export const inMemory = (from: Map<string, string> = new Map()): KeyValue => ({
  load: (key) => from.get(key) ?? null,
  save: (key, value) => { if (value === null) from.delete(key); else from.set(key, value) },
})

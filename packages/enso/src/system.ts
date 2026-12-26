// System capabilities: network, storage, keychain, database, files, notifications, App Store. Each platform implements its own; tests swap in in-memory ones (see testing-system.ts).

import { Context, Data, Effect } from "effect"

export interface HttpRequest {
  readonly method: "GET" | "POST" | "DELETE"
  readonly url: string
  readonly headers?: Readonly<Record<string, string>>
  readonly body?: string
  /** Milliseconds */
  readonly timeout?: number
}
/** Header names are all lowercase; bytes is the size of the body */
export interface HttpResponse {
  readonly status: number; readonly body: string; readonly bytes: number; readonly headers: Readonly<Record<string, string>>
  /** Report a body that makes no sense, for whoever keeps the log; item is the entry that could not be read */
  readonly misread?: (why: string, item?: string) => void
}
/** The request got no answer: offline, server down, timed out. An answer with a bad status code does not count. */
export class HttpFailure extends Data.TaggedError("HttpFailure")<{ readonly detail: string; /** It took too long */ readonly late?: boolean }> {}
/** Interrupting it also cancels the request in progress. */
export class Http extends Context.Service<Http, {
  readonly send: (request: HttpRequest) => Effect.Effect<HttpResponse, HttpFailure>
}>()("enso/Http") {}

interface KeyValue {
  readonly load: (key: string) => string | null
  /** null deletes */
  readonly save: (key: string, value: string | null) => void
}
export class Storage extends Context.Service<Storage, KeyValue>()("enso/Storage") {}
/** For things like tokens that must not be stored in plain text */
export class Secrets extends Context.Service<Secrets, KeyValue>()("enso/Secrets") {}

/** What a property list can hold */
export type Plain = string | number | boolean | ReadonlyArray<Plain> | { readonly [key: string]: Plain }
interface Kept { readonly load: (key: string) => Plain | null; /** null deletes */ readonly save: (key: string, value: Plain | null) => void }
/** The app's UserDefaults. Something new belongs in Storage; this is for what the app kept there before it was written with Enso */
export class Defaults extends Context.Service<Defaults, Kept>()("enso/Defaults") {}
/** A few small values that follow the user to their other devices, through iCloud. The app needs the key-value entitlement for it */
export class Cloud extends Context.Service<Cloud, Kept & {
  /** Another device changed something. first: this device has only just got to know what is in iCloud, so what it has itself may not be there yet */
  readonly listen: (heard: (first: boolean) => void) => () => void
}>()("enso/Cloud") {}
/** Text files that came with the app; null if there is none with this name */
export class Bundled extends Context.Service<Bundled, { readonly read: (file: string) => string | null }>()("enso/Bundled") {}

// ---- Database ----

export type Cell = string | number | null
/** One SQL statement. With each, it runs once per set of parameters */
export interface Sql { readonly sql: string; readonly args?: ReadonlyArray<Cell>; readonly each?: ReadonlyArray<ReadonlyArray<Cell>> }
export type Rows = ReadonlyArray<ReadonlyArray<Cell>>
export class DatabaseFailure extends Data.TaggedError("DatabaseFailure")<{ readonly detail: string }> {}
/** Local SQLite, one file per name, created on the first write. Runs in order in the background, so the UI never stalls. */
export class Database extends Context.Service<Database, {
  /** Several statements in one transaction: all or nothing. Returns the rows each one found */
  readonly run: (name: string, work: ReadonlyArray<Sql>) => Effect.Effect<ReadonlyArray<Rows>, DatabaseFailure>
  /** Deletes the file as well. Names are layered with /; giving an upper layer means everything below it */
  readonly drop: (name: string) => Effect.Effect<void>
  /** Size in bytes; 0 if it does not exist */
  readonly size: (name: string) => Effect.Effect<number>
}>()("enso/Database") {}

// ---- Files ----

/** What was stored: the type the server gave, or empty if it gave none */
export interface Fetched { readonly status: number; readonly bytes: number; readonly type: string }
export interface Fetch { readonly urls: ReadonlyArray<string>; readonly headers?: Readonly<Record<string, string>> }
/** A folder that belongs to the app. All paths are relative to it, separated by /, and folders in between are created as needed. */
export class Files extends Context.Service<Files, {
  /** Downloads into a file; several URLs are joined into one, in order. A bad status, a lost connection or an interruption leaves no file behind */
  readonly fetch: (from: Fetch, to: string) => Effect.Effect<Fetched, HttpFailure>
  readonly move: (from: string, to: string) => Effect.Effect<void>
  /** A file or a whole folder; if it never existed, that counts as deleted */
  readonly remove: (path: string) => Effect.Effect<void>
  /** Size of a file or a whole folder, in bytes */
  readonly size: (path: string) => Effect.Effect<number>
  /** An address the player and images can use */
  readonly url: (path: string) => string
}>()("enso/Files") {}

// ---- Is the network up ----

/** via is the path in use; it changes when you switch Wi-Fi or plug in a cable */
export interface NetworkPath { readonly on: boolean; readonly via: string }
export class Network extends Context.Service<Network, {
  /** Reports once at the start, then on every change */
  readonly listen: (heard: (path: NetworkPath) => void) => () => void
}>()("enso/Network") {}

// ---- This computer, and the app itself ----

export interface About { /** What this computer is called */ readonly device: string; readonly version: string; readonly build: string; /** "macOS 26.1" */ readonly system: string }
export class Shell extends Context.Service<Shell, {
  readonly about: About
  /** Puts text on the clipboard */
  readonly copy: (text: string) => void
  /** Opens a URL in the default app */
  readonly open: (url: string) => void
  /** Hands an address or a text to whichever app the user picks. from is the control it comes out of */
  readonly share: (what: string, from?: string) => void
  /** Reports each address the app is opened with, also the one it was started with. Which addresses are the app's is in its entitlements and Info.plist */
  readonly links: (heard: (url: string) => void) => () => void
  /** The system fetches images and audio by itself; this tells it which request headers to send for a URL */
  readonly dress: (headers: (url: string) => Readonly<Record<string, string>>) => void
  /** Calls back when the app leaves the screen on iOS, where it may then be ended without a word: save what is not saved yet. Never on a Mac. Returns how to stop */
  readonly resting: (react: () => void) => () => void
  /** A small tap in the hand, on devices that can: choosing something, pressing something, something done */
  readonly feel: (what: "choice" | "press" | "done") => void
}>()("enso/Shell") {}

// ---- Notifications ----

/** image is the picture's address, written like any image in the UI */
export interface Note { readonly title: string; readonly subtitle: string; readonly image?: string }
export class Notifier extends Context.Service<Notifier, {
  /** Whether sending is allowed. If the user was never asked, the system asks */
  readonly allowed: Effect.Effect<boolean>
  readonly show: (note: Note) => void
}>()("enso/Notifier") {}

// ---- Pictures from the web, and the copies kept on this machine ----

export class Pictures extends Context.Service<Pictures, {
  /** Size in bytes */
  readonly size: Effect.Effect<number>
  readonly clear: Effect.Effect<void>
}>()("enso/Pictures") {}

// ---- App Store ----

/** price is already written for the user's region; amount is only for sorting */
export interface Product { readonly id: string; readonly name: string; readonly detail: string; readonly price: string; readonly amount: number }
/** later: someone else still has to approve it */
export type Purchase = "bought" | "cancelled" | "later"
export class ShopFailure extends Data.TaggedError("ShopFailure")<{ readonly detail: string }> {}
export class Shop extends Context.Service<Shop, {
  readonly products: (ids: ReadonlyArray<string>) => Effect.Effect<ReadonlyArray<Product>, ShopFailure>
  readonly buy: (id: string) => Effect.Effect<Purchase, ShopFailure>
  /** Reports purchases that were waiting for approval, or never finished, once they go through */
  readonly listen: (heard: (id: string) => void) => () => void
  /** What was bought before */
  readonly bought: Effect.Effect<ReadonlyArray<string>>
  /** Asks the system to ask the user for a rating; whether it does is up to the system */
  readonly review: () => void
}>()("enso/Shop") {}

export const inMemory = (from: Map<string, string> = new Map()): KeyValue => ({
  load: (key) => from.get(key) ?? null,
  save: (key, value) => { if (value === null) from.delete(key); else from.set(key, value) },
})

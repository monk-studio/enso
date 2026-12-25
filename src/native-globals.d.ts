// Globals that native-env.ts adds to JavaScriptCore. Only the tsconfig for native code refers to this; whatever is not listed here does not exist in the real app.
declare function setTimeout(f: () => void, ms?: number): number
declare function clearTimeout(id: number | undefined): void
declare function queueMicrotask(f: () => void): void
declare function reportError(e: unknown): void
declare const performance: { now(): number }
declare const console: { log(...args: unknown[]): void; error(...args: unknown[]): void }

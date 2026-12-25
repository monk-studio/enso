// native-env.ts 在 JavaScriptCore 里补上的全局函数。只有原生端的 tsconfig 引用它；没列在这里的，真 App 里就没有。
declare function setTimeout(f: () => void, ms?: number): number
declare function clearTimeout(id: number | undefined): void
declare function queueMicrotask(f: () => void): void
declare function reportError(e: unknown): void
declare const performance: { now(): number }
declare const console: { log(...args: unknown[]): void; error(...args: unknown[]): void }

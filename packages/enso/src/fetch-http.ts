// HTTP on top of fetch: for the web and for tests.
import { Effect, Layer } from "effect"
import { Http, HttpFailure } from "./system.js"

export const FetchHttp = Layer.succeed(Http, {
  send: ({ url, timeout = 10_000, ...rest }) => Effect.tryPromise({
    try: async (signal) => {
      const answer = await fetch(url, { ...rest, signal: AbortSignal.any([signal, AbortSignal.timeout(timeout)]) }), body = new Uint8Array(await answer.arrayBuffer())
      return { status: answer.status, body: new TextDecoder().decode(body), bytes: body.length, headers: Object.fromEntries(answer.headers) }
    },
    catch: (e) => new HttpFailure({ detail: String(e), late: e instanceof DOMException && e.name === "TimeoutError" }),
  }),
})

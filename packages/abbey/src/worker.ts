// Abbey: what all the apps come back to. Each thing it does has its own path and its own file here; which apps there are is in the table "apps".
import { collect, forget } from "./faults"

export interface Env {
  readonly DB: D1Database
  readonly PER_SENDER: RateLimit
  readonly PER_APP: RateLimit
}

export default {
  async fetch(request, env) {
    const { pathname } = new URL(request.url)
    if (pathname === "/v1/faults") return request.method === "POST" ? collect(request, env) : new Response(null, { status: 405, headers: { Allow: "POST" } })
    return new Response("Not found\n", { status: 404 })
  },
  async scheduled(_, env) { await forget(env.DB) },
} satisfies ExportedHandler<Env>

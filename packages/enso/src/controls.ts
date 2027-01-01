// How a platform's controls are made. kit.ts, mac.ts and phone.ts only say which ones there are and what they take.

import { Context, Effect, type Scope } from "effect"
import { type Child, element, type ErrorOf, type HandlerNeeds, type Host, type HostOps, type NeedsOf, type UINode } from "./render.js"
import type { Read } from "./signal.js"

export type Value<A> = A | Read<A>
export type Handler<A> = (payload: A) => void | Effect.Effect<unknown, never, any>
/** What building a control needs: S says which platform has it, the rest comes from its handlers and children */
export type Built<S, P, C extends ReadonlyArray<unknown> = []> = Effect.Effect<
  UINode, ErrorOf<C[number]>, HandlerNeeds<P> | NeedsOf<C[number]> | S | Host | Scope.Scope
>

/** A menu is not a reactive property; wrapped, it is not taken for a signal and subscribed to */
const wrapped = (menu: unknown, key: string) => (menu ? { [key]: { open: menu } } : {})

export const maker = <S>(platform: Context.Service<S, HostOps>) => (type: string) => ({ menu, swipe, ...props }: Record<string, any>, ...children: ReadonlyArray<Child>): any =>
  Effect.contextWith((context: Context.Context<any>) =>
    element(Context.get(context, platform), context, type, { ...props, ...wrapped(menu, "menu"), ...wrapped(swipe, "swipe") }, children))

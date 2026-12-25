export interface Row { readonly id: number; readonly label: string }
/** The operations both sides share; the DOM must be fully updated by the time each one returns. */
export interface Subject {
  setRows(rows: ReadonlyArray<Row>): void | Promise<void>
  select(id: number): void | Promise<void>
  move(x: number): void | Promise<void>
}
let nextId = 1
export const make = (n: number): Row[] =>
  Array.from({ length: n }, () => ({ id: nextId, label: `row ${nextId++}` }))

export interface Row { readonly id: number; readonly label: string }
/** 两边共用的操作面；每个操作返回时 DOM 必须已经更新完。 */
export interface Subject {
  setRows(rows: ReadonlyArray<Row>): void | Promise<void>
  select(id: number): void | Promise<void>
  move(x: number): void | Promise<void>
}
let nextId = 1
export const make = (n: number): Row[] =>
  Array.from({ length: n }, () => ({ id: nextId, label: `row ${nextId++}` }))

import { memo, useCallback, useState } from "react"
import { flushSync } from "react-dom"
import { createRoot } from "react-dom/client"
import type { Row, Subject } from "./data"

// Written the way React does best: memoized rows, stable callbacks, drag state in a leaf component.
const RowView = memo(({ row, selected, onSelect }: { row: Row; selected: boolean; onSelect: (id: number) => void }) => (
  <tr className={selected ? "on" : ""}>
    <td>{row.id}</td>
    <td onClick={() => onSelect(row.id)}>{row.label}</td>
  </tr>
))
let api: { setRows: (r: ReadonlyArray<Row>) => void; select: (id: number) => void; move: (x: number) => void } = {} as any

function Ghost() {
  const [x, setX] = useState(0)
  api.move = setX
  return <div className="ghost" style={{ left: x }}>{x}</div>
}
function App() {
  const [rows, setRows] = useState<ReadonlyArray<Row>>([])
  const [selected, setSelected] = useState(0)
  const onSelect = useCallback((id: number) => setSelected(id), [])
  api.setRows = setRows
  api.select = setSelected
  return (
    <div>
      <Ghost />
      <table><tbody>
        {rows.map((row) => <RowView key={row.id} row={row} selected={row.id === selected} onSelect={onSelect} />)}
      </tbody></table>
    </div>
  )
}
export const start = (root: Element): Subject => {
  flushSync(() => createRoot(root).render(<App />))
  return {
    setRows: (r) => flushSync(() => api.setRows(r)),
    select: (id) => flushSync(() => api.select(id)),
    move: (x) => flushSync(() => api.move(x)),
  }
}

// Geometry of the virtual grid. Pure functions that never touch the UI, so random data can verify them directly.

export interface GridOptions {
  /** Minimum cell width, from which the column count follows; left out means a single column */
  readonly minWidth?: number
  readonly height: (cellWidth: number) => number
  readonly gap?: number
  readonly padding?: number
  /** Room above everything; as much as padding unless said otherwise */
  readonly top?: number
  /** Extra room on the right, beyond padding */
  readonly right?: number
  readonly header?: number
  readonly footer?: number
  /** How many rows exist above and below the ones in view; 1 unless said otherwise */
  readonly spare?: number
}
export interface Grid {
  readonly count: number
  readonly columns: number
  readonly cellWidth: number
  readonly cellHeight: number
  readonly contentHeight: number
  readonly rect: (index: number) => { readonly x: number; readonly y: number }
  /** The cells [start, end) that need to exist: those in view and the spare rows above and below. Changes only when a whole row is crossed. Without spare, only those in view */
  readonly range: (y: number, viewport: number, spare?: boolean) => readonly [start: number, end: number]
  /** Single column: which position y corresponds to. Fractional and possibly out of range; rounding is up to the caller */
  readonly slot: (y: number) => number
  readonly step: number
}

export const grid = (width: number, count: number, options: GridOptions): Grid => {
  const { minWidth, gap = 0, padding = 0, right = 0, header = 0, footer = 0, spare: extra = 1 } = options
  const inner = Math.max(0, width - padding * 2 - right)
  const columns = minWidth ? Math.max(1, Math.floor((inner + gap) / (minWidth + gap))) : 1
  const cellWidth = Math.max(0, Math.floor((inner - gap * (columns - 1)) / columns))
  const cellHeight = Math.max(1, Math.ceil(options.height(cellWidth)))
  const rows = Math.ceil(count / columns)
  const step = cellHeight + gap
  const top = (options.top ?? padding) + header
  // Pixels left over from rounding are spread over the column gaps, so the right edge always lines up
  const stride = columns > 1 ? (inner - cellWidth) / (columns - 1) : 0
  return {
    count, columns, cellWidth, cellHeight, step,
    contentHeight: top + (rows ? rows * step - gap : 0) + padding + footer,
    rect: (i) => ({ x: Math.round(padding + (i % columns) * stride), y: top + Math.floor(i / columns) * step }),
    slot: (y) => (y - top) / step,
    range: (y, viewport, spare = true) => {
      if (width <= 0 || viewport <= 0) return [0, 0]
      const at = (row: number) => Math.min(count, Math.max(0, row) * columns)
      if (!spare) return [at(Math.floor((y - top) / step)), at(Math.ceil((y + viewport - top) / step))]
      const visible = Math.ceil(viewport / step) + 1 + 2 * extra
      const first = Math.max(0, Math.min(rows - visible, Math.floor((y - top) / step) - extra))
      return [first * columns, Math.min(count, (first + visible) * columns)]
    },
  }
}

// ---- Drag to reorder: from is the item picked up, to is the position it hovers over ----

/** With from picked up and hovering at to, the position that item index moves aside to. */
export const shifted = (index: number, from: number, to: number): number =>
  from < 0 ? index : index === from ? to : index > from && index <= to ? index - 1 : index < from && index >= to ? index + 1 : index

/** The inverse: which item is at position slot right now. */
export const occupant = (slot: number, from: number, to: number): number => (from < 0 ? slot : shifted(slot, to, from))

/** How far to scroll per tick near an edge: faster further out, not at all in the middle. top and bottom bound the area not covered by toolbars or a player bar. */
export const edgePull = (y: number, top: number, bottom: number, zone = 48, most = 40): number => {
  const into = y < top + zone ? y - top - zone : y > bottom - zone ? y - bottom + zone : 0
  return Math.max(-most, Math.min(most, Math.trunc(into / 3)))
}

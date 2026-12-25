// 虚拟网格的几何计算。纯函数，不碰界面，可以直接用随机数据验证。

export interface GridOptions {
  /** 格子最小宽度，自动算列数；省略就是单列 */
  readonly minWidth?: number
  readonly height: (cellWidth: number) => number
  readonly gap?: number
  readonly padding?: number
  /** 右边在 padding 之外再留多宽 */
  readonly right?: number
  readonly header?: number
  readonly footer?: number
}
export interface Grid {
  readonly count: number
  readonly columns: number
  readonly cellWidth: number
  readonly cellHeight: number
  readonly contentHeight: number
  readonly rect: (index: number) => { readonly x: number; readonly y: number }
  /** 需要存在的格子 [start, end)。只在跨过整行时才变。 */
  readonly range: (y: number, viewport: number) => readonly [start: number, end: number]
  /** 单列时：y 相当于第几个位置。带小数，也可能在范围外，取整由用的人决定 */
  readonly slot: (y: number) => number
  readonly step: number
}

export const grid = (width: number, count: number, options: GridOptions): Grid => {
  const { minWidth, gap = 0, padding = 0, right = 0, header = 0, footer = 0 } = options
  const inner = Math.max(0, width - padding * 2 - right)
  const columns = minWidth ? Math.max(1, Math.floor((inner + gap) / (minWidth + gap))) : 1
  const cellWidth = Math.max(0, Math.floor((inner - gap * (columns - 1)) / columns))
  const cellHeight = Math.max(1, Math.ceil(options.height(cellWidth)))
  const rows = Math.ceil(count / columns)
  const step = cellHeight + gap
  const top = padding + header
  // 取整剩下的几个像素匀到列间距里，右边缘始终对齐
  const stride = columns > 1 ? (inner - cellWidth) / (columns - 1) : 0
  return {
    count, columns, cellWidth, cellHeight, step,
    contentHeight: top + (rows ? rows * step - gap : 0) + padding + footer,
    rect: (i) => ({ x: Math.round(padding + (i % columns) * stride), y: top + Math.floor(i / columns) * step }),
    slot: (y) => (y - top) / step,
    range: (y, viewport) => {
      if (width <= 0 || viewport <= 0) return [0, 0]
      const visible = Math.ceil(viewport / step) + 3 // 上下各多备一行
      const first = Math.max(0, Math.min(rows - visible, Math.floor((y - top) / step) - 1))
      return [first * columns, Math.min(count, (first + visible) * columns)]
    },
  }
}

// ---- 拖动排序：from 是拿起来的那一项，to 是它现在悬在哪个位置 ----

/** 拿起 from 悬在 to 时，第 index 项让到哪个位置。 */
export const shifted = (index: number, from: number, to: number): number =>
  from < 0 ? index : index === from ? to : index > from && index <= to ? index - 1 : index < from && index >= to ? index + 1 : index

/** 反过来：第 slot 个位置上现在是第几项。 */
export const occupant = (slot: number, from: number, to: number): number => (from < 0 ? slot : shifted(slot, to, from))

/** 拖到边缘附近时每一拍滚多少：越往外越快，中间不滚。top 和 bottom 是没被工具栏、播放条盖住的范围。 */
export const edgePull = (y: number, top: number, bottom: number, zone = 48, most = 40): number => {
  const into = y < top + zone ? y - top - zone : y > bottom - zone ? y - bottom + zone : 0
  return Math.max(-most, Math.min(most, Math.trunc(into / 3)))
}

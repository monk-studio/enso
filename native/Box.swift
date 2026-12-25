// 容器和布局：CSS flex 的一个子集（gap、padding、grow、align、justify），两端共用。
// 布局是增量的：改动只标脏自己到根的这条线，没脏且尺寸没变的子树整棵跳过。

import Foundation
import JavaScriptCore
#if os(macOS)
import AppKit
#else
import UIKit
#endif

func number(_ value: Any) -> CGFloat { CGFloat((value as? NSNumber)?.doubleValue ?? 0) }

/// 自己是平台控件，孩子放在里面的 Box 里，两者共用一份 Flex。
protocol Wrapper: Control { var content: Box { get } }

final class Box: Surface, Control {
  enum Kind { case column, row, overlay, free }
  let kind: Kind
  let flex: Flex
  init(_ kind: Kind) {
    self.kind = kind
    flex = Flex(align: kind == .row ? "center" : "stretch")
    super.init(frame: .zero)
  }
  required init?(coder: NSCoder) { fatalError() }

  func set(_ key: String, _ value: Any) -> Bool {
    switch key {
    case "background": fill = value as? String
    case "radius": radius = number(value)
    #if os(macOS)
    case "label": setAccessibilityLabel(value as? String)
    case "selected": setAccessibilitySelected(value as? Bool ?? false); flex.selectable = true
    case "solid": solid = value as? Bool ?? false
    case "enabled": gated = true; off = value as? Bool == false; alphaValue = off ? 0.5 : 1; setAccessibilityEnabled(!off)
    case "transition": flex.transition = value as? String ?? ""
    case "gradient": gradient = (value as? [[String: Any]] ?? []).map { (Double(number($0["at"]!)), $0["color"] as! String) }
    #endif
    default: return false
    }
    return true
  }

  private var solid = false
  #if os(macOS)
  /// 现在点了没用
  private(set) var off = false
  /// 有能点和不能点两种时候
  private(set) var gated = false
  #endif
  private var items: [Control] { subviews.compactMap { ($0 as? Control).flatMap { $0.flex.visible && !$0.flex.detached && !$0.flex.leaving ? $0 : nil } } }
  private func gaps(_ n: Int) -> CGFloat { flex.gap * CGFloat(max(0, n - 1)) }

  /// 横排时每个孩子分到的宽度：先满足固定的，剩余空间按 grow 分；不够就让 shrink 的几个缩一缩。
  private func widths(_ items: [Control], _ inner: CGFloat) -> [CGFloat] {
    var fixed = items.map { $0.flex.grow > 0 ? 0 : min(inner, measure($0, inner).width) }
    let left = inner - fixed.reduce(0, +) - gaps(items.count), free = max(0, left)
    if left < 0 {
      let weights = zip(items, fixed).map { $0.flex.shrink * $1 }, all = weights.reduce(0, +)
      if all > 0 { fixed = zip(fixed, weights).map { max(0, $0 + left * $1 / all) } }
    }
    let total = items.reduce(0) { $0 + $1.flex.grow }
    return zip(items, fixed).map { $0.flex.grow > 0 ? free * $0.flex.grow / total : $1 }
  }

  func natural(_ maxWidth: CGFloat) -> CGSize {
    if kind == .free { return CGSize(width: maxWidth, height: flex.height ?? 0) }
    let items = items, p = flex.padding * 2, inner = max(0, maxWidth - p)
    let sizes = items.map { measure($0, inner) }
    let widest = (sizes.map(\.width).max() ?? 0) + p, tallest = (sizes.map(\.height).max() ?? 0) + p
    switch kind {
    case .column: return CGSize(width: widest, height: sizes.reduce(0) { $0 + $1.height } + gaps(items.count) + p)
    case .overlay: return CGSize(width: widest, height: tallest)
    default:
      let heights = zip(items, widths(items, inner)).map { measure($0, $1).height }
      return CGSize(width: min(maxWidth, sizes.reduce(0) { $0 + $1.width } + gaps(items.count) + p), height: (heights.max() ?? 0) + p)
    }
  }

  func place() {
    if !flex.dirty && flex.placed == bounds.size { return }
    flex.dirty = false
    if flex.placed != bounds.size {
      flex.placed = bounds.size
      if let resized = flex.handlers["onResize"] {
        resized(["width": Double(bounds.width), "height": Double(bounds.height)])
        root(of: self)?.again = true
      }
    }
    let items = items, p = flex.padding, isColumn = kind == .column
    #if os(macOS)
    let bar = flex.belowToolbar && isColumn ? safeAreaInsets.top : 0
    #else
    let bar: CGFloat = 0
    #endif
    let width = max(0, bounds.width - p * 2), height = max(0, bounds.height - p * 2 - bar)
    switch kind {
    case .overlay:
      for item in items { fitInto(item, CGRect(x: p, y: p, width: width, height: height)) }
      return
    case .free:
      for item in items { fitInto(item, CGRect(x: item.flex.x, y: item.flex.y, width: item.flex.width ?? width, height: item.flex.height ?? 0)) }
      return
    default: break
    }
    let main: [CGFloat], cross = isColumn ? width : height
    if isColumn {
      let fixed = items.map { $0.flex.grow > 0 ? 0 : measure($0, width).height }
      let free = max(0, height - fixed.reduce(0, +) - gaps(items.count))
      let total = items.reduce(0) { $0 + $1.flex.grow }
      main = zip(items, fixed).map { $0.flex.grow > 0 ? free * $0.flex.grow / total : $1 }
    } else {
      main = widths(items, width)
    }
    let rest = max(0, (isColumn ? height : width) - main.reduce(0, +) - gaps(items.count))
    var at = p + bar, gap = flex.gap
    switch flex.justify {
    case "center": at += rest / 2
    case "end": at += rest
    case "between": if items.count > 1 { gap += rest / CGFloat(items.count - 1) }
    default: break
    }
    for (item, length) in zip(items, main) {
      let thick: CGFloat
      if flex.align == "stretch" { thick = cross } else {
        let size = measure(item, isColumn ? width : length)
        thick = min(cross, isColumn ? size.width : size.height)
      }
      let offset = flex.align == "center" ? (cross - thick) / 2 : flex.align == "end" ? cross - thick : 0
      fitInto(item, isColumn
        ? CGRect(x: p + offset, y: at, width: thick, height: length)
        : CGRect(x: at, y: p + offset, width: length, height: thick))
      at += length + gap
    }
  }

  #if os(macOS)
  // 纯布局用的容器不挡点击，下面的内容照样能点
  override func hitTest(_ point: NSPoint) -> NSView? {
    if flex.leaving { return nil }
    let hit = super.hitTest(point)
    return hit === self && !solid && flex.menu == nil && !flex.handlers.keys.contains(where: Box.mouse.contains) ? nil : hit
  }
  /// 和鼠标有关的；只听尺寸变化的，不该挡住后面
  private static let mouse: Set = ["onPress", "onDoublePress", "onHover", "onDrag"]
  override func mouseDown(with event: NSEvent) {
    if let (drag, scroll) = draggable { return follow(event, drag, scroll) }
    if act == nil && !off { super.mouseDown(with: event) }
  }
  override func mouseUp(with event: NSEvent) { if draggable == nil { press(event) } }
  /// 激活它要做的事：点一下就行的，或者要双击的。读屏软件和键盘不分这两种
  var act: ((Any) -> Void)? { off ? nil : flex.handlers["onPress"] ?? flex.handlers["onDoublePress"] }
  private func press(_ event: NSEvent) {
    guard !off, bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
    if event.clickCount == 2, let twice = flex.handlers["onDoublePress"] { return twice(NSNull()) }
    flex.handlers["onPress"]?(NSNull())
  }

  // ---- 出现和消失 ----
  /// 位置和内容立刻就是最终的，只有画面在动，所以点击和测试不用等
  fileprivate func enter() {
    flex.entering = false
    wantsLayer = true
    guard let layer else { return }
    if flex.transition == "trailing" && !still { layer.add(slide("transform.translation.x", from: bounds.width, to: nil), forKey: nil) }
    layer.add(fade(from: 0, to: nil), forKey: nil)
  }
  /// 退场：JS 早已不管它了，这里演完就拿走
  func leave() {
    flex.leaving = true
    guard let layer else { return removeFromSuperview() }
    let sliding = flex.transition == "trailing" && !still
    if sliding { layer.add(slide("transform.translation.x", from: nil, to: bounds.width), forKey: nil) }
    layer.add(fade(from: nil, to: 0), forKey: nil)
    DispatchQueue.main.asyncAfter(deadline: .now() + (sliding ? slideTime : fadeTime)) { self.removeFromSuperview() }
  }
  private func fade(from: CGFloat?, to: CGFloat?) -> CAAnimation {
    let fade = CABasicAnimation(keyPath: "opacity")
    fade.duration = fadeTime
    fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
    return aim(fade, from, to)
  }

  /// 自己在一个能拖动的格子里：它的回调，和它所在的滚动区
  var draggable: (drag: (Any) -> Void, scroll: Scroll)? {
    let up = Array(sequence(first: self as NSView, next: \.superview))
    guard let drag = up.lazy.compactMap({ ($0 as? Box)?.flex.handlers["onDrag"] }).first,
          let scroll = up.lazy.compactMap({ $0 as? Scroll }).first else { return nil }
    return (drag, scroll)
  }
  #if DRIVER
  /// 拖动时处理过几个事件；测试靠它知道刚才那一下已经生效
  static var followed = 0
  #endif
  /// 从按下到松手，事件都在这里收，不靠格子本身：拖到一半列表变了、这个格子被拿走了，也不会断。
  /// 没挪动就松手，算点击。这里只报告鼠标在哪，落到哪由 JS 决定。
  private func follow(_ down: NSEvent, _ drag: @escaping (Any) -> Void, _ scroll: Scroll) {
    let from = down.locationInWindow
    var moving = false
    func tell(_ phase: String, _ at: CGPoint) {
      let clip = scroll.contentView
      drag(["phase": phase, "y": Double(clip.convert(at, from: nil).y - clip.bounds.minY)] as [String: Any])
    }
    window?.trackEvents(matching: [.leftMouseDragged, .leftMouseUp, .keyDown], timeout: NSEvent.foreverDuration, mode: .eventTracking) { event, stop in
      guard let event else { return }
      let at = event.locationInWindow
      switch event.type {
      case .leftMouseDragged:
        if !moving && hypot(at.x - from.x, at.y - from.y) >= 4 { moving = true; tell("begin", from) }
        if moving { tell("move", at) }
      case .keyDown:
        if event.keyCode == 53 { stop.pointee = true; if moving { tell("cancel", from) } } // Esc
      default:
        stop.pointee = true
        if moving { tell("end", at) } else { press(event) }
      }
      #if DRIVER
      Box.followed += 1
      #endif
    }
  }
  override func menu(for event: NSEvent) -> NSMenu? { contextMenu(flex) ?? super.menu(for: event) }
  override func isAccessibilityElement() -> Bool { act != nil }
  override func accessibilityRole() -> NSAccessibility.Role? { act != nil ? .button : .group }
  override func accessibilityPerformPress() -> Bool {
    guard let press = act else { return false }
    press(NSNull())
    return true
  }
  #endif
}

#if os(macOS)
private let fadeTime = 0.2, slideTime = 0.4
/// 用户在系统设置里关掉了动态效果
private var still: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
private func slide(_ key: String, from: CGFloat?, to: CGFloat?) -> CAAnimation {
  let slide = CASpringAnimation(perceptualDuration: slideTime, bounce: 0)
  slide.keyPath = key
  slide.duration = slideTime * 1.5
  return aim(slide, from, to)
}
/// 没说起点或终点的，就是控件本来的样子。退场的演完停在终点，等着被拿走
private func aim(_ animation: CABasicAnimation, _ from: CGFloat?, _ to: CGFloat?) -> CAAnimation {
  animation.fromValue = from
  animation.toValue = to
  if to != nil { animation.fillMode = .forwards; animation.isRemovedOnCompletion = false }
  return animation
}
#endif

private func natural(_ view: Control, _ limit: CGFloat) -> CGSize {
  let size = view.flex.measured[limit] ?? view.natural(limit)
  view.flex.measured[limit] = size
  return size
}
func measure(_ view: Control, _ maxWidth: CGFloat) -> CGSize {
  let flex = view.flex, limit = flex.width ?? maxWidth
  if let w = flex.width, let h = flex.height { return CGSize(width: w, height: h) }
  if let aspect = flex.aspect { return CGSize(width: limit, height: limit * aspect) }
  let size = natural(view, limit)
  return CGSize(width: flex.width ?? ceil(size.width), height: flex.height ?? ceil(size.height))
}

private func fitInto(_ view: Control, _ frame: CGRect) {
  let next = frame.integral, before = view.frame
  if before != next { view.frame = next }
  #if os(macOS)
  // 位置立刻就是新的，只在画面上从旧位置滑过来，所以点击和测试看到的都是最终位置
  let across = before.minX - next.minX, down = before.minY - next.minY, far = hypot(across, down)
  if far != 0, far <= view.flex.glide, before.size == next.size, let layer = view.layer, !still {
    for (key, by) in [("transform.translation.x", across), ("transform.translation.y", down)] where by != 0 {
      let glide: CABasicAnimation
      if far > 80 { glide = slide(key, from: by, to: nil) as! CABasicAnimation } else { // 挪得远的和整块面板滑进来一样快
        glide = CABasicAnimation(keyPath: key)
        glide.fromValue = by
        glide.duration = 0.18
        glide.timingFunction = CAMediaTimingFunction(name: .easeOut)
      }
      glide.toValue = 0
      glide.isAdditive = true
      layer.add(glide, forKey: nil)
    }
  }
  if view.flex.entering { (view as? Box)?.enter() }
  #endif
  settle(view)
}

func settle(_ view: Control) {
  if let box = view as? Box { return box.place() }
  if let scroll = view as? Scroll {
    #if os(macOS)
    if scroll.sideways {
      scroll.fit(CGSize(width: max(scroll.bounds.width, scroll.content.natural(0).width), height: scroll.bounds.height))
      scroll.content.place()
      if scroll.report() { root(of: scroll)?.again = true }
      return
    }
    scroll.tile() // 先让系统算好滚动条和工具栏占的地方
    let width = scroll.contentSize.width
    #else
    let width = scroll.bounds.width
    #endif
    // 写死的高度是滚动区的，里面的内容该多高还是多高
    scroll.fit(CGSize(width: width, height: ceil(natural(scroll.content, width).height)))
    scroll.content.place()
    if scroll.report() { root(of: scroll)?.again = true }
    #if os(macOS)
    scroll.revealTarget()
    #endif
    return
  }
  if let wrapper = view as? Wrapper {
    if wrapper.content.frame != wrapper.bounds { wrapper.content.frame = wrapper.bounds }
    wrapper.content.place()
  }
}
/// 滚动内容的高度不受外层 height 限制，单独量。
/// 从改动的地方一路标脏到根。
func mark(_ view: PView) {
  var at: PView? = view
  while let v = at {
    if let flex = (v as? Control)?.flex { flex.dirty = true; flex.measured.removeAll(keepingCapacity: true) }
    if let root = v as? Root { return root.invalidate() }
    at = v.superview
  }
}
func root(of view: PView) -> Root? {
  var at: PView? = view
  while let v = at { if let r = v as? Root { return r }; at = v.superview }
  return nil
}

/// 鼠标移上去会有反应的
protocol Hoverable: PView {
  var hoverable: Bool { get }
  func hover(_ on: Bool)
}
extension Box: Hoverable {
  var hoverable: Bool { flex.handlers["onHover"] != nil }
  func hover(_ on: Bool) { flex.handlers["onHover"]?(on) }
}

/// 最外层容器。改动先攒着，由系统在下一帧统一排版。
final class Root: Surface {
  static var arranging = false
  /// 排版时可视区域变了，JS 可能又改了内容，需要再排一轮
  var again = false
  /// 排版之前先调好自己的大小；单独的窗口用它跟着内容走
  var fit: () -> Void = {}

  func invalidate() {
    if Root.arranging { again = true; return }
    #if os(macOS)
    needsLayout = true
    #else
    setNeedsLayout()
    #endif
  }
  /// 立刻排完。滚动时用它，新露出来的格子和滚动在同一帧出现。
  func flush() {
    if Root.arranging { again = true; return }
    Root.arranging = true
    defer { Root.arranging = false }
    #if os(macOS)
    trackSoon()
    #endif
    for _ in 0..<4 {
      again = false
      fit()
      for case let view as Control in subviews {
        if view.frame != bounds { view.frame = bounds }
        settle(view)
      }
      if !again { return }
    }
    print("布局没有稳定下来")
  }
  #if os(macOS)
  override func layout() { super.layout(); flush() }
  /// 空白处不挡点击：好几个 Root 会叠在一起
  override func hitTest(_ point: NSPoint) -> NSView? { let hit = super.hitTest(point); return hit === self ? nil : hit }

  // MARK: 悬停
  // 只按「鼠标底下现在是谁」来算。鼠标不动、内容在动时（滚动、换页、格子循环使用）系统不会补发进出消息，
  // 所以每次排完版也重算一遍。

  /// 鼠标在窗口里的位置；窗口不在最前面时没有。测试时由 Driver 指定。
  static var pointer: (NSWindow) -> CGPoint? = { $0.isKeyWindow ? $0.mouseLocationOutsideOfEventStream : nil }
  private var hovered: [Hoverable] = [], due = false
  func track() {
    due = false
    var under: [Hoverable] = []
    if let window, let point = Root.pointer(window), let frame = window.contentView?.superview {
      let hit = frame.hitTest(frame.convert(point, from: nil))
      if let hit, hit.isDescendant(of: self) {
        for case let view as Hoverable in sequence(first: hit, next: \.superview) where view.hoverable { under.append(view) }
      }
    }
    let before = hovered
    hovered = under
    for view in before where !under.contains(where: { $0 === view }) && view.window != nil { view.hover(false) }
    for view in under where !before.contains(where: { $0 === view }) { view.hover(true) }
  }
  private func trackSoon() {
    if due { return }
    due = true
    DispatchQueue.main.async { [weak self] in self?.track() }
  }
  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    trackingAreas.forEach(removeTrackingArea)
    addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self))
  }
  override func mouseEntered(with event: NSEvent) { track() }
  override func mouseMoved(with event: NSEvent) { track() }
  override func mouseExited(with event: NSEvent) { track() }
  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
      NotificationCenter.default.removeObserver(self, name: name, object: nil)
      if let window { NotificationCenter.default.addObserver(self, selector: #selector(keyChanged), name: name, object: window) }
    }
  }
  @objc private func keyChanged() { trackSoon() }
  #else
  override func layoutSubviews() { super.layoutSubviews(); flush() }
  #endif
}

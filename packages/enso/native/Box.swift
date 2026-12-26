// Containers and layout: a subset of CSS flexbox (gap, padding, grow, align, justify), shared by both platforms.
// Layout is incremental: a change marks only the line from itself to the root, and a clean subtree whose size is unchanged is skipped whole.

import Foundation
import JavaScriptCore
#if os(macOS)
import AppKit
#else
import UIKit
#endif

func number(_ value: Any) -> CGFloat { CGFloat((value as? NSNumber)?.doubleValue ?? 0) }

/// A platform control whose children live in the Box inside it; the two share one Flex.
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
    case "gradient": gradient = (value as? [[String: Any]] ?? []).compactMap { stop in (stop["color"] as? String).map { (Double(number(stop["at"] ?? 0)), $0) } }
    #endif
    default: return false
    }
    return true
  }

  private var solid = false
  #if os(macOS)
  /// Clicking does nothing right now
  private(set) var off = false
  /// Sometimes clickable, sometimes not
  private(set) var gated = false
  #endif
  private var items: [Control] { subviews.compactMap { ($0 as? Control).flatMap { $0.flex.visible && !$0.flex.detached && !$0.flex.leaving ? $0 : nil } } }
  private func gaps(_ n: Int) -> CGFloat { flex.gap * CGFloat(max(0, n - 1)) }

  /// Width of each child in a row: fixed widths first, then the remaining space by grow; if there is not enough, the ones with shrink give way.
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
  // A container that is only for layout does not block clicks; what is below stays clickable
  override func hitTest(_ point: NSPoint) -> NSView? {
    if flex.leaving { return nil }
    let hit = super.hitTest(point)
    return hit === self && !solid && flex.menu == nil && !flex.handlers.keys.contains(where: Box.mouse.contains) ? nil : hit
  }
  /// Anything to do with the mouse; one that only listens for size changes should not block what is behind
  private static let mouse: Set = ["onPress", "onDoublePress", "onHover", "onDrag"]
  override func mouseDown(with event: NSEvent) {
    if let (drag, scroll) = draggable { return follow(event, drag, scroll) }
    if act == nil && !off { super.mouseDown(with: event) }
  }
  override func mouseUp(with event: NSEvent) { if draggable == nil { press(event) } }
  /// What activating it does: by one click, or by two. Screen readers and the keyboard make no difference between them
  var act: ((Any) -> Void)? { off ? nil : flex.handlers["onPress"] ?? flex.handlers["onDoublePress"] }
  private func press(_ event: NSEvent) {
    guard !off, bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
    if event.clickCount == 2, let twice = flex.handlers["onDoublePress"] { return twice(NSNull()) }
    flex.handlers["onPress"]?(NSNull())
  }

  // ---- Appearing and disappearing ----
  /// Position and content are final at once and only the picture moves, so clicks and tests need not wait
  fileprivate func enter() {
    flex.entering = false
    wantsLayer = true
    guard let layer else { return }
    if flex.transition == "trailing" && !still { layer.add(slide("transform.translation.x", from: bounds.width, to: nil), forKey: nil) }
    layer.add(fade(from: 0, to: nil), forKey: nil)
  }
  /// Leaving: JS has long let go of it; it plays out here and is then removed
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

  /// It sits in a cell that can be dragged: the cell's callback, and the scroller it is in
  var draggable: (drag: (Any) -> Void, scroll: Scroll)? {
    let up = Array(sequence(first: self as NSView, next: \.superview))
    guard let drag = up.lazy.compactMap({ ($0 as? Box)?.flex.handlers["onDrag"] }).first,
          let scroll = up.lazy.compactMap({ $0 as? Scroll }).first else { return nil }
    return (drag, scroll)
  }
  #if DRIVER
  /// How many events have been handled while dragging; tests use it to know the last one took effect
  static var followed = 0
  #endif
  /// Every event from press to release is caught here rather than by the cell, so nothing breaks if the list changes midway and the cell is taken away.
  /// Releasing without moving is a click. This only reports where the mouse is; where the item lands is up to JS.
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
/// The user has turned on Reduce Motion in System Settings
private var still: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
private func slide(_ key: String, from: CGFloat?, to: CGFloat?) -> CAAnimation {
  let slide = CASpringAnimation(perceptualDuration: slideTime, bounce: 0)
  slide.keyPath = key
  slide.duration = slideTime * 1.5
  return aim(slide, from, to)
}
/// A start or end not mentioned is how the control normally looks. When leaving, it stops at the end and waits to be removed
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
  // The position is new at once and only the picture slides over from the old one, so clicks and tests see the final position
  let across = before.minX - next.minX, down = before.minY - next.minY, far = hypot(across, down)
  if far != 0, far <= view.flex.glide, before.size == next.size, let layer = view.layer, !still {
    for (key, by) in [("transform.translation.x", across), ("transform.translation.y", down)] where by != 0 {
      let glide: CABasicAnimation
      if far > 80 { glide = slide(key, from: by, to: nil) as! CABasicAnimation } else { // moves over a long way take as long as a whole panel sliding in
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
    scroll.tile() // let the system work out the room for scroll bars and the toolbar first
    let width = scroll.contentSize.width
    #else
    let width = scroll.bounds.width
    #endif
    // A fixed height belongs to the scroller; the content inside keeps its own height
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
/// The height of scrolled content is not limited by the outer height, so it is measured separately.
/// Marks everything from the change up to the root.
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

/// Reacts when the mouse is over it
protocol Hoverable: PView {
  var hoverable: Bool { get }
  func hover(_ on: Bool)
}
extension Box: Hoverable {
  var hoverable: Bool { flex.handlers["onHover"] != nil }
  func hover(_ on: Bool) { flex.handlers["onHover"]?(on) }
}

/// The outermost container. Changes add up, and the system lays them all out in the next frame.
final class Root: Surface {
  static var arranging = false
  /// If the visible area changed during layout, JS may have changed the content again, which takes another round
  var again = false
  /// Sets its own size before layout; a separate window uses this to follow its content
  var fit: () -> Void = {}

  func invalidate() {
    if Root.arranging { again = true; return }
    #if os(macOS)
    needsLayout = true
    #else
    setNeedsLayout()
    #endif
  }
  /// Lays out right now. Used while scrolling, so newly exposed cells appear in the same frame.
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
    print("layout did not settle")
  }
  #if os(macOS)
  override func layout() { super.layout(); flush() }
  /// Empty areas do not block clicks: several Roots can be stacked
  override func hitTest(_ point: NSPoint) -> NSView? { let hit = super.hitTest(point); return hit === self ? nil : hit }

  // MARK: Hovering
  // Goes only by what is under the mouse right now. When the content moves under a still mouse (scrolling, changing pages, reusing cells), the system sends no enter or exit events,
  // so this is worked out again after every layout.

  /// Where the mouse is in the window; none when the window is not in front. In tests, the Driver sets it.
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

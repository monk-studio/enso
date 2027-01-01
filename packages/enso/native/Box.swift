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
/// A font size: a number, or a name that means what reads well on this platform
func points(_ value: Any) -> CGFloat {
  guard let name = value as? String else { return number(value) }
  #if os(macOS)
  return ["small": 11, "medium": 12, "large": 17, "title": 22][name] ?? defaultFontSize
  #elseif os(tvOS)
  return ["small": 23, "medium": 25, "large": 38, "title": 57][name] ?? defaultFontSize
  #else
  return ["small": 13, "medium": 15, "large": 20, "title": 28][name] ?? defaultFontSize
  #endif
}

/// Room inside a container, written as in CSS: one number for every side, [vertical, horizontal], or [top, horizontal, bottom]
struct Padding {
  var top: CGFloat = 0, side: CGFloat = 0, bottom: CGFloat = 0
  init(_ value: Any = 0) {
    let all = (value as? [Any])?.map(number) ?? [number(value)]
    top = all[0]
    side = all.count > 1 ? all[1] : top
    bottom = all.count > 2 ? all[2] : top
  }
  var height: CGFloat { top + bottom }
}

/// The size this text is drawn at. On iOS it follows the size the user set for all text, if the app lets it (onScale of `screen`)
func legible(_ size: CGFloat) -> CGFloat {
  #if os(macOS)
  size
  #else
  TextScale.size(size)
  #endif
}

final class Box: Surface, Control {
  enum Kind { case column, row, overlay, free }
  let kind: Kind
  let flex: Flex
  init(_ kind: Kind) {
    self.kind = kind
    flex = Flex(align: kind == .row ? "center" : "stretch")
    super.init(frame: .zero)
    #if !os(macOS)
    flex.menuChanged = { [unowned self] in offers() }
    #endif
  }
  required init?(coder: NSCoder) { fatalError() }

  private func edge(_ color: String?) {
    #if os(macOS)
    layer?.borderWidth = color == nil ? 0 : 1 / (window?.backingScaleFactor ?? 2)
    layer?.borderColor = color.map { platformColor($0).cgColor }
    #else
    layer.borderWidth = color == nil ? 0 : 1 / max(1, traitCollection.displayScale)
    layer.borderColor = color.map { platformColor($0).resolvedColor(with: traitCollection).cgColor }
    #endif
  }
  func set(_ key: String, _ value: Any) -> Bool {
    switch key {
    case "background": fill = value as? String
    case "radius": radius = number(value)
    case "edge": edge(value as? String)
    case "solid": solid = value as? Bool ?? false
    case "transition": flex.transition = value as? String ?? ""
    case "gradient": gradient = (value as? [[String: Any]] ?? []).compactMap { stop in (stop["color"] as? String).map { (Double(number(stop["at"] ?? 0)), $0) } }
    #if os(macOS)
    case "label": setAccessibilityLabel(value as? String)
    case "selected": setAccessibilitySelected(value as? Bool ?? false); flex.selectable = true
    case "enabled": gated = true; off = value as? Bool == false; alphaValue = off ? 0.5 : 1; setAccessibilityEnabled(!off)
    case "grip": break
    #else
    case "label": accessibilityLabel = value as? String
    case "selected": chosen = value as? Bool ?? false; flex.selectable = true
    case "enabled": gated = true; off = value as? Bool == false; dim()
    case "grip": grip = value as? Bool ?? false
    #if os(tvOS)
    case "lift":
      // 0 is a number here, not false
      let more = value as? NSNumber, plain = more.map { CFGetTypeID($0) == CFBooleanGetTypeID() } ?? false
      lifts = plain ? more!.boolValue : true
      rise = plain ? nil : more.map { CGFloat($0.doubleValue) }
    case "swells": swells = Padding(value); raise()
    case "dims": dims = value as? Bool ?? true; dim()
    case "scale": scaled(to: number(value))
    case "group": group = value as? Bool == true ? group ?? Group(self) : nil
    case "keepsExit": keepsExit = value as? Bool ?? true
    case "repeats": repeats = value as? Bool ?? false
    #endif
    #endif
    default: return false
    }
    return true
  }

  private(set) var solid = false
  /// Clicking does nothing right now
  private(set) var off = false
  /// Sometimes clickable, sometimes not
  private(set) var gated = false
  #if !os(macOS)
  /// The chosen one among several
  private(set) var chosen = false
  /// Rows are picked up here to move them
  private(set) var grip = false
  /// A finger is on it
  var pressed = false { didSet { if pressed != oldValue { dim(animated: !pressed) } } }
  /// How opaque it is when nothing is going on
  var base: CGFloat = 1 { didSet { dim() } }
  #if os(iOS)
  private(set) var swipe: Swipe?
  #endif
  private var held: Held?
  /// JS gave it a menu or a swipe, or took it away
  private func offers() {
    if held == nil, flex.menu != nil { held = Held(self) }
    held?.update()
    #if os(iOS)
    if swipe == nil, flex.swipe != nil { swipe = Swipe(self) }
    #endif
  }
  #endif
  #if os(tvOS)
  /// Rises when the focus is on it
  private(set) var lifts = true
  /// How much wider, or taller if it is taller than wide, it gets then
  private(set) var rise: CGFloat?
  var size: CGFloat = 1
  var lifted = false
  private(set) var swells: Padding?, dims = true
  /// What in it had the focus last
  weak var recent: UIView?
  /// The focus finds its way into it from anywhere beside it
  private(set) var group: Group?
  /// It keeps the Menu button for itself
  private(set) var keepsExit = true
  /// Holding a direction goes on and on
  private(set) var repeats = false
  private(set) lazy var remote = Remote(self)
  #endif
  /// What activating it does: by one click, or by two. Screen readers and the keyboard make no difference between them, and neither does a finger
  var act: ((Any) -> Void)? { off ? nil : flex.handlers["onPress"] ?? flex.handlers["onDoublePress"] }
  /// What is in it, in the order it is read. A list uses its cells again without moving them in the tree, so there only their places tell
  var ordered: [PView] { kind == .free ? subviews.sorted { ($0.frame.minY, $0.frame.minX) < ($1.frame.minY, $1.frame.minX) } : subviews }
  private var items: [Control] { subviews.compactMap { control($0).flatMap { $0.flex.visible && !$0.flex.detached && !$0.flex.leaving ? $0 : nil } } }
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
    let items = items, p = flex.padding.side * 2, q = flex.padding.height, inner = max(0, maxWidth - p)
    let sizes = items.map { measure($0, inner) }
    let widest = (sizes.map(\.width).max() ?? 0) + p, tallest = (sizes.map(\.height).max() ?? 0) + q
    switch kind {
    case .column: return CGSize(width: widest, height: sizes.reduce(0) { $0 + $1.height } + gaps(items.count) + q)
    case .overlay: return CGSize(width: widest, height: tallest)
    default:
      let heights = zip(items, widths(items, inner)).map { measure($0, $1).height }
      return CGSize(width: min(maxWidth, sizes.reduce(0) { $0 + $1.width } + gaps(items.count) + p), height: (heights.max() ?? 0) + q)
    }
  }

  func tall(_ maxWidth: CGFloat) -> CGFloat? {
    if kind == .free { return flex.height ?? 0 }
    let items = items, q = flex.padding.height, inner = max(0, maxWidth - flex.padding.side * 2)
    switch kind {
    case .column: return items.reduce(0) { $0 + measureHeight($1, inner) } + gaps(items.count) + q
    case .overlay: return items.reduce(0) { max($0, measureHeight($1, inner)) } + q
    default: return zip(items, widths(items, inner)).reduce(0) { max($0, measureHeight($1.0, $1.1)) } + q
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
    let bar = flex.belowToolbar && isColumn ? safeAreaInsets.top : 0, foot: CGFloat = 0
    #else
    let bar = flex.belowToolbar ? safeAreaInsets.top : 0, foot = flex.aboveBars ? max(safeAreaInsets.bottom, Keyboard.over(self)) : 0
    #endif
    let width = max(0, bounds.width - p.side * 2), height = max(0, bounds.height - p.height - bar - foot)
    switch kind {
    case .overlay:
      for item in items { fitInto(item, CGRect(x: p.side, y: p.top + bar, width: width, height: height)) }
      return
    case .free:
      for item in items { fitInto(item, CGRect(x: item.flex.x, y: item.flex.y, width: item.flex.width ?? width, height: item.flex.height ?? 0)) }
      return
    default: break
    }
    let main: [CGFloat], cross = isColumn ? width : height
    if isColumn {
      let fixed = items.map { $0.flex.grow > 0 ? 0 : measureHeight($0, width) }
      let free = max(0, height - fixed.reduce(0, +) - gaps(items.count))
      let total = items.reduce(0) { $0 + $1.flex.grow }
      main = zip(items, fixed).map { $0.flex.grow > 0 ? free * $0.flex.grow / total : $1 }
    } else {
      main = widths(items, width)
    }
    let rest = max(0, (isColumn ? height : width) - main.reduce(0, +) - gaps(items.count))
    var at = isColumn ? p.top + bar : p.side, gap = flex.gap
    switch flex.justify {
    case "center": at += rest / 2
    case "end": at += rest
    case "between": if items.count > 1 { gap += rest / CGFloat(items.count - 1) }
    default: break
    }
    for (item, length) in zip(items, main) {
      let thick: CGFloat
      if flex.align == "stretch" { thick = cross } else {
        thick = min(cross, isColumn ? measure(item, width).width : measureHeight(item, length))
      }
      let offset = flex.align == "center" ? (cross - thick) / 2 : flex.align == "end" ? cross - thick : 0
      fitInto(item, isColumn
        ? CGRect(x: p.side + offset, y: at, width: thick, height: length)
        : CGRect(x: at, y: p.top + bar + offset, width: length, height: thick))
      at += length + gap
    }
  }

  /// It sits in a cell that can be dragged: the cell's callback, and the scroller it is in
  var draggable: (drag: (Any) -> Void, scroll: Scroll)? {
    let up = Array(sequence(first: self as PView, next: \.superview))
    guard let drag = up.lazy.compactMap({ ($0 as? Box)?.flex.handlers["onDrag"] }).first,
          let scroll = up.lazy.compactMap({ $0 as? Scroll }).first else { return nil }
    return (drag, scroll)
  }

  // ---- Appearing and disappearing ----
  /// Position and content are final at once and only the picture moves, so clicks and tests need not wait
  fileprivate func enter() {
    flex.entering = false
    #if os(macOS)
    wantsLayer = true
    #endif
    guard let layer = paper else { return }
    if flex.transition == "trailing" && !still { layer.add(slide("transform.translation.x", from: bounds.width, to: nil), forKey: nil) }
    layer.add(fade(from: 0, to: nil), forKey: nil)
  }
  /// Leaving: JS has long let go of it; it plays out here and is then removed
  func leave() {
    flex.leaving = true
    guard let layer = paper else { return removeFromSuperview() }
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
  private func press(_ event: NSEvent) {
    guard !off, bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
    if event.clickCount == 2, let twice = flex.handlers["onDoublePress"] { return twice(NSNull()) }
    flex.handlers["onPress"]?(NSNull())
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
  // UIKit reads things by where they are, AppKit by their order in the tree
  override func accessibilityChildren() -> [Any]? { kind == .free ? NSAccessibility.unignoredChildren(from: ordered) : super.accessibilityChildren() }
  override func accessibilityRole() -> NSAccessibility.Role? { act != nil ? .button : .group }
  override func accessibilityPerformPress() -> Bool {
    guard let press = act else { return false }
    press(NSNull())
    return true
  }
  #endif
}

private let fadeTime = 0.2, slideTime = 0.4
/// The user has turned on Reduce Motion in System Settings
private var still: Bool {
  #if os(macOS)
  NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
  #else
  UIAccessibility.isReduceMotionEnabled
  #endif
}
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

private func tall(_ view: Control, _ limit: CGFloat) -> CGFloat {
  let flex = view.flex
  if let known = flex.tall, known.width == limit { return known.height }
  let height = flex.measured[limit]?.height ?? view.tall(limit) ?? natural(view, limit).height
  flex.tall = (limit, height)
  return height
}
/// The height measure would give. Asked on its own because it is often known without measuring any text
func measureHeight(_ view: Control, _ maxWidth: CGFloat) -> CGFloat {
  let flex = view.flex, limit = flex.width ?? maxWidth
  if flex.width != nil, let h = flex.height { return h }
  if let aspect = flex.aspect { return limit * aspect }
  return flex.height ?? ceil(tall(view, limit))
}

/// On whole points, so that edges are sharp. What has a whole size keeps it wherever it lands (a dot stays round); anything else is given a little more, never less, or its text would not fit
private func snap(_ at: CGFloat, _ length: CGFloat) -> (CGFloat, CGFloat) {
  length == length.rounded() ? ((at + 0.5).rounded(.down), length) : (at.rounded(.down), (at + length).rounded(.up) - at.rounded(.down))
}
private func fitInto(_ view: Control, _ frame: CGRect) {
  let (x, width) = snap(frame.minX, frame.width), (y, height) = snap(frame.minY, frame.height)
  let next = CGRect(x: x, y: y, width: width, height: height), before = view.spot
  if before != next { view.spot = next }
  // The position is new at once and only the picture slides over from the old one, so clicks and tests see the final position
  let across = before.minX - next.minX, down = before.minY - next.minY, far = hypot(across, down)
  if far != 0, far <= view.flex.glide, before.size == next.size, let layer = view.paper, !still {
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
  settle(view)
}
private extension PView {
  /// AppKit's views may have none
  var paper: CALayer? { layer }
  /// Where it is, not counting a swipe that has it moved aside
  #if os(macOS)
  var spot: CGRect { get { frame } set { frame = newValue } }
  #else
  var spot: CGRect {
    get { CGRect(x: center.x - bounds.width / 2, y: center.y - bounds.height / 2, width: bounds.width, height: bounds.height) }
    set {
      if bounds.size != newValue.size { bounds.size = newValue.size }
      center = CGPoint(x: newValue.midX, y: newValue.midY)
    }
  }
  #endif
}

func settle(_ view: Control) {
  if let box = view as? Box { return box.place() }
  if let scroll = view as? Scroll {
    if scroll.sideways {
      scroll.fit(CGSize(width: max(scroll.bounds.width, scroll.content.natural(0).width), height: scroll.bounds.height))
      scroll.content.place()
      if scroll.report() { root(of: scroll)?.again = true }
      return
    }
    #if os(macOS)
    scroll.tile() // let the system work out the room for scroll bars and the toolbar first
    let width = scroll.contentSize.width
    #else
    let width = scroll.room
    #endif
    // A fixed height belongs to the scroller; the content inside keeps its own height
    scroll.fit(CGSize(width: width, height: ceil(tall(scroll.content, width))))
    scroll.content.place()
    if scroll.report() { root(of: scroll)?.again = true }
    scroll.revealTarget()
    return
  }
  if let wrapper = view.wrapping {
    if wrapper.content.frame != wrapper.bounds { wrapper.content.frame = wrapper.bounds }
    wrapper.content.place()
  }
}
/// The height of scrolled content is not limited by the outer height, so it is measured separately.
/// Marks everything from the change up to the root. What only moved, or changed inside something of a fixed size, leaves the sizes of everything around it as they were.
func mark(_ view: PView, moved: Bool = false) {
  var at: PView? = view, same = moved
  while let v = at {
    if let root = v as? Root { return root.invalidate() }
    if let flex = control(v)?.flex {
      flex.dirty = true
      if !same {
        flex.forget()
        same = v !== view && flex.width != nil && flex.height != nil
      }
    }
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
    #if os(tvOS)
    defer { Focus.soon() }
    #endif
    for _ in 0..<4 {
      again = false
      fit()
      for view in subviews.lazy.compactMap(control) {
        let room = room(for: view)
        if view.frame != room { view.frame = room }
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
  private func room(for view: Control) -> CGRect { bounds }
  #else
  override func layoutSubviews() { super.layoutSubviews(); flush() }
  override func didMoveToWindow() { super.didMoveToWindow(); Keyboard.watch(self) }
  override func safeAreaInsetsDidChange() { super.safeAreaInsetsDidChange(); stale() }
  /// Keeps clear of everything the system covers: the status bar, the home indicator, the keyboard
  var safe = false
  private func room(for view: Control) -> CGRect {
    // The sides are kept clear in any case: a sidebar floats there, and in landscape the camera is there
    let inset = safeAreaInsets, all = safe
    if view.edged { return bounds }
    let side = bare ? sides : inset
    return bounds.inset(by: UIEdgeInsets(top: all ? inset.top : 0, left: side.left, bottom: all ? max(inset.bottom, Keyboard.over(self)) : 0, right: side.right))
  }
  /// The page in it has no bar
  var bare = false
  /// What of the sides is really covered. An iPhone Duo keeps a column free for the bar in every stack of pages, also in a card that is nowhere near it
  private var sides: UIEdgeInsets {
    guard let window else { return safeAreaInsets }
    // A page that is sliding in is measured where it will end up
    let place: UIView = sequence(first: self, next: { $0.superview }).first { $0 is Stack } ?? self, at = place.convert(place.bounds, to: window)
    return UIEdgeInsets(top: 0, left: min(safeAreaInsets.left, max(0, window.safeAreaInsets.left - at.minX)), bottom: 0, right: min(safeAreaInsets.right, max(0, window.safeAreaInsets.right - (window.bounds.maxX - at.maxX))))
  }
  /// What the system covers changed, and everything that keeps clear of it has to be laid out again
  func stale() {
    func dirty(_ view: PView) {
      if let control = control(view), control.keeping == nil { control.flex.dirty = true; control.subviews.forEach(dirty) }
    }
    subviews.forEach(dirty)
    invalidate()
  }
  #endif
}

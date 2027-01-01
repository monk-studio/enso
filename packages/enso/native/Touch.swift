// What fingers do on iOS: tap, hold for a menu, swipe a row aside, pick a row up to move it. What a TV has instead is in TV.swift.
#if !os(macOS)
import JavaScriptCore
import UIKit

/// Holding a finger on it opens its menu; on a TV, holding Select
final class Held: NSObject, UIContextMenuInteractionDelegate {
  private unowned let box: Box
  private lazy var interaction = UIContextMenuInteraction(delegate: self)
  init(_ box: Box) { self.box = box }
  func update() { if box.flex.menu != nil { if interaction.view == nil { box.addInteraction(interaction) } } else if interaction.view != nil { box.removeInteraction(interaction) } }
  func contextMenuInteraction(_ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint) -> UIContextMenuConfiguration? {
    let items = menuItems(box.flex.openMenu())
    return items.isEmpty ? nil : UIContextMenuConfiguration(actionProvider: { _ in UIMenu(children: items) })
  }
  func contextMenuInteraction(_ interaction: UIContextMenuInteraction, configuration: UIContextMenuConfiguration, highlightPreviewForItemWithIdentifier identifier: any NSCopying) -> UITargetedPreview? {
    guard box.window != nil else { return nil }
    let look = UIPreviewParameters(), edge = min(box.bounds.width, box.bounds.height) < 80 ? 0.0 : -6.0
    look.backgroundColor = cardColor
    look.visiblePath = UIBezierPath(roundedRect: box.bounds.insetBy(dx: edge, dy: edge), cornerRadius: max(box.radius, 12))
    return UITargetedPreview(view: box, parameters: look)
  }
}

#endif

#if os(iOS)
extension Box {
  // A container that is only for layout does not block touches; what is below stays within reach
  override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
    if flex.leaving { return nil }
    let hit = super.hitTest(point, with: event)
    return hit === self && !solid && !grip && flex.menu == nil && flex.handlers["onPress"] == nil && flex.handlers["onDoublePress"] == nil ? nil : hit
  }
  override func point(inside point: CGPoint, with event: UIEvent?) -> Bool { super.point(inside: point, with: event) || swipe?.covers(point) == true }

  override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
    // With a row moved aside, the first touch anywhere only puts it back
    if let open = Swipe.open { return open.close() }
    if act != nil { pressed = true } else { super.touchesBegan(touches, with: event) }
  }
  override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
    guard act != nil else { return super.touchesMoved(touches, with: event) }
    if let touch = touches.first, !bounds.insetBy(dx: -20, dy: -20).contains(touch.location(in: self)) { pressed = false }
  }
  override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
    guard act != nil else { return super.touchesEnded(touches, with: event) }
    if pressed { pressed = false; act?(NSNull()) }
  }
  override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
    pressed = false
    super.touchesCancelled(touches, with: event)
  }
  func dim(animated: Bool = false) {
    let next = base * (off ? 0.5 : 1) * (pressed ? 0.5 : 1)
    if animated { UIView.animate(withDuration: 0.25, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) { self.alpha = next } } else { alpha = next }
  }
  override func safeAreaInsetsDidChange() { super.safeAreaInsetsDidChange(); if flex.belowToolbar { mark(self) } }

  // ---- Screen readers: something to press is one thing, and what else can be done with it is offered as actions ----
  override var isAccessibilityElement: Bool { get { flex.handlers["onPress"] != nil || flex.handlers["onDoublePress"] != nil } set {} }
  override var accessibilityTraits: UIAccessibilityTraits {
    get { UIAccessibilityTraits.button.union(chosen ? .selected : []).union(off ? .notEnabled : []) }
    set {}
  }
  override func accessibilityActivate() -> Bool { act?(NSNull()); return act != nil }
  override var accessibilityCustomActions: [UIAccessibilityCustomAction]? {
    get {
      func buttons(_ view: UIView) -> [UIButton] { view.isHidden ? [] : view.subviews.flatMap { ($0 as? UIButton).map { [$0] } ?? buttons($0) } }
      let inner = buttons(self).filter { $0.isEnabled && !$0.showsMenuAsPrimaryAction }.map { button in
        UIAccessibilityCustomAction(name: button.accessibilityLabel ?? "") { _ in button.sendActions(for: .primaryActionTriggered); return true }
      }
      return inner + (swipe?.items() ?? []).map { item in UIAccessibilityCustomAction(name: item.title) { _ in item.run(); return true } }
    }
    set {}
  }
}

/// A row that moves aside and shows what can be done with it. Let go early and it falls back, halfway and it stays open, all the way and the first thing happens
final class Swipe: NSObject, UIGestureRecognizerDelegate {
  struct Item { let title: String, symbol: String, danger: Bool, run: () -> Void }
  private(set) static weak var open: Swipe?
  private unowned let box: Box
  private let pan = UIPanGestureRecognizer(), strip = UIView()
  private var buttons: [UIButton] = [], actions: [Item] = [], from: CGFloat = 0, full = false
  private let wide: CGFloat = 76
  /// How far it is moved
  private(set) var shift: CGFloat = 0
  init(_ box: Box) {
    self.box = box
    super.init()
    pan.delegate = self
    pan.addTarget(self, action: #selector(moved))
    box.addGestureRecognizer(pan)
    strip.clipsToBounds = true
  }
  func items() -> [Item] {
    guard let list = box.flex.swipe?.invokeMethod("open", withArguments: []), let count = list.objectForKeyedSubscript("length")?.toInt32() else { return [] }
    return (0..<Int(count)).map { i in
      let item = list.atIndex(i)!, get = { (key: String) in item.objectForKeyedSubscript(key).flatMap { $0.isUndefined ? nil : $0 } }
      return Item(title: get("title")?.toString() ?? "", symbol: get("symbol")?.toString() ?? "", danger: get("danger")?.toBool() ?? false) { item.invokeMethod("onSelect", withArguments: []) }
    }
  }
  func covers(_ point: CGPoint) -> Bool { shift > 0 && point.x >= box.bounds.maxX && point.x <= box.bounds.maxX + shift && point.y >= 0 && point.y <= box.bounds.height }
  func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
    let v = pan.velocity(in: box)
    return abs(v.x) > abs(v.y) * 1.2 && (v.x < 0 || shift > 0) && (shift > 0 || !items().isEmpty)
  }
  @objc private func moved() {
    switch pan.state {
    case .began:
      if Swipe.open !== self { Swipe.open?.close() }
      from = shift
      if shift == 0 { prepare() }
      Swipe.open = self
    case .changed:
      let next = max(0, from - pan.translation(in: box.superview).x), past = next > box.bounds.width * 0.55
      if past != full { full = past; UIImpactFeedbackGenerator(style: .medium).impactOccurred(); UIView.animate(withDuration: 0.2) { self.place(next) } } else { place(next) }
    case .ended:
      if full { return perform(0) }
      let all = wide * CGFloat(actions.count)
      if shift + -pan.velocity(in: box).x * 0.1 > all / 2 { spring { self.place(all) } } else { close() }
    default: close()
    }
  }
  private func prepare() {
    actions = items()
    strip.subviews.forEach { $0.removeFromSuperview() }
    buttons = actions.enumerated().map { i, item in
      var look = UIButton.Configuration.filled()
      look.baseBackgroundColor = item.danger ? .systemRed : .systemGray
      look.background.cornerRadius = 0
      look.image = UIImage(systemName: item.symbol)
      let button = UIButton(configuration: look)
      button.accessibilityLabel = item.title
      button.addAction(UIAction { [unowned self] _ in perform(i) }, for: .primaryActionTriggered)
      strip.addSubview(button)
      return button
    }
    box.addSubview(strip)
  }
  /// The strip sits past the right edge, so moving the row moves it into view
  private func place(_ next: CGFloat) {
    shift = next
    box.transform = CGAffineTransform(translationX: -next, y: 0)
    strip.frame = CGRect(x: box.bounds.maxX, y: 0, width: next, height: box.bounds.height)
    let each = next / CGFloat(max(1, buttons.count))
    // From the right: the first one is at the edge, and takes all the room once the swipe is long enough
    for (i, button) in buttons.enumerated() { button.frame = full ? (i == 0 ? strip.bounds : .zero) : CGRect(x: next - each * CGFloat(i + 1), y: 0, width: each, height: box.bounds.height) }
  }
  private func spring(_ change: @escaping () -> Void, then: @escaping () -> Void = {}) {
    UIView.animate(withDuration: 0.35, delay: 0, usingSpringWithDamping: 1, initialSpringVelocity: 0, options: [.allowUserInteraction, .beginFromCurrentState], animations: change) { _ in then() }
  }
  func close() {
    if Swipe.open === self { Swipe.open = nil }
    full = false
    spring { self.place(0) } then: { if self.shift == 0 { self.strip.removeFromSuperview() } }
  }
  func perform(_ i: Int) {
    let run = actions[i].run
    close()
    run()
  }
}

/// Picks up a row by its handle. It listens on the scroller rather than on the row, which goes away as soon as it is picked up
final class Grip: NSObject, UIGestureRecognizerDelegate {
  private unowned let scroll: Scroll
  private let press = UILongPressGestureRecognizer()
  private var drag: ((Any) -> Void)?
  init(_ scroll: Scroll) {
    self.scroll = scroll
    super.init()
    press.minimumPressDuration = 0
    press.delegate = self
    press.addTarget(self, action: #selector(moved))
    scroll.addGestureRecognizer(press)
  }
  private func handle(_ view: UIView?) -> Box? { sequence(first: view ?? scroll, next: \.superview).prefix { $0 !== scroll }.lazy.compactMap { $0 as? Box }.first { $0.grip } }
  func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
    guard let handle = handle(touch.view), let found = handle.draggable, found.scroll === scroll else { return false }
    drag = found.drag
    return true
  }
  @objc private func moved() {
    let y = press.location(in: scroll).y - scroll.contentOffset.y
    switch press.state {
    case .began: UISelectionFeedbackGenerator().selectionChanged(); tell("begin", y)
    case .changed: tell("move", y)
    case .ended: tell("end", y); drag = nil
    default: tell("cancel", y); drag = nil
    }
  }
  /// Only says where the finger is, from the top edge of what is visible; where the row lands is up to JS
  private func tell(_ phase: String, _ y: CGFloat) { drag?(["phase": phase, "y": Double(y)] as [String: Any]) }
}


/// Small taps in the hand
enum Feel {
  private static let choice = UISelectionFeedbackGenerator(), press = UIImpactFeedbackGenerator(style: .light), done = UINotificationFeedbackGenerator()
  static func it(_ what: String) {
    switch what {
    case "choice": choice.selectionChanged()
    case "press": press.impactOccurred()
    default: done.notificationOccurred(.success)
    }
  }
}
#endif

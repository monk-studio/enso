// What a TV has instead of fingers: the focus, which is on one thing at a time, and a remote. Also the controls UIKit does not have on tvOS.
//
// UIKit moves the focus by where things are, and scrolls along. Here it is only said what can have it (whatever can be pressed), what it
// does there, and which buttons of the remote go to JS.
#if os(tvOS)
import JavaScriptCore
import UIKit

/// Follows the focus, and brings it where JS wants it
enum Focus {
  private struct Inside { weak var view: UIView? }
  /// Every control the focus is on or in, from the inside out
  private static var inside: [Inside] = []
  private static weak var wanted: UIView?
  /// What got the focus last because it was asked for, and since when
  private static weak var given: UIView?
  private static var since = 0.0
  private static var due = false

  static func start() {
    NotificationCenter.default.addObserver(forName: UIFocusSystem.didUpdateNotification, object: nil, queue: nil) { note in
      guard let context = note.userInfo?[UIFocusSystem.focusUpdateContextUserInfoKey] as? UIFocusUpdateContext else { return }
      let next = context.nextFocusedItem as? UIView, user = !context.focusHeading.isDisjoint(with: [.up, .down, .left, .right])
      // What the system picked for want of anything better is nothing to come back to
      if let next, user || next === wanted { remember(next) }
      if user { wanted = nil; given = nil } // gone somewhere else since
      // Once a page has gone away, the system at times chooses again a moment later, and then takes the first thing there is
      else if wanted == nil, let back = given, next !== back, context.previouslyFocusedItem === back, CACurrentMediaTime() - since < 0.5, back.window != nil, back.canBecomeFocused { wanted = back }
      moved(to: next, note.userInfo?[UIFocusSystem.animationCoordinatorUserInfoKey] as? UIFocusAnimationCoordinator)
    }
  }
  static func remember(_ view: UIView) { for case let box as Box in sequence(first: view.superview, next: { $0?.superview }) { box.recent = view } }
  private static func moved(to next: UIView?, _ coordinator: UIFocusAnimationCoordinator?) {
    let around = sequence(first: next, next: { $0?.superview }).compactMap { $0 }.filter { control($0) != nil && !($0 is Wrapper) } // a wrapper shares its content's callbacks
    let before = inside.compactMap(\.view)
    inside = around.map { Inside(view: $0) }
    for case let box as Box in around where box !== next { box.group?.inside = true }
    for view in before where !around.contains(view) {
      (view as? Box)?.group?.inside = false
      if !(view is Input) { control(view)?.flex.handlers["onFocus"]?(false) } // an input's is about typing in it
    }
    for view in around where !before.contains(view) { if !(view is Input) { control(view)?.flex.handlers["onFocus"]?(true) } }
    for case let box as Box in before where box !== next { lift(box, false, coordinator) }
    if next != nil { soon() } // that was the system's choice; now it can be asked for another
    if let box = next as? Box { lift(box, true, coordinator) }
  }
  private static func lift(_ box: Box, _ on: Bool, _ coordinator: UIFocusAnimationCoordinator?) {
    guard on ? box.lifts : box.lifted else { return }
    box.lifted = on
    guard UIView.areAnimationsEnabled, let coordinator else { return box.raise() }
    if on { coordinator.addCoordinatedFocusingAnimations({ _ in box.raise() }, completion: nil) } else { coordinator.addCoordinatedUnfocusingAnimations({ _ in box.raise() }, completion: nil) }
  }

  /// It may not be on screen yet, or have no size; then it gets the focus once it does
  static func want(_ view: UIView) { wanted = view; soon() }
  static func soon() {
    if due || wanted == nil { return }
    due = true
    DispatchQueue.main.async { due = false; give() }
  }
  private static func give() {
    guard let view = wanted, view.window != nil, !view.bounds.isEmpty else { return }
    // While nothing has it yet, a page slides in, or the keyboard goes away, a request may not count. So it stays until the focus moves next (see `moved`)
    if !give(to: view) { wanted = view }
  }
  /// UIKit ignores a request for a place the focus is not in. So this asks the box that has both in it, which then says where (`first`)
  @discardableResult static func give(to view: UIView) -> Bool {
    guard let system = UIFocusSystem.focusSystem(for: view) else { return false }
    let now = system.focusedItem as? UIView
    wanted = view
    defer { wanted = nil }
    let both = sequence(first: view, next: \.superview).first { $0 is Box && $0 !== view && now?.isDescendant(of: $0) == true }
    system.requestFocusUpdate(to: both ?? view)
    system.updateFocusIfNeeded()
    guard system.focusedItem === view else { return false }
    // Giving it back does not start the time again, so this cannot go on for good
    if given !== view || CACurrentMediaTime() - since > 0.5 { given = view; since = CACurrentMediaTime() }
    return true
  }
  /// A page is on screen again: back to what had the focus there, unless something else is asked for
  static func back(to page: Box) { if wanted == nil, let last = page.recent, last.isDescendant(of: page), last.canBecomeFocused { want(last) } }
  /// What should have the focus first in a part that has just appeared
  static func first(in view: UIView) -> UIView? { wanted.flatMap { $0.isDescendant(of: view) && !$0.bounds.isEmpty ? $0 : nil } }
}

/// Lets the focus into a box from anywhere beside it
final class Group {
  private unowned let box: Box
  private let guide = UIFocusGuide()
  init(_ box: Box) {
    self.box = box
    box.addLayoutGuide(guide)
    NSLayoutConstraint.activate([
      guide.leftAnchor.constraint(equalTo: box.leftAnchor), guide.rightAnchor.constraint(equalTo: box.rightAnchor),
      guide.topAnchor.constraint(equalTo: box.topAnchor), guide.bottomAnchor.constraint(equalTo: box.bottomAnchor),
    ])
    guide.preferredFocusEnvironments = [box]
  }
  deinit { guide.owningView?.removeLayoutGuide(guide) }
  /// While the focus is inside, the guide is out of its way
  var inside = false { didSet { guide.isEnabled = !inside } }
}

/// Takes some of the remote's buttons
protocol Listens: UIView {
  var repeats: Bool { get }
  func hears(_ key: Remote.Key) -> Bool
  func tell(_ key: Remote.Key)
}

extension Box: Listens {
  func hears(_ key: Remote.Key) -> Bool { remote.hears(key) }
  func tell(_ key: Remote.Key) { remote.tell(key) }
  override var canBecomeFocused: Bool { !off && !flex.leaving && (act != nil || flex.handlers["onMove"] != nil) }
  /// What is under something one can see through can still have the focus
  override var isTransparentFocusItem: Bool { (backgroundColor?.resolvedColor(with: traitCollection).cgColor.alpha ?? 0) < 1 }
  override var preferredFocusEnvironments: [any UIFocusEnvironment] {
    if canBecomeFocused { return super.preferredFocusEnvironments }
    // Back to what had it last, such as the button that opened the page on top
    let last = recent.flatMap { $0.isDescendant(of: self) && $0.canBecomeFocused && !$0.bounds.isEmpty ? $0 : nil }
    return [Focus.first(in: self), last].compactMap { $0 } + ordered
  }
  /// Directions that go to JS do not move the focus as well
  override func shouldUpdateFocus(in context: UIFocusUpdateContext) -> Bool {
    if flex.handlers["onMove"] != nil, context.previouslyFocusedItem === self, !context.focusHeading.isDisjoint(with: [.up, .down, .left, .right]) { return false }
    return super.shouldUpdateFocus(in: context)
  }
  override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
    if act != nil, isFocused, presses.contains(where: { $0.type == .select }) { pressed = true } else { super.pressesBegan(presses, with: event) }
  }
  override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
    guard pressed, presses.contains(where: { $0.type == .select }) else { return super.pressesEnded(presses, with: event) }
    pressed = false
    Focus.remember(self)
    act?(NSNull())
  }
  override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
    pressed = false
    super.pressesCancelled(presses, with: event)
  }
  func dim(animated: Bool = false) {
    let draw = { [self] in alpha = base * (off && dims ? 0.5 : 1); raise() }
    if animated || pressed { UIView.animate(withDuration: 0.15, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction], animations: draw) } else { draw() }
  }
  func scaled(to next: CGFloat) {
    if size == next { return }
    size = next
    if window == nil || !UIView.areAnimationsEnabled { raise() } else { UIView.animate(withDuration: 0.15, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction, .curveEaseOut], animations: raise) }
  }
  /// As the system's own do it: what has the focus comes closer, and goes back while Select is down
  func raise() {
    let long = max(bounds.width, bounds.height, 1), up = lifted && !pressed
    let more = size * (up ? 1 + (rise.map { $0 / long } ?? min(0.1, 30 / long)) : 1)
    transform = more == 1 ? .identity : CGAffineTransform(scaleX: more, y: more)
    layer.zPosition = lifted ? 1 : 0
    if let swells {
      // The part beyond its bounds is a shadow with a sharp edge, in the same color
      let all = up ? bounds.insetBy(dx: -swells.side, dy: -swells.top) : bounds
      layer.shadowColor = backgroundColor?.cgColor
      layer.shadowOpacity = up ? 1 : 0
      layer.shadowRadius = 0
      layer.shadowOffset = .zero
      layer.shadowPath = UIBezierPath(roundedRect: all, cornerRadius: min(radius + min(swells.side, swells.top) + (swells.side == 0 ? swells.top : 0), all.height / 2)).cgPath
      return
    }
    layer.shadowColor = UIColor.black.cgColor
    layer.shadowOpacity = up ? 0.35 : 0
    layer.shadowRadius = 20
    layer.shadowOffset = CGSize(width: 0, height: 16)
    layer.shadowPath = up ? UIBezierPath(roundedRect: bounds, cornerRadius: radius).cgPath : nil
  }

  override var isAccessibilityElement: Bool { get { act != nil } set {} }
  override var accessibilityTraits: UIAccessibilityTraits {
    get { (act == nil ? [] : UIAccessibilityTraits.button).union(chosen ? .selected : []).union(off ? .notEnabled : []) }
    set {}
  }
  override func accessibilityActivate() -> Bool { act?(NSNull()); return act != nil }
}

// MARK: The remote

/// Hears the buttons that JS wants to know about while the focus is on a box, or in it. The ones nobody wants go on to the system: Menu leaves a page, and the app
final class Remote: NSObject {
  static let events: Set = ["onMove", "onExit", "onPlayPause"]
  enum Key: String { case up, down, left, right, menu, play }
  private unowned let box: Box
  private var listening = false
  init(_ box: Box) { self.box = box }

  /// Whether this box has a use for it right now
  func hears(_ key: Key) -> Bool {
    if box.off { return false }
    switch key {
    case .menu: return box.keepsExit && box.flex.handlers["onExit"] != nil
    case .play: return box.flex.handlers["onPlayPause"] != nil
    default: return box.isFocused && box.flex.handlers["onMove"] != nil
    }
  }
  func tell(_ key: Key) {
    switch key {
    case .menu: box.flex.handlers["onExit"]?(NSNull())
    case .play: box.flex.handlers["onPlayPause"]?(NSNull())
    default: box.flex.handlers["onMove"]?(key.rawValue)
    }
  }
  func listen() {
    if listening { return }
    listening = true
    Remote.attach(to: box)
  }
  static func attach(to view: Listens) {
    view.addGestureRecognizer(Presses(hears: { [unowned view] in view.hears($0) }, tell: { [unowned view] in view.tell($0) }, again: { [unowned view] in view.repeats }))
    for swipe in Swipes.all(hears: { [unowned view] in view.hears($0) }, tell: { [unowned view] in view.tell($0) }) { view.addGestureRecognizer(swipe) }
  }
}

/// A button going down and up again. The system's tap recognizer also looks at the finger on the touch surface, and gives up when that slides a little
final class Presses: UIGestureRecognizer {
  private let hears: (Remote.Key) -> Bool, tell: (Remote.Key) -> Void, again: () -> Bool
  private var down: Remote.Key?
  /// Runs while a direction is held that is to go on
  private var held: Timer?, repeated = false
  init(hears: @escaping (Remote.Key) -> Bool, tell: @escaping (Remote.Key) -> Void, again: @escaping () -> Bool = { false }) {
    (self.hears, self.tell, self.again) = (hears, tell, again)
    super.init(target: nil, action: nil)
    addTarget(self, action: #selector(pressed))
    allowedTouchTypes = []
    allowedPressTypes = Presses.keys.keys.map { NSNumber(value: $0.rawValue) }
  }
  private static let keys: [UIPress.PressType: Remote.Key] = [.upArrow: .up, .downArrow: .down, .leftArrow: .left, .rightArrow: .right, .menu: .menu, .playPause: .play]
  override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent) {
    guard down == nil, let press = presses.first, let key = Presses.keys[press.type], hears(key) else { state = .failed; return }
    down = key
    if key == .menu || key == .play || !again() { return }
    held = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: false) { [weak self] _ in
      self?.held = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] _ in self?.go(on: key) }
    }
  }
  private func go(on key: Remote.Key) {
    guard down == key, hears(key) else { return stop() }
    repeated = true
    tell(key)
  }
  private func stop() { held?.invalidate(); held = nil }
  override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent) {
    stop()
    guard let down else { return }
    heard = repeated ? nil : down // what it was held for has happened
    state = .recognized
  }
  /// Only now has the system settled whose button it was. Something that went away any earlier would leave Menu to the system too, which then closes the whole cover
  private var heard: Remote.Key?
  @objc private func pressed() { if let key = heard { heard = nil; tell(key) } }
  override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent) { stop(); state = .cancelled }
  override func reset() { super.reset(); stop(); down = nil; repeated = false }
}

/// The same directions, by a finger sliding over the touch surface
private final class Swipes: UISwipeGestureRecognizer, UIGestureRecognizerDelegate {
  private var hears: () -> Bool = { false }, tell: () -> Void = {}
  static func all(hears: @escaping (Remote.Key) -> Bool, tell: @escaping (Remote.Key) -> Void) -> [Swipes] {
    [(UISwipeGestureRecognizer.Direction.up, Remote.Key.up), (.down, .down), (.left, .left), (.right, .right)].map { direction, key in
      let swipe = Swipes()
      swipe.direction = direction
      swipe.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.indirect.rawValue)]
      (swipe.hears, swipe.tell) = ({ hears(key) }, { tell(key) })
      swipe.delegate = swipe
      swipe.addTarget(swipe, action: #selector(moved))
      return swipe
    }
  }
  func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool { hears() }
  @objc private func moved() { tell() }
}

// MARK: Controls UIKit does not have here

/// A mark that is set or not, as there are no switches on a TV
final class Toggle: UIButton, Control {
  let flex = Flex()
  private(set) var isOn = false
  init() {
    super.init(frame: .zero)
    addAction(UIAction { [unowned self] _ in setOn(!isOn, animated: true); sendActions(for: .valueChanged) }, for: .primaryActionTriggered)
    addAction(UIAction { [unowned self] _ in flex.handlers["onChange"]?(isOn) }, for: .valueChanged)
    look()
  }
  func setOn(_ on: Bool, animated: Bool) { isOn = on; look() }
  private func look() {
    var next = UIButton.Configuration.gray()
    next.cornerStyle = .capsule
    next.image = UIImage(systemName: isOn ? "checkmark.circle.fill" : "circle")
    configuration = next
    accessibilityValue = isOn ? "1" : "0"
  }
  func set(_ key: String, _ value: Any) -> Bool {
    switch key {
    case "value": if let on = value as? Bool, on != isOn { setOn(on, animated: window != nil) }
    case "enabled": isEnabled = value as? Bool ?? true
    case "label": accessibilityLabel = value as? String
    default: return false
    }
    return true
  }
  func natural(_ maxWidth: CGFloat) -> CGSize { intrinsicContentSize }
  required init?(coder: NSCoder) { fatalError() }
}

/// A bar that left and right move by a twentieth while the focus is on it
final class Slider: UIControl, Control, Listens {
  let flex = Flex()
  var repeats: Bool { true }
  private(set) var dragging = false
  private(set) var value = 0.0
  private(set) var maximum = 1.0
  private let track = UIView(), filled = UIView()
  private var wanted = 0.0, before = 0.0
  init() {
    super.init(frame: .zero)
    isAccessibilityElement = true
    accessibilityTraits = .adjustable
    track.clipsToBounds = true
    track.addSubview(filled)
    addSubview(track)
    Remote.attach(to: self)
  }
  func hears(_ key: Remote.Key) -> Bool { isFocused && (key == .left || key == .right) }
  func tell(_ key: Remote.Key) { step(key == .left ? -1 : 1) }
  required init?(coder: NSCoder) { fatalError() }
  func set(_ key: String, _ value: Any) -> Bool {
    switch key {
    case "value": wanted = Double(number(value)); if !dragging { self.value = wanted }
    case "max": maximum = Double(number(value))
    case "look": break // there is only this one
    case "label": accessibilityLabel = value as? String
    default: return false
    }
    paint()
    return true
  }
  var part: Double { maximum > 0 ? min(1, max(0, value / maximum)) : 0 }
  func hold() { dragging = true; before = value }
  func move(to next: Double) { value = min(maximum, max(0, next)); paint(); flex.handlers["onSlide"]?(value) }
  func letGo() {
    dragging = false
    if value != before { flex.handlers["onChange"]?(value) } else { value = wanted }
    flex.handlers["onSlide"]?(NSNull())
    paint()
  }
  private func step(_ by: Double) { hold(); move(to: value + by * maximum / 20); letGo() }
  override var canBecomeFocused: Bool { isEnabled }
  override func shouldUpdateFocus(in context: UIFocusUpdateContext) -> Bool {
    if context.previouslyFocusedItem === self, !context.focusHeading.isDisjoint(with: [.left, .right]) { return false }
    return super.shouldUpdateFocus(in: context)
  }
  override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
    super.didUpdateFocus(in: context, with: coordinator)
    coordinator.addCoordinatedAnimations({ self.paint() })
  }
  var thick: CGFloat { isFocused ? 20 : 12 }
  private func paint() {
    track.frame = CGRect(x: 0, y: (bounds.height - thick) / 2, width: bounds.width, height: thick)
    track.layer.cornerRadius = thick / 2
    track.backgroundColor = .label.withAlphaComponent(0.2)
    filled.backgroundColor = .label.withAlphaComponent(isFocused ? 1 : 0.6)
    filled.frame = CGRect(x: 0, y: 0, width: bounds.width * part, height: thick)
  }
  override func layoutSubviews() { super.layoutSubviews(); paint() }
  func natural(_ maxWidth: CGFloat) -> CGSize { CGSize(width: min(maxWidth, 400), height: 40) }
  override var accessibilityValue: String? { get { "\(Int(part * 100))%" } set {} }
  override func accessibilityIncrement() { step(1) }
  override func accessibilityDecrement() { step(-1) }
}
#endif

// UIKit's side of the controls in src/ui.ts and src/kit.ts. Pages, tabs and sheets are in Navigation.swift, fingers in Touch.swift.
#if os(iOS)
import JavaScriptCore
import UIKit

func phoneControl(_ type: String) -> Control? {
  switch type {
  case "icon-button": return IconButton()
  case "slider": return Slider()
  case "glass": return Glass()
  case "select": return Select()
  case "progress": return Progress()
  case "screen": return Screen()
  case "tabs": return Tabs()
  case "tab": return Tab()
  case "accessory": return Accessory()
  case "card": return Card()
  case "drawer": return Drawer()
  case "stack": return Stack()
  case "page": return Page()
  case "pane": return Pane()
  case "alert": return Alert()
  default: return nil
  }
}

/// Text as large as the user set it for the whole system, for an app that lets it follow
enum TextScale {
  fileprivate(set) static var on = false
  private static var category = UIContentSizeCategory.large, sizes: [CGFloat: CGFloat] = [:]
  /// Apple's styles and how large each normally is. They do not all grow alike
  private static let styles: [(size: CGFloat, style: UIFont.TextStyle)] = [
    (11, .caption2), (12, .caption1), (13, .footnote), (15, .subheadline), (16, .callout), (17, .body), (20, .title3), (22, .title2), (28, .title1), (34, .largeTitle),
  ]
  static func size(_ normal: CGFloat) -> CGFloat {
    if !on { return normal }
    if let known = sizes[normal] { return known }
    let near = styles.last { $0.size <= normal } ?? styles[0]
    let size = UIFont.preferredFont(forTextStyle: near.style, compatibleWith: UITraitCollection(preferredContentSizeCategory: category)).pointSize * normal / near.size
    sizes[normal] = size
    return size
  }
  /// Body text now, compared to what it normally is
  static var factor: Double { Double(size(17) / 17) }
  /// Returns whether text has to be drawn again
  static func follow(_ now: UIContentSizeCategory) -> Bool {
    if on, now == category { return false }
    on = true
    category = now
    sizes = [:]
    return true
  }
  static func redraw(_ view: UIView) {
    if let control = view as? Control { control.flex.dirty = true; control.flex.measured.removeAll(); (control as? Lettered)?.restyle() }
    inside(view).forEach(redraw)
    root(of: view)?.invalidate()
  }
}

final class Button: UIButton, Control {
  let flex = Flex()
  private var kind = "", text = "", symbol = "", large = false
  init() {
    super.init(frame: .zero)
    addAction(UIAction { [unowned self] _ in flex.handlers["onPress"]?(NSNull()) }, for: .primaryActionTriggered)
    flex.menuChanged = { [unowned self] in
      showsMenuAsPrimaryAction = flex.menu != nil
      menu = flex.menu == nil ? nil : lateMenu { [weak self] in self?.flex.openMenu() }
    }
    look()
  }
  func set(_ key: String, _ value: Any) -> Bool {
    switch key {
    case "text": text = value as? String ?? ""
    case "symbol": symbol = value as? String ?? ""
    case "kind": kind = value as? String ?? ""
    case "large": large = value as? Bool ?? false
    case "enabled": isEnabled = value as? Bool ?? true; return true
    default: return false
    }
    look()
    return true
  }
  private func look() {
    var next: UIButton.Configuration = switch kind {
    case "primary": .filled()
    case "plain": .plain()
    case "glass": .glass()
    case "glass-primary": .prominentGlass()
    default: .gray()
    }
    if large { next.buttonSize = .large }
    if kind == "plain" { next.contentInsets = .init(top: 6, leading: 0, bottom: 6, trailing: 0) } else { next.cornerStyle = .capsule }
    next.title = text
    next.titleLineBreakMode = .byTruncatingTail
    if !symbol.isEmpty { next.image = UIImage(systemName: symbol); next.imagePadding = 6; next.preferredSymbolConfigurationForImage = .init(scale: .medium) }
    configuration = next
  }
  func natural(_ maxWidth: CGFloat) -> CGSize { let size = intrinsicContentSize; return CGSize(width: min(maxWidth, size.width), height: size.height) }
  required init?(coder: NSCoder) { fatalError() }
}

final class Toggle: UISwitch, Control {
  let flex = Flex()
  init() {
    super.init(frame: .zero)
    addAction(UIAction { [unowned self] _ in flex.handlers["onChange"]?(isOn) }, for: .valueChanged)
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

/// An input that hides what is typed
final class Secret: Input {
  override init() { super.init(); isSecureTextEntry = true; textContentType = .password }
  required init?(coder: NSCoder) { fatalError() }
}
class Input: UITextField, UITextFieldDelegate, Lettered {
  let flex = Flex()
  private var bare = false, size = defaultFontSize
  init() {
    super.init(frame: .zero)
    borderStyle = .roundedRect
    returnKeyType = .done
    delegate = self
    addAction(UIAction { [unowned self] _ in flex.handlers["onInput"]?(text ?? "") }, for: .editingChanged)
    font = .systemFont(ofSize: legible(size))
  }
  func restyle() { font = .systemFont(ofSize: legible(size)) }
  func set(_ key: String, _ value: Any) -> Bool {
    switch key {
    case "value": if let s = value as? String, s != text { text = s }
    case "placeholder": placeholder = value as? String
    case "size": size = points(value); restyle()
    case "look": bare = true; borderStyle = .none; clearButtonMode = .never // it is all there is, so the UI around it has a button for that
    case "focus": focus(value as? Bool ?? false)
    case "expects": expect(value as? String ?? "")
    default: return false
    }
    return true
  }
  /// The keyboard to go with it, and no corrections where they only get in the way
  private func expect(_ what: String) {
    autocapitalizationType = .none
    autocorrectionType = .no
    switch what {
    case "url": keyboardType = .URL; textContentType = .URL; returnKeyType = .go
    case "username": textContentType = .username
    case "search": returnKeyType = .search; if !bare { clearButtonMode = .whileEditing }
    default: break
    }
  }
  override func didMoveToWindow() {
    super.didMoveToWindow()
    if flex.focus, window != nil { DispatchQueue.main.async { self.becomeFirstResponder() } }
  }
  private func focus(_ on: Bool) {
    if flex.focus == on { return }
    flex.focus = on
    if window != nil { if on { becomeFirstResponder() } else { resignFirstResponder() } }
  }
  func textFieldDidBeginEditing(_ field: UITextField) { flex.focus = true; flex.handlers["onFocus"]?(true) }
  func textFieldDidEndEditing(_ field: UITextField) { flex.focus = false; flex.handlers["onFocus"]?(false) }
  func textFieldShouldReturn(_ field: UITextField) -> Bool {
    if returnKeyType == .search || flex.handlers["onSubmit"] == nil { resignFirstResponder() }
    flex.handlers["onSubmit"]?(NSNull())
    return false
  }
  func natural(_ maxWidth: CGFloat) -> CGSize { CGSize(width: 120, height: bare ? ceil((font?.lineHeight ?? 22) + 4) : 40) }
  required init?(coder: NSCoder) { fatalError() }
}

/// Background, gradient and rounded corners. Layers do not follow light and dark mode by themselves, so they are colored again when it changes
class Surface: UIView {
  var fill: String? { didSet { backgroundColor = fill.map(platformColor) } }
  var radius: CGFloat = 0 { didSet { layer.cornerRadius = radius; layer.cornerCurve = .continuous; shade?.cornerRadius = radius } }
  /// A gradient from top to bottom, behind the content
  private var shade: CAGradientLayer?
  var gradient: [(at: Double, color: String)] = [] {
    didSet {
      if shade == nil {
        let layer = CAGradientLayer()
        layer.zPosition = -1
        self.layer.insertSublayer(layer, at: 0)
        shade = layer
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: Surface, _) in view.tone() }
      }
      tone()
    }
  }
  private func tone() {
    guard let shade else { return }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    shade.colors = gradient.map { platformColor($0.color).resolvedColor(with: traitCollection).cgColor }
    shade.locations = gradient.map { NSNumber(value: $0.at) }
    shade.frame = bounds
    CATransaction.commit()
  }
  override func layoutSubviews() { super.layoutSubviews(); if shade?.frame != bounds { tone() } }
}

// MARK: Scrolling

final class Scroll: UIScrollView, Control, Wrapper, UIScrollViewDelegate {
  let content = Box(.column)
  var flex: Flex { content.flex }
  private var reported: [Double] = []
  private var started = false
  private(set) var sideways = false
  private lazy var grip = Grip(self)
  init() {
    super.init(frame: .zero)
    alwaysBounceVertical = true
    contentInsetAdjustmentBehavior = .always
    keyboardDismissMode = .interactive
    delegate = self
    addSubview(content)
    _ = grip
  }
  required init?(coder: NSCoder) { fatalError() }

  func scrollViewDidScroll(_ scroll: UIScrollView) { if report() { root(of: self)?.flush() } }
  func scrollViewWillBeginDragging(_ scroll: UIScrollView) { browsed() }
  func browsed() {
    started = true
    Swipe.open?.close()
    flex.handlers["onBrowse"]?(NSNull())
  }
  override func adjustedContentInsetDidChange() {
    super.adjustedContentInsetDidChange()
    if !started { contentOffset.y = -adjustedContentInset.top }
    if report() { root(of: self)?.flush() }
  }
  /// A finger that lands on a button can still go on to scroll
  override func touchesShouldCancel(in view: UIView) -> Bool { !(view is Slider) }

  /// Tells JS when the visible area changed; returns whether it did.
  @discardableResult func report() -> Bool {
    guard let handler = flex.handlers["onViewport"] else { return false }
    let inset = adjustedContentInset
    let next = [contentOffset.y, bounds.width, bounds.height, inset.top, contentOffset.x, inset.bottom].map(Double.init)
    if next == reported || bounds.width <= 0 { return false }
    reported = next
    handler(["y": next[0], "width": next[1], "height": next[2], "top": next[3], "x": next[4], "bottom": next[5]])
    return true
  }
  /// The furthest it scrolls
  var last: CGFloat { max(-adjustedContentInset.top, contentSize.height - bounds.height + adjustedContentInset.bottom) }
  func fit(_ size: CGSize) {
    if !sideways {
      let under = max(0, Keyboard.over(self) - safeAreaInsets.bottom)
      if contentInset.bottom != under { contentInset.bottom = under; verticalScrollIndicatorInsets.bottom = under }
    }
    if content.frame.size != size { content.frame = CGRect(origin: .zero, size: size) }
    if contentSize != size { contentSize = size }
    if sideways { return }
    if !started, contentOffset.y != -adjustedContentInset.top { contentOffset.y = -adjustedContentInset.top }
    if let (y, smooth) = wanted {
      wanted = nil
      let to = CGPoint(x: 0, y: max(-adjustedContentInset.top, min(y, last)))
      if smooth { return glide(to) }
      started = true
      reported = [] // report wherever it ends up: JS thinks it reached y, but either end may have stopped it
      contentOffset = to
    } else if started, !isTracking, !isDecelerating, contentOffset.y > last { contentOffset.y = last } // there is less to scroll now
  }
  /// Where JS wants to scroll. It waits until the content's new height is laid out, so both take effect in the same frame.
  private var wanted: (y: CGFloat, smooth: Bool)?
  func set(_ key: String, _ value: Any) -> Bool {
    switch key {
    case "offset": if let to = value as? [String: Any], let y = to["y"] { wanted = (number(y), to["smooth"] as? Bool ?? false) }
    case "reveal": target = (value as? [String: Any])?["id"] as? String; if target == nil { revealed = nil }
    case "bare": showsVerticalScrollIndicator = value as? Bool != true
    case "sideways":
      sideways = value as? Bool ?? false
      alwaysBounceVertical = !sideways
      alwaysBounceHorizontal = sideways
      showsHorizontalScrollIndicator = false
      contentInsetAdjustmentBehavior = sideways ? .never : .always
    case "refreshing": if value as? Bool != true { refreshControl?.endRefreshing() }
    default: return content.set(key, value)
    }
    return true
  }
  /// Someone listens for a pull at the top
  func pullable() {
    if refreshControl != nil { return }
    let control = UIRefreshControl()
    control.addAction(UIAction { [unowned self] _ in flex.handlers["onRefresh"]?(NSNull()) }, for: .valueChanged)
    refreshControl = control
  }

  /// The control to scroll to the middle. Scrolls once it has a position
  private var target: String?
  private(set) var revealed: String?
  func revealTarget() {
    func search(_ view: UIView) -> UIView? {
      if (view as? Control)?.flex.id == target { return view }
      for child in view.subviews { if let found = search(child) { return found } }
      return nil
    }
    guard target != nil, let view = search(content) else { return }
    revealed = target
    target = nil
    let top = adjustedContentInset.top, seen = bounds.height - top - adjustedContentInset.bottom
    let middle = content.convert(view.bounds, from: view).midY
    glide(CGPoint(x: 0, y: max(-top, min(middle - top - seen / 2, last))))
  }
  private func glide(_ to: CGPoint) {
    let smooth = started && !UIAccessibility.isReduceMotionEnabled && UIView.areAnimationsEnabled
    started = true
    setContentOffset(to, animated: smooth)
  }
  func natural(_ maxWidth: CGFloat) -> CGSize { content.natural(maxWidth) }
}

/// How much of a view the keyboard covers
enum Keyboard {
  private static var frame = CGRect.null
  private static var roots = NSHashTable<Root>.weakObjects()
  static func watch(_ root: Root) { roots.add(root) }
  static func start() {
    NotificationCenter.default.addObserver(forName: UIResponder.keyboardWillChangeFrameNotification, object: nil, queue: .main) { note in
      guard let info = note.userInfo, let end = info[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect, end != frame else { return }
      frame = end
      let time = info[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double ?? 0.25, curve = info[UIResponder.keyboardAnimationCurveUserInfoKey] as? UInt ?? 7
      for root in roots.allObjects where root.window != nil {
        root.stale()
        UIView.animate(withDuration: time, delay: 0, options: .init(rawValue: curve << 16)) { root.layoutIfNeeded() }
      }
    }
  }
  static func over(_ view: UIView) -> CGFloat {
    guard !frame.isNull, let window = view.window, frame.width >= window.bounds.width - 1 else { return 0 } // a floating one covers nothing in particular
    let keys = window.convert(frame, from: window.screen.coordinateSpace), here = view.convert(view.bounds, to: window)
    return keys.minY < window.bounds.maxY ? max(0, min(here.height, here.maxY - keys.minY)) : 0
  }
}

// MARK: Buttons and sliders

func menuItems(_ items: JSValue?) -> [UIMenuElement] {
  guard let items, let count = items.objectForKeyedSubscript("length")?.toInt32(), count > 0 else { return [] }
  var groups: [[UIMenuElement]] = [[]]
  for i in 0..<Int(count) {
    let item = items.atIndex(i)!
    func get(_ key: String) -> JSValue? { item.objectForKeyedSubscript(key).flatMap { $0.isUndefined ? nil : $0 } }
    let title = get("title")?.toString() ?? "", image = get("symbol").flatMap { UIImage(systemName: $0.toString()) }
    if title == "-" { groups.append([]); continue }
    if let inner = get("items") { groups[groups.count - 1].append(UIMenu(title: title, image: image, children: menuItems(inner))); continue }
    var kind: UIMenuElement.Attributes = []
    if get("enabled")?.toBool() == false { kind.insert(.disabled) }
    if get("danger")?.toBool() == true { kind.insert(.destructive) }
    groups[groups.count - 1].append(UIAction(title: title, image: image, attributes: kind, state: get("checked")?.toBool() == true ? .on : .off) { _ in item.invokeMethod("onSelect", withArguments: []) })
  }
  groups.removeAll(where: \.isEmpty)
  return groups.count == 1 ? groups[0] : groups.map { UIMenu(options: .displayInline, children: $0) }
}
/// Asks JS for the items only at the moment it opens
func lateMenu(_ items: @escaping () -> JSValue?) -> UIMenu { UIMenu(children: [UIDeferredMenuElement.uncached { $0(menuItems(items())) }]) }
extension Flex { func openMenu() -> JSValue? { menu?.invokeMethod("open", withArguments: []) } }

extension UIView {
  /// Fingers need more room than some controls take up
  func near(_ point: CGPoint) -> Bool { bounds.insetBy(dx: min(0, (bounds.width - 44) / 2), dy: min(0, (bounds.height - 44) / 2)).contains(point) }
}

final class IconButton: UIButton, Lettered {
  let flex = Flex()
  private var name = "", size: CGFloat = 17, weight = UIImage.SymbolWeight.medium, color = "label", glass = false
  init() {
    super.init(frame: .zero)
    addAction(UIAction { [unowned self] _ in flex.handlers["onPress"]?(NSNull()) }, for: .primaryActionTriggered)
    flex.menuChanged = { [unowned self] in
      showsMenuAsPrimaryAction = flex.menu != nil
      menu = flex.menu == nil ? nil : lateMenu { [weak self] in self?.flex.openMenu() }
    }
  }
  func set(_ key: String, _ value: Any) -> Bool {
    switch key {
    case "symbol": name = value as? String ?? ""
    case "size": size = points(value)
    case "weight": weight = textWeight(value).symbolWeight()
    case "glass": glass = value as? Bool ?? false
    case "color": color = value as? String ?? "label"; tintColor = platformColor(color); return true
    case "label": accessibilityLabel = value as? String; return true
    case "enabled": isEnabled = value as? Bool ?? true; return true
    default: return false
    }
    restyle()
    return true
  }
  func restyle() {
    // Large text makes the symbol larger, but in glass of a fixed size not so large that it touches the edge
    let most = glass ? max(size, (flex.height ?? .infinity) * 0.6) : .infinity
    let drawn = UIImage.SymbolConfiguration(pointSize: min(legible(size), most), weight: weight, scale: .medium)
    if glass {
      var look = UIButton.Configuration.glass()
      look.cornerStyle = .capsule
      look.contentInsets = .zero
      look.preferredSymbolConfigurationForImage = drawn
      if configuration?.image != nil { configuration = look; layoutIfNeeded() } // it keeps a symbol at the size it first had, unless that is gone for a moment
      look.image = UIImage(systemName: name)
      configuration = look
    } else { setImage(UIImage(systemName: name, withConfiguration: drawn), for: .normal) }
    if color == "label" { tintColor = .label }
  }
  override func point(inside point: CGPoint, with event: UIEvent?) -> Bool { near(point) }
  func natural(_ maxWidth: CGFloat) -> CGSize { let side = max(legible(size) + 17, glass ? 44 : 0); return CGSize(width: side, height: side) }
  required init?(coder: NSCoder) { fatalError() }
}

/// The system's slider, or with look "bar" one without a thumb, which grows thicker under the finger
/// Tests slide it like a Slider: to this value, and let go
protocol Slides: UIView { func slide(to value: Double) }
final class Slider: UIControl, Control {
  let flex = Flex()
  private(set) var dragging = false
  private(set) var value = 0.0
  private(set) var maximum = 1.0
  private let system = UISlider(), track = UIView(), filled = UIView(), tick = UISelectionFeedbackGenerator()
  private var bar = false
  init() {
    super.init(frame: .zero)
    isAccessibilityElement = true
    accessibilityTraits = .adjustable
    addSubview(system)
    system.addAction(UIAction { [unowned self] _ in move(to: Double(system.value)) }, for: .valueChanged)
    system.addAction(UIAction { [unowned self] _ in hold() }, for: .touchDown)
    system.addAction(UIAction { [unowned self] _ in letGo() }, for: [.touchUpInside, .touchUpOutside])
    system.addAction(UIAction { [unowned self] _ in letGo(count: false) }, for: .touchCancel)
  }
  required init?(coder: NSCoder) { fatalError() }
  func set(_ key: String, _ value: Any) -> Bool {
    switch key {
    case "value": wanted = Double(number(value)); if !dragging { self.value = wanted }
    case "max": maximum = Double(number(value))
    case "look":
      bar = value as? String == "bar"
      system.removeFromSuperview()
      track.isUserInteractionEnabled = false
      track.clipsToBounds = true
      track.addSubview(filled)
      addSubview(track)
    case "label": accessibilityLabel = value as? String
    default: return false
    }
    paint()
    return true
  }
  /// The value JS last gave. While a finger is on it, it waits
  private var wanted = 0.0, before = 0.0
  var part: Double { maximum > 0 ? min(1, max(0, value / maximum)) : 0 }

  // The finger: it says where it is while down, and counts only once it lets go
  func hold() { dragging = true; before = value; tick.prepare(); paint(animated: true) }
  func move(to next: Double) {
    let next = min(maximum, max(0, next))
    if bar, Int(next) != Int(value) { tick.selectionChanged() }
    value = next
    paint()
    flex.handlers["onSlide"]?(value)
  }
  func letGo(count: Bool = true) {
    dragging = false
    if count, value != before { flex.handlers["onChange"]?(value) } else { value = wanted }
    flex.handlers["onSlide"]?(NSNull())
    paint(animated: true)
  }
  private func at(_ touch: UITouch) -> Double { maximum * min(1, max(0, touch.location(in: self).x / max(1, bounds.width))) }
  override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool { hold(); move(to: at(touch)); return true }
  override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool { move(to: at(touch)); return true }
  override func endTracking(_ touch: UITouch?, with event: UIEvent?) { if let touch { move(to: at(touch)) }; letGo() }
  override func cancelTracking(with event: UIEvent?) { letGo(count: false) }
  /// A page that goes back or a sheet that closes with a swipe has to leave this finger alone
  override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool { !(gesture is UIPanGestureRecognizer) }
  override func point(inside point: CGPoint, with event: UIEvent?) -> Bool { near(point) }

  private(set) var thick: CGFloat = 8
  private func paint(animated: Bool = false) {
    guard bar else {
      system.maximumValue = Float(maximum)
      if !system.isTracking { system.value = Float(value) }
      return
    }
    thick = dragging ? 12 : 8
    let draw = { [self] in
      track.frame = CGRect(x: 0, y: (bounds.height - thick) / 2, width: bounds.width, height: thick)
      track.layer.cornerRadius = thick / 2
      track.backgroundColor = .label.withAlphaComponent(dragging ? 0.28 : 0.2)
      filled.backgroundColor = .label.withAlphaComponent(dragging ? 1 : 0.75)
      filled.frame = CGRect(x: 0, y: 0, width: bounds.width * part, height: thick)
    }
    if animated { UIView.animate(withDuration: 0.2, delay: 0, options: .beginFromCurrentState, animations: draw) } else { draw() }
  }
  override func layoutSubviews() { super.layoutSubviews(); system.frame = bounds; paint() }
  func natural(_ maxWidth: CGFloat) -> CGSize { CGSize(width: min(maxWidth, 120), height: bar ? 16 : 32) }

  override var accessibilityValue: String? { get { "\(Int(part * 100))%" } set {} }
  override func accessibilityIncrement() { flex.handlers["onChange"]?(min(maximum, value + maximum / 20)) }
  override func accessibilityDecrement() { flex.handlers["onChange"]?(max(0, value - maximum / 20)) }
}

final class Select: UIButton, Control {
  let flex = Flex()
  private var options: [(value: String, title: String)] = [], value = ""
  var titles: [String] { options.map(\.title) }
  var chosen: String { options.first { $0.value == value }?.title ?? "" }
  init() {
    super.init(frame: .zero)
    showsMenuAsPrimaryAction = true
    menu = UIMenu(children: [UIDeferredMenuElement.uncached { [weak self] done in
      done((self?.options ?? []).enumerated().map { i, option in UIAction(title: option.title, state: option.value == self?.value ? .on : .off) { _ in self?.pick(i) } })
    }])
  }
  func set(_ key: String, _ value: Any) -> Bool {
    switch key {
    case "options": options = (value as? [[String: String]] ?? []).map { ($0["value"] ?? "", $0["title"] ?? "") }
    case "value": self.value = value as? String ?? ""
    case "label": accessibilityLabel = value as? String; return true
    case "enabled": isEnabled = value as? Bool ?? true; return true
    default: return false
    }
    var next = UIButton.Configuration.plain()
    next.title = chosen
    next.titleLineBreakMode = .byTruncatingTail
    next.image = UIImage(systemName: "chevron.up.chevron.down")
    next.imagePlacement = .trailing
    next.imagePadding = 4
    next.preferredSymbolConfigurationForImage = .init(pointSize: 11, weight: .medium)
    next.baseForegroundColor = .secondaryLabel
    next.contentInsets = .init(top: 6, leading: 6, bottom: 6, trailing: 0)
    configuration = next
    accessibilityValue = chosen
    return true
  }
  /// JS has the final say on what is chosen: if it changes nothing, the old choice stays on display
  func pick(_ i: Int) { flex.handlers["onChange"]?(options[i].value) }
  func natural(_ maxWidth: CGFloat) -> CGSize { let size = intrinsicContentSize; return CGSize(width: min(maxWidth, size.width), height: size.height) }
  required init?(coder: NSCoder) { fatalError() }
}

/// A small busy spinner; with value it is a progress bar
final class Progress: UIView, Control {
  let flex = Flex()
  private let spinner = UIActivityIndicatorView(style: .medium)
  private var bar: UIProgressView?
  init() {
    super.init(frame: .zero)
    isAccessibilityElement = true
    spinner.startAnimating()
    addSubview(spinner)
  }
  required init?(coder: NSCoder) { fatalError() }
  func set(_ key: String, _ value: Any) -> Bool {
    switch key {
    case "label": accessibilityLabel = value as? String
    case "value":
      if bar == nil {
        spinner.removeFromSuperview()
        let view = UIProgressView(progressViewStyle: .default)
        addSubview(view)
        bar = view
      }
      bar!.setProgress(Float(number(value)), animated: window != nil)
    default: return false
    }
    return true
  }
  override func layoutSubviews() {
    super.layoutSubviews()
    spinner.center = CGPoint(x: bounds.midX, y: bounds.midY)
    if let bar { let h = bar.intrinsicContentSize.height; bar.frame = CGRect(x: 0, y: (bounds.height - h) / 2, width: bounds.width, height: h) }
  }
  func natural(_ maxWidth: CGFloat) -> CGSize { bar != nil ? CGSize(width: min(maxWidth, 120), height: 6) : CGSize(width: 20, height: 20) }
}

final class Glass: UIVisualEffectView, Control, Wrapper {
  let content = Box(.row)
  var flex: Flex { content.flex }
  init() {
    super.init(effect: UIGlassEffect())
    contentView.addSubview(content)
  }
  required init?(coder: NSCoder) { fatalError() }
  func set(_ key: String, _ value: Any) -> Bool {
    guard key == "radius" else { return content.set(key, value) }
    cornerConfiguration = .corners(radius: .fixed(number(value)))
    return true
  }
  func natural(_ maxWidth: CGFloat) -> CGSize { content.natural(maxWidth) }
}

/// Floats above what is behind it. Its corners run parallel to those of the screen where it is close to them
final class Card: UIView, Control, Wrapper {
  let content = Box(.overlay)
  var flex: Flex { content.flex }
  private let paper = UIView()
  init() {
    super.init(frame: .zero)
    paper.clipsToBounds = true
    paper.cornerConfiguration = .corners(radius: .containerConcentric(minimum: 28))
    paper.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    paper.addSubview(content)
    addSubview(paper)
    layer.shadowOpacity = 0.15
    layer.shadowRadius = 12
    layer.shadowOffset = CGSize(width: 0, height: 2)
  }
  required init?(coder: NSCoder) { fatalError() }
  func set(_ key: String, _ value: Any) -> Bool {
    guard key == "background" else { return content.set(key, value) }
    paper.backgroundColor = platformColor(value as? String ?? "")
    return true
  }
  func natural(_ maxWidth: CGFloat) -> CGSize { content.natural(maxWidth) }
  override func layoutSubviews() {
    super.layoutSubviews()
    paper.layoutIfNeeded()
    layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: paper.effectiveRadius(corner: .topLeft)).cgPath
  }
}
#endif

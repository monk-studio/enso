// AppKit's side of the controls in src/kit.ts and src/mac.ts. What draws images is in Images.swift.
#if os(macOS)
import AppKit
import JavaScriptCore

func macControl(_ type: String) -> Control? {
  switch type {
  case "icon-button": return IconButton()
  case "slider": return Slider()
  case "glass": return Glass()
  case "chrome": return Chrome()
  case "select": return Select()
  case "pane": return Pane()
  case "progress": return Progress()
  case "text-area": return TextArea()
  case "sidebar": return Sidebar()
  case "grip": return Grip()
  default: return nil
  }
}

/// A small busy spinner; with value it is a progress bar
final class Progress: NSProgressIndicator, Control {
  let flex = Flex()
  init() {
    super.init(frame: .zero)
    style = .spinning
    controlSize = .small
    startAnimation(nil)
  }
  required init?(coder: NSCoder) { fatalError() }
  func set(_ key: String, _ value: Any) -> Bool {
    switch key {
    case "label": setAccessibilityLabel(value as? String)
    case "value":
      if style != .bar { stopAnimation(nil); style = .bar; isIndeterminate = false; minValue = 0; maxValue = 1 }
      doubleValue = (value as? NSNumber)?.doubleValue ?? 0
    default: return false
    }
    return true
  }
  func natural(_ maxWidth: CGFloat) -> CGSize { style == .bar ? CGSize(width: min(maxWidth, 120), height: 6) : CGSize(width: 16, height: 16) }
}

// MARK: Menus

private final class MenuAction: NSMenuItem {
  let run: () -> Void
  init(_ title: String, _ run: @escaping () -> Void) {
    self.run = run
    super.init(title: title, action: #selector(fire), keyEquivalent: "")
    target = self
  }
  @objc private func fire() { run() }
  required init(coder: NSCoder) { fatalError() }
}
/// Asks JS for the items only at the moment it opens
func contextMenu(_ flex: Flex) -> NSMenu? { flex.menu.flatMap { buildMenu($0.invokeMethod("open", withArguments: [])) } }
func buildMenu(_ items: JSValue?) -> NSMenu? {
  guard let items, let count = items.objectForKeyedSubscript("length")?.toInt32(), count > 0 else { return nil }
  let menu = NSMenu()
  menu.autoenablesItems = false
  for i in 0..<Int(count) {
    let item = items.atIndex(i)!
    func get(_ key: String) -> JSValue? { item.objectForKeyedSubscript(key).flatMap { $0.isUndefined ? nil : $0 } }
    let title = get("title")?.toString() ?? ""
    if title == "-" { menu.addItem(.separator()); continue }
    let entry = MenuAction(title) { item.invokeMethod("onSelect", withArguments: []) }
    entry.isEnabled = get("enabled")?.toBool() ?? true
    entry.state = get("checked")?.toBool() == true ? .on : .off
    entry.image = get("symbol").flatMap { NSImage(systemSymbolName: $0.toString(), accessibilityDescription: nil) }
    entry.submenu = buildMenu(get("items"))
    menu.addItem(entry)
  }
  return menu
}
/// Pops up from below the button
private func drop(_ menu: NSMenu?, from view: NSView, x: CGFloat = 0) {
  menu?.popUp(positioning: nil, at: CGPoint(x: x, y: view.isFlipped ? view.bounds.maxY + 4 : -4), in: view)
}

// MARK: Buttons and sliders

extension NSView {
  /// Scales up around the center, or back; only the picture changes
  func zoom(_ scale: CGFloat) {
    wantsLayer = true
    guard let layer, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
    let x = bounds.width * (0.5 - layer.anchorPoint.x), y = bounds.height * (0.5 - layer.anchorPoint.y)
    let next = CATransform3DTranslate(CATransform3DScale(CATransform3DMakeTranslation(x, y, 0), scale, scale, 1), -x, -y, 0)
    let grow = CABasicAnimation(keyPath: "transform")
    grow.fromValue = layer.presentation()?.transform ?? layer.transform
    grow.duration = 0.1
    grow.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
    layer.transform = next
    layer.add(grow, forKey: "zoom")
  }
}

final class IconButton: NSButton, Control, Hoverable {
  let flex = Flex()
  private var name = "", size: CGFloat = 15, color = "label", hovering = false
  init() {
    super.init(frame: .zero)
    isBordered = false
    imagePosition = .imageOnly
    target = self
    action = #selector(fire)
  }
  func set(_ key: String, _ value: Any) -> Bool {
    switch key {
    case "symbol": name = value as? String ?? ""
    case "size": size = points(value)
    case "color": color = value as? String ?? "label"; tint(); return true
    case "label": toolTip = value as? String; setAccessibilityLabel(toolTip); return true
    case "enabled": isEnabled = value as? Bool ?? true; return true
    default: return false
    }
    image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: size, weight: .medium))
    return true
  }
  @objc private func fire() { if flex.menu != nil { drop(contextMenu(flex), from: self) } else { flex.handlers["onPress"]?(NSNull()) } }
  func natural(_ maxWidth: CGFloat) -> CGSize { CGSize(width: size + 17, height: size + 17) }
  // Under the mouse, a secondary color turns into the normal one and grows a tiny bit
  var hoverable: Bool { isEnabled }
  func hover(_ on: Bool) { hovering = on; tint(); zoom(on ? 1.1 : 1) }
  private func tint() { contentTintColor = platformColor(hovering && color == "secondary" ? "label" : color) }
  required init?(coder: NSCoder) { fatalError() }
}

/// Something that follows a press and drag. Tests need to know where in the window each value is
protocol Slides: NSView { func place(of value: Double) -> CGPoint }
final class Slider: NSSlider, Control {
  let flex = Flex()
  private(set) var dragging = false
  /// The value last asked for. The system cuts a value down to the maximum of that moment, and the maximum may come after the value
  private var wanted = 0.0
  init() {
    super.init(frame: .zero)
    controlSize = .mini
    trackFillColor = accentColor
    target = self
    action = #selector(fire)
  }
  func set(_ key: String, _ value: Any) -> Bool {
    switch key {
    case "value":
      wanted = Double(number(value))
      if !dragging { doubleValue = wanted; paint() }
    case "max":
      maxValue = Double(number(value))
      if !dragging { doubleValue = wanted }
      paint()
    case "look": if value as? String == "bar" { strip() }
    case "label": setAccessibilityLabel(value as? String)
    default: return false
    }
    return true
  }
  /// Reports the position while dragging and counts only on release. Changes from the keyboard or a screen reader count at once
  override func mouseDown(with event: NSEvent) {
    guard isEnabled else { return }
    let before = doubleValue
    dragging = true
    paint()
    if track == nil { super.mouseDown(with: event) } else { follow(event) } // returns only on release
    dragging = false
    if doubleValue != before { flex.handlers["onChange"]?(doubleValue) }
    flex.handlers["onSlide"]?(NSNull())
    paint()
  }
  /// The bar drawn here has no thumb; wherever it is pressed is the value
  private func follow(_ event: NSEvent) {
    func go(_ event: NSEvent) {
      doubleValue = minValue + (maxValue - minValue) * min(1, max(0, convert(event.locationInWindow, from: nil).x / bounds.width))
      fire()
    }
    go(event)
    window?.trackEvents(matching: [.leftMouseDragged, .leftMouseUp], timeout: .infinity, mode: .eventTracking) { event, stop in
      guard let event else { return }
      go(event)
      if event.type == .leftMouseUp { stop.pointee = true }
    }
  }
  @objc private func fire() { paint(); flex.handlers[dragging ? "onSlide" : "onChange"]?(doubleValue) }
  func natural(_ maxWidth: CGFloat) -> CGSize { CGSize(width: min(maxWidth, 120), height: 16) }

  // ---- A bar without a thumb: thicker and brighter while dragging ----
  /// Mouse, keyboard and screen readers still use the system slider; only the drawing differs
  private final class Bare: NSSliderCell {
    override var knobThickness: CGFloat { 0 }
    override func knobRect(flipped: Bool) -> NSRect {
      let r = controlView!.bounds, part = maxValue > minValue ? (doubleValue - minValue) / (maxValue - minValue) : 0
      return CGRect(x: r.width * part, y: 0, width: 0, height: r.height)
    }
    override func barRect(flipped: Bool) -> NSRect { controlView!.bounds }
    override func drawKnob(_ rect: NSRect) {}
    override func drawBar(inside rect: NSRect, flipped: Bool) {}
  }
  private var track: CALayer?, filled = CALayer()
  private func strip() {
    guard track == nil else { return }
    let old = (minValue, maxValue, doubleValue)
    cell = Bare()
    (minValue, maxValue, doubleValue) = old
    isContinuous = true
    target = self
    action = #selector(fire)
    wantsLayer = true
    let track = CALayer()
    track.masksToBounds = true
    track.addSublayer(filled)
    layer!.addSublayer(track)
    self.track = track
  }
  private(set) var thick: CGFloat = 8
  private func paint() {
    guard let track else { return }
    let changed = thick != (dragging ? 12 : 8), part = maxValue > minValue ? min(1, max(0, (doubleValue - minValue) / (maxValue - minValue))) : 0
    thick = dragging ? 12 : 8
    CATransaction.begin()
    CATransaction.setAnimationDuration(0.2)
    CATransaction.setDisableActions(!changed) // thickness changes gradually, progress at once
    track.frame = CGRect(x: 0, y: (bounds.height - thick) / 2, width: bounds.width, height: thick)
    track.cornerRadius = thick / 2
    effectiveAppearance.performAsCurrentDrawingAppearance {
      track.backgroundColor = NSColor.labelColor.withAlphaComponent(dragging ? 0.28 : 0.2).cgColor
      filled.backgroundColor = NSColor.labelColor.withAlphaComponent(dragging ? 1 : 0.75).cgColor
    }
    filled.frame = CGRect(x: 0, y: 0, width: bounds.width * part, height: thick)
    CATransaction.commit()
  }
  override func setFrameSize(_ size: NSSize) { super.setFrameSize(size); paint() }
  override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); paint() }
  required init?(coder: NSCoder) { fatalError() }
}

final class Select: NSPopUpButton, Control {
  let flex = Flex()
  private var values: [String] = [], value = ""
  init() {
    super.init(frame: .zero, pullsDown: false)
    target = self
    action = #selector(fire)
  }
  func set(_ key: String, _ value: Any) -> Bool {
    switch key {
    case "options":
      let options = value as? [[String: String]] ?? []
      values = options.map { $0["value"] ?? "" }
      removeAllItems()
      addItems(withTitles: options.map { $0["title"] ?? "" })
    case "value": self.value = value as? String ?? ""
    case "label": setAccessibilityLabel(value as? String); return true
    case "enabled": isEnabled = value as? Bool ?? true; return true
    default: return false
    }
    selectItem(at: values.firstIndex(of: self.value) ?? -1)
    return true
  }
  /// JS has the final say on what is chosen: if it changes nothing, the old choice stays on display
  @objc private func fire() {
    let picked = values[indexOfSelectedItem]
    selectItem(at: values.firstIndex(of: value) ?? -1)
    flex.handlers["onChange"]?(picked)
  }
  func natural(_ maxWidth: CGFloat) -> CGSize { intrinsicContentSize }
  required init?(coder: NSCoder) { fatalError() }
}

// MARK: Glass

/// What a sidebar lies on: the desktop shows through, blurred
final class Sidebar: NSView, Control, Wrapper {
  let content = Box(.column)
  var flex: Flex { content.flex }
  /// Behind the content, not around it: inside it, macOS resolves colors in another way, and a chosen row turns black
  private let backing = NSVisualEffectView()
  init() {
    super.init(frame: .zero)
    backing.material = .sidebar
    backing.blendingMode = .behindWindow
    addSubview(backing)
    addSubview(content)
  }
  required init?(coder: NSCoder) { fatalError() }
  override var isFlipped: Bool { true }
  override func setFrameSize(_ size: NSSize) { super.setFrameSize(size); backing.frame = bounds }
  func set(_ key: String, _ value: Any) -> Bool { content.set(key, value) }
  func natural(_ maxWidth: CGFloat) -> CGSize { content.natural(maxWidth) }
}

/// The line between the two parts of `split`, to drag. It sits in one row with both, and says which share of that row the part after it would have
final class Grip: NSView, Control, Slides {
  let flex = Flex()
  private(set) var share = 0.0
  /// Where on the grip it is held, so that the line does not jump to the pointer
  private var held: CGFloat = 0
  init() {
    super.init(frame: .zero)
    setAccessibilityElement(true)
    setAccessibilityRole(.splitter)
  }
  required init?(coder: NSCoder) { fatalError() }
  func set(_ key: String, _ value: Any) -> Bool {
    switch key {
    case "label": setAccessibilityLabel(value as? String)
    case "value": share = Double(number(value)); setAccessibilityValue(share)
    default: return false
    }
    return true
  }
  func natural(_ maxWidth: CGFloat) -> CGSize { CGSize(width: 7, height: 0) }
  func place(of value: Double) -> CGPoint {
    guard let row = superview else { return .zero }
    return row.convert(CGPoint(x: row.bounds.width * (1 - value) + bounds.width / 2, y: frame.midY), to: nil)
  }
  override func resetCursorRects() { addCursorRect(bounds, cursor: .resizeLeftRight) }
  override var mouseDownCanMoveWindow: Bool { false }
  override func mouseDown(with event: NSEvent) { held = convert(event.locationInWindow, from: nil).x }
  override func mouseDragged(with event: NSEvent) {
    guard let row = superview, row.bounds.width > 0 else { return }
    flex.handlers["onChange"]?(Double(1 - (row.convert(event.locationInWindow, from: nil).x - held) / row.bounds.width))
  }
  override func draw(_ dirty: NSRect) { NSColor.separatorColor.setFill(); CGRect(x: 3, y: 0, width: 1, height: bounds.height).fill() }
}

final class Glass: NSView, Control, Wrapper {
  let content = Box(.row)
  var flex: Flex { content.flex }
  private let backing: NSView
  init() {
    if #available(macOS 26, *) {
      let glass = NSGlassEffectView()
      glass.contentView = content
      backing = glass
    } else {
      let blur = NSVisualEffectView()
      blur.material = .hudWindow
      blur.blendingMode = .withinWindow
      blur.wantsLayer = true
      blur.addSubview(content)
      backing = blur
    }
    super.init(frame: .zero)
    addSubview(backing)
  }
  required init?(coder: NSCoder) { fatalError() }
  override var isFlipped: Bool { true }
  override func setFrameSize(_ size: NSSize) { super.setFrameSize(size); backing.frame = bounds }
  func set(_ key: String, _ value: Any) -> Bool {
    guard key == "radius" else { return content.set(key, value) }
    if #available(macOS 26, *), let glass = backing as? NSGlassEffectView { glass.cornerRadius = number(value) } else {
      backing.layer?.cornerRadius = number(value)
      backing.layer?.masksToBounds = true
    }
    return true
  }
  func natural(_ maxWidth: CGFloat) -> CGSize { content.natural(maxWidth) }
}

// MARK: Drawn elsewhere

/// A panel that drops from the top of the window, a separate window, or a small window floating in front. In the control tree it stays where it was; it is only drawn in its own window.
final class Pane: NSView, Control, Wrapper, NSWindowDelegate {
  final class Panel: NSPanel {
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { (delegate as? Pane)?.asked() }
    override func keyDown(with event: NSEvent) { if event.keyCode == 53 { cancelOperation(nil) } else { super.keyDown(with: event) } }
  }
  /// The ones open now, latest last
  static private(set) var open: [Pane] = []
  static var sheet: Pane? { open.last { $0.kind == "sheet" } }
  let content = Box(.column), root = Root()
  var flex: Flex { content.flex }
  private(set) var kind = "", panel: Panel?
  private var title = ""

  init() {
    super.init(frame: .zero)
    flex.detached = true
    root.addSubview(content)
    root.fit = { [unowned self] in resize() }
  }
  required init?(coder: NSCoder) { fatalError() }
  func set(_ key: String, _ value: Any) -> Bool {
    switch key {
    case "kind": kind = value as? String ?? ""; if kind == "tall" { kind = "sheet" }
    case "title": title = value as? String ?? ""; panel?.title = title
    default: return content.set(key, value)
    }
    return true
  }
  func natural(_ maxWidth: CGFloat) -> CGSize { .zero }
  private func asked() { flex.handlers["onClose"]?(NSNull()) }
  func windowShouldClose(_ sender: NSWindow) -> Bool { asked(); return false }

  /// The window grows and shrinks with its content, top edge fixed
  private func resize() {
    guard let panel else { return }
    let size = measure(content, flex.width ?? 400)
    if panel.contentRect(forFrameRect: panel.frame).size == size { return }
    var frame = panel.frameRect(forContentRect: CGRect(origin: .zero, size: size))
    frame.origin = CGPoint(x: panel.frame.minX, y: panel.frame.maxY - frame.height)
    panel.setFrame(frame, display: true)
  }
  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    if let window, panel == nil { show(window) } else if window == nil { hide() }
  }
  private func show(_ owner: NSWindow) {
    let mini = kind == "mini"
    let panel = Panel(contentRect: CGRect(x: 0, y: 0, width: flex.width ?? 400, height: 100),
                      styleMask: mini ? [.titled, .fullSizeContentView, .nonactivatingPanel] : [.titled, .closable], backing: .buffered, defer: false)
    self.panel = panel
    panel.isReleasedWhenClosed = false
    panel.hidesOnDeactivate = false
    panel.delegate = self
    panel.title = title
    panel.appearance = owner.appearance
    if mini {
      let blur = NSVisualEffectView()
      blur.material = .hudWindow
      blur.state = .active
      panel.contentView = blur
      panel.level = .floating
      panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
      panel.titlebarAppearsTransparent = true
      panel.titleVisibility = .hidden
      panel.isMovableByWindowBackground = true
      for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] { panel.standardWindowButton(button)?.isHidden = true }
    }
    // The app can quit even while a dialog is open
    panel.preventsApplicationTerminationWhenModal = false
    // Keeps the system from putting the cursor in the first input by itself: whoever wants the cursor says focus
    panel.initialFirstResponder = panel.contentView
    root.frame = panel.contentView!.bounds
    root.autoresizingMask = [.width, .height]
    panel.contentView!.addSubview(root)
    resize()
    root.flush()
    Pane.open.append(self)
    switch kind {
    case "sheet": owner.beginSheet(panel)
    case "mini":
      let screen = (owner.screen ?? NSScreen.main)!.visibleFrame
      panel.setFrameOrigin(CGPoint(x: screen.maxX - panel.frame.width - 20, y: screen.maxY - panel.frame.height - 20))
      #if !DRIVER
      // Remembers where the user put it; only the position, as the content decides the size
      panel.setFrameAutosaveName("mini")
      resize()
      #endif
      panel.orderFrontRegardless()
      owner.orderOut(nil)
    default:
      panel.setFrameOrigin(CGPoint(x: owner.frame.midX - panel.frame.width / 2, y: owner.frame.midY - panel.frame.height / 2))
      if NSApp.isActive { panel.makeKeyAndOrderFront(nil) } else { panel.orderFrontRegardless() }
    }
  }
  private func hide() {
    guard let panel else { return }
    // Whatever was opened from this window closes first: those are drawn in other windows and would not know
    for inner in Pane.open where inner.window === panel { inner.hide() }
    self.panel = nil
    Pane.open.removeAll { $0 === self }
    if let owner = panel.sheetParent { owner.endSheet(panel) }
    if kind == "mini", let main = Chrome.window { Chrome.show(main) }
    panel.orderOut(nil)
  }
}

// MARK: Window title bar and toolbar

/// Written like "⌥⌘←"
private func shortcut(_ text: String) -> (String, NSEvent.ModifierFlags) {
  let marks: [Character: NSEvent.ModifierFlags] = ["⌃": .control, "⌥": .option, "⇧": .shift, "⌘": .command]
  let keys = ["Space": " ", "←": NSLeftArrowFunctionKey, "→": NSRightArrowFunctionKey, "↑": NSUpArrowFunctionKey, "↓": NSDownArrowFunctionKey] as [String: Any]
  let flags = text.prefix { marks[$0] != nil }, key = String(text.dropFirst(flags.count))
  return ((keys[key] as? Int).map { String(UnicodeScalar($0)!) } ?? keys[key] as? String ?? key.lowercased(), NSEvent.ModifierFlags(flags.map { marks[$0]! }))
}

private extension NSToolbarItem {
  /// Hiding the whole button needs macOS 15; earlier systems hide only the control inside
  func hide(_ hidden: Bool) { if #available(macOS 15, *) { isHidden = hidden } else { view?.isHidden = hidden } }
}

/// An Esc nobody handled travels all the way up to the window
final class MainWindow: NSWindow {
  /// Content runs up to the top edge, behind the window's buttons, and the title is not shown
  var edgeToEdge = false {
    didSet {
      if edgeToEdge { styleMask.insert(.fullSizeContentView) } else { styleMask.remove(.fullSizeContentView) }
      titlebarAppearsTransparent = edgeToEdge
      titleVisibility = edgeToEdge ? .hidden : .visible
    }
  }
  override func cancelOperation(_ sender: Any?) { Chrome.current?.run("escape") }
  override func keyDown(with event: NSEvent) { if event.keyCode == 53 { cancelOperation(nil) } else { super.keyDown(with: event) } }
}

final class Chrome: NSView, Control, Lists, NSToolbarDelegate, NSSearchFieldDelegate, NSMenuItemValidation {
  static weak var window: NSWindow?
  static weak var current: Chrome?
  static func show(_ window: NSWindow) {
    #if DRIVER
    window.orderFrontRegardless()
    #else
    window.makeKeyAndOrderFront(nil)
    NSApp.activate()
    #endif
  }
  let flex = Flex()
  private let arrows = NSSegmentedControl(images: ["chevron.backward", "chevron.forward"].map {
    NSImage(systemSymbolName: $0, accessibilityDescription: nil)!
  }, trackingMode: .momentary, target: nil, action: nil)
  let search = NSSearchToolbarItem(itemIdentifier: .init("search"))
  /// Menu buttons; how many depends on the page
  private let buttons = NSSegmentedControl(images: [], trackingMode: .momentary, target: nil, action: nil)
  private let buttonsItem = NSToolbarItem(itemIdentifier: .init("actions"))
  private var actions: JSValue? { didSet { showActions() } }
  func take(_ key: String, _ value: JSValue) -> Bool { if key != "actions" { return false }; needToolbar(); actions = value; return true }
  private(set) var title = "", subtitle = ""
  var canGo: [Bool] { [0, 1].map(arrows.isEnabled(forSegment:)) }

  init() {
    super.init(frame: .zero)
    flex.width = 0; flex.height = 0
    arrows.target = self
    arrows.action = #selector(navigate)
    arrows.setToolTip("Back", forSegment: 0)
    arrows.setToolTip("Forward", forSegment: 1)
    search.searchField.delegate = self
    buttons.target = self
    buttons.action = #selector(openAction)
    buttonsItem.view = buttons
    buttonsItem.label = Words.say("More")
    buttonsItem.hide(true)
    Chrome.window?.toolbar = nil
    Chrome.current = self
  }
  /// The toolbar comes with the first thing that goes in it
  private func needToolbar() {
    guard let window = Chrome.window, window.toolbar?.delegate !== self else { return }
    let toolbar = NSToolbar(identifier: "main")
    toolbar.delegate = self
    toolbar.displayMode = .iconOnly
    window.toolbar = toolbar
    tidy()
  }
  required init?(coder: NSCoder) { fatalError() }
  func natural(_ maxWidth: CGFloat) -> CGSize { .zero }
  func set(_ key: String, _ value: Any) -> Bool {
    if ["canGoBack", "canGoForward", "query"].contains(key) { needToolbar() }
    switch key {
    case "title": title = value as? String ?? ""; Chrome.window?.title = title
    case "subtitle": subtitle = value as? String ?? ""; Chrome.window?.subtitle = subtitle
    case "canGoBack": arrows.setEnabled(value as? Bool ?? false, forSegment: 0)
    case "canGoForward": arrows.setEnabled(value as? Bool ?? false, forSegment: 1)
    case "hint": search.searchField.placeholderString = value as? String
    case "bare": bare = value as? Bool ?? false
    case "accent": let name = value as? String ?? ""; accentColor = namedAccents[name] ?? platformColor(name)
    case "menus": addMenus(value as? [[String: Any]] ?? [])
    case "query": if let s = value as? String, s != search.searchField.stringValue { search.searchField.stringValue = s }
    default: return false
    }
    return true
  }
  private var bare = false { didSet { tidy() } }
  var barHidden: Bool { bare }
  /// The toolbar itself always stays and only what is in it is hidden: its height never changes, so the content below does not jump
  private func tidy() {
    Chrome.window?.titleVisibility = bare || (Chrome.window as? MainWindow)?.edgeToEdge == true ? .hidden : .visible
    for item in Chrome.window?.toolbar?.items ?? [] { item.hide(bare || (item === buttonsItem && facts.isEmpty)) }
  }
  /// Identifier and name of each button
  private(set) var facts: [(id: String, label: String)] = []
  private func showActions() {
    let list = (actions?.toArray() ?? []).map { $0 as? [String: Any] ?? [:] } // one button each, whatever is in it: the buttons are found by their position
    if !list.allSatisfy({ $0["id"] is String && $0["label"] is String && $0["symbol"] is String }) { Faults.note("WrongType", "an action without an id, a label or a symbol", on: self, "actions") }
    facts = list.map { ($0["id"] as? String ?? "", $0["label"] as? String ?? "") }
    buttons.segmentCount = list.count
    for (i, item) in list.enumerated() {
      buttons.setImage(NSImage(systemSymbolName: item["symbol"] as? String ?? "", accessibilityDescription: facts[i].label), forSegment: i)
      buttons.setToolTip(facts[i].label, forSegment: i)
      buttons.setWidth(36, forSegment: i)
    }
    buttons.sizeToFit()
    tidy()
  }
  func actionMenu(_ id: String) -> NSMenu? {
    guard let i = facts.firstIndex(where: { $0.id == id }), actions!.atIndex(i).hasProperty("menu") else { return nil }
    return buildMenu(actions?.atIndex(i).invokeMethod("menu", withArguments: []))
  }
  @objc private func openAction() {
    let id = facts[buttons.selectedSegment].id
    if !pressAction(id) { drop(actionMenu(id), from: buttons, x: CGFloat(buttons.selectedSegment) * 36) }
  }
  /// Buttons that act directly; returns false for a menu
  func pressAction(_ id: String) -> Bool {
    guard let i = facts.firstIndex(where: { $0.id == id }), let action = actions?.atIndex(i), action.hasProperty("onPress") else { return false }
    action.invokeMethod("onPress", withArguments: [])
    return true
  }
  /// Position in the window, for tests
  var actionsFrame: CGRect { buttons.convert(buttons.bounds, to: nil) }
  @objc private func navigate() { flex.handlers[arrows.selectedSegment == 0 ? "onBack" : "onForward"]?(NSNull()) }
  @objc func command(_ item: NSMenuItem) { if let name = item.representedObject as? String { run(name) } }
  func run(_ name: String) {
    // Let the UI reveal the search field first
    if name == "find" { DispatchQueue.main.async { [search] in search.beginSearchInteraction() } }
    if front.contains(name), let main = Chrome.window { Chrome.show(main) }
    flex.handlers["onCommand"]?(name)
  }
  func controlTextDidChange(_ note: Notification) { flex.handlers["onSearch"]?(search.searchField.stringValue) }

  // ---- Menu bar ----
  /// Items added here, removed when leaving
  private var added: [NSMenuItem] = []
  /// Commands that bring up the main window first; commands that also work while a dialog covers it
  private var front: Set<String> = [], through: Set<String> = []
  func validateMenuItem(_ item: NSMenuItem) -> Bool { Pane.sheet == nil || through.contains(item.representedObject as? String ?? "") }
  private func addMenus(_ menus: [[String: Any]]) {
    removeMenus()
    guard let bar = NSApp.mainMenu else { return }
    for (place, menu) in menus.enumerated() {
      guard let title = menu["title"] as? String, let items = menu["items"] as? [Any] else { Faults.note("WrongType", "a menu without a title or items", on: self, "menus"); continue }
      let existing = bar.items.first { $0.identifier?.rawValue == menu["name"] as? String }
      let holder = existing ?? NSMenuItem(title: title, action: nil, keyEquivalent: "")
      if existing == nil { holder.submenu = NSMenu(title: title); added.append(holder) } else { bar.removeItem(holder) }
      bar.insertItem(holder, at: min(place, bar.numberOfItems))
      for (i, value) in (items + (existing == nil ? [] : ["-"])).enumerated() {
        let item: NSMenuItem
        if let command = value as? [String: Any] {
          item = NSMenuItem(title: command["title"] as? String ?? "", action: #selector(command(_:)), keyEquivalent: "")
          item.target = self
          item.representedObject = command["command"]
          if let name = command["command"] as? String {
            if command["front"] as? Bool == true { front.insert(name) }
            if command["through"] as? Bool == true { through.insert(name) }
          } else { Faults.note("WrongType", "a menu item without a command", on: self, "menus") }
          (item.keyEquivalent, item.keyEquivalentModifierMask) = shortcut(command["key"] as? String ?? "")
        } else { item = .separator() }
        holder.submenu!.insertItem(item, at: i)
        added.append(item)
      }
    }
  }
  private func removeMenus() { for item in added { item.menu?.removeItem(item) }; added = []; front = []; through = [] }
  override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); if window == nil { left() } }
  /// The main UI is gone and no other took over: its title and buttons do not stay on the window
  private func left() {
    removeMenus()
    guard Chrome.current === self else { return }
    bare = true
    Chrome.window?.title = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? ""
    Chrome.window?.subtitle = ""
  }

  func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
    // Only a window built from view controllers has a split view, and with it a sidebar
    (Chrome.window?.contentViewController == nil ? [] : [.toggleSidebar, .sidebarTrackingSeparator]) + [.init("arrows"), .flexibleSpace, .init("actions"), .init("search")]
  }
  func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { toolbarDefaultItemIdentifiers(toolbar) }
  func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier, willBeInsertedIntoToolbar: Bool) -> NSToolbarItem? {
    if id.rawValue == "search" { return search }
    if id.rawValue == "actions" { return buttonsItem }
    guard id.rawValue == "arrows" else { return nil }
    let item = NSToolbarItem(itemIdentifier: id)
    item.view = arrows
    item.isNavigational = true
    item.label = Words.say("Back")
    return item
  }
}
#endif

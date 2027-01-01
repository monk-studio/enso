// What the rest of the native code calls the same on both platforms, text, and AppKit's basic controls. UIKit's are in Phone.swift.

#if os(macOS)
import AppKit
import JavaScriptCore
typealias PView = NSView
typealias PColor = NSColor
typealias PFont = NSFont
let platformName = "macOS"
let defaultFontSize: CGFloat = 13
#else
import UIKit
import JavaScriptCore
typealias PView = UIView
typealias PColor = UIColor
typealias PFont = UIFont
#if os(tvOS)
let platformName = "tvOS"
let defaultFontSize: CGFloat = 29
/// Colors tvOS has no name for
private func tone(_ strength: CGFloat) -> UIColor { UIColor { UIColor(white: $0.userInterfaceStyle == .light ? 0 : 1, alpha: strength) } }
let backdrop = UIColor { $0.userInterfaceStyle == .light ? UIColor(white: 0.92, alpha: 1) : .black }, cardColor = tone(0.12), fillColor = tone(0.16), blankColor = tone(0.08)
#else
let platformName = "iOS"
let defaultFontSize: CGFloat = 17
let backdrop = UIColor.systemBackground, cardColor = UIColor.secondarySystemBackground, fillColor = UIColor.tertiarySystemFill, blankColor = UIColor.quaternarySystemFill
#endif
#endif

/// The app can switch to its own accent color, and what is on screen changes right away
var accentColor: PColor = {
  #if os(macOS)
  .controlAccentColor
  #else
  .systemBlue
  #endif
}() {
  didSet {
    accents += 1
    func tint(_ view: PView) {
      if let control = control(view) {
        for (key, value) in control.flex.tints { _ = control.set(key, value) }
        #if os(macOS)
        (control as? Slider)?.trackFillColor = accentColor
        #endif
      }
      inside(view).forEach(tint)
    }
    #if os(macOS)
    for window in NSApp.windows { window.contentView.map(tint) }
    #else
    for case let scene as UIWindowScene in UIApplication.shared.connectedScenes { for window in scene.windows { window.tintColor = windowTint; tint(window) } }
    #endif
  }
}
/// How many times the accent color has changed
private(set) var accents = 0
#if !os(macOS)
/// What the system's own things in a window take, such as the button of a TV's keyboard. On a TV they are white, unless the app picks a color
var windowTint: UIColor { platformName == "tvOS" && accents == 0 ? .white : accentColor }
#endif
let namedAccents: [String: PColor] = ["red": .systemRed, "orange": .systemOrange, "yellow": .systemYellow, "green": .systemGreen, "blue": .systemBlue, "purple": .systemPurple, "pink": .systemPink]

/// A control that keeps its children itself, because the system shows them somewhere else or not all of them at once
protocol Keeper: Control {
  var kept: [Control] { get set }
  /// The list of children, or something about one of them, changed
  func changed()
}
extension Keeper {
  func keep(_ child: Control, before: PView?) {
    kept.removeAll { $0 === child }
    kept.insert(child, at: kept.firstIndex { $0 === before } ?? kept.count)
    child.flex.keeper = self
    changed()
  }
  func drop(_ child: Control) {
    kept.removeAll { $0 === child }
    child.flex.keeper = nil
    changed()
  }
}
/// Its children live in this Box, which may be on screen somewhere else entirely
protocol Wrapper: Control { var content: Box { get } }
/// What a view holds, wherever that is drawn
func inside(_ view: PView) -> [PView] {
  let control = control(view)
  return control?.keeping?.kept ?? (control?.wrapping?.content ?? view as? Box)?.ordered ?? view.subviews
}

func platformColor(_ name: String) -> PColor {
  if name.contains("/") { // one for light mode and one for dark
    let pair = name.split(separator: "/").map { platformColor(String($0)) }
    #if os(macOS)
    return PColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? pair[1] : pair[0] }
    #else
    return PColor { $0.userInterfaceStyle == .dark ? pair[1] : pair[0] }
    #endif
  }
  if name.hasPrefix("#"), let v = UInt32(name.dropFirst(), radix: 16) {
    let solid = name.count <= 7, rgb = solid ? v : v >> 8 // with eight digits, the last two are opacity
    return PColor(red: CGFloat(rgb >> 16 & 255) / 255, green: CGFloat(rgb >> 8 & 255) / 255, blue: CGFloat(rgb & 255) / 255, alpha: solid ? 1 : CGFloat(v & 255) / 255)
  }
  #if os(macOS)
  switch name {
  case "clear": return .clear
  case "secondary": return .secondaryLabelColor
  case "tertiary": return .tertiaryLabelColor
  case "fill": return .tertiarySystemFill
  case "accent": return accentColor
  case "danger": return .systemRed
  case "card": return .quaternarySystemFill
  case "separator": return .separatorColor
  default: return .labelColor
  }
  #else
  switch name {
  case "clear": return .clear
  case "secondary": return .secondaryLabel
  case "tertiary": return .tertiaryLabel
  case "fill": return fillColor
  case "accent": return accentColor
  case "danger": return .systemRed
  case "card": return cardColor
  case "separator": return .separator
  default: return .label
  }
  #endif
}

/// What all platform controls have in common. Each instance carries its own layout properties and event callbacks.
protocol Control: PView {
  var flex: Flex { get }
  func set(_ key: String, _ value: Any) -> Bool
  func natural(_ maxWidth: CGFloat) -> CGSize
  /// The height natural would give, for whoever can tell it with less work
  func tall(_ maxWidth: CGFloat) -> CGFloat?
  // What else it is. Written down here, because asking Swift with `as?` is slow the first time (see below)
  var keeping: Keeper? { get }
  var wrapping: Wrapper? { get }
  var listing: Lists? { get }
  /// Reaches every edge, and what is in it keeps clear of the status bar and the like by itself
  var edged: Bool { get }
}
extension Control {
  func tall(_ maxWidth: CGFloat) -> CGFloat? { nil }
  var keeping: Keeper? { nil }
  var wrapping: Wrapper? { nil }
  var listing: Lists? { nil }
  var edged: Bool { false }
}
extension Keeper { var keeping: Keeper? { self } }
extension Wrapper { var wrapping: Wrapper? { self } }
extension Lists { var listing: Lists? { self } }

/// The control this view is, if it is one. For every kind of view that `view as? Control` has not met yet, Swift goes through all types of the app and
/// everything it links to; at launch that adds up. The bridge knows what it makes, and says so with `learn`
func control(_ view: PView) -> Control? {
  let kind = ObjectIdentifier(type(of: view))
  if let known = kinds[kind] { return known(view) }
  guard let control = view as? Control else { kinds[kind] = { _ in nil }; return nil }
  learn(control)
  return control
}
private var kinds: [ObjectIdentifier: (PView) -> Control?] = [:]
func learn(_ control: Control) {
  func way<C: Control>(_: C) -> (PView) -> Control? { { unsafeDowncast($0, to: C.self) } }
  let kind = ObjectIdentifier(type(of: control))
  if kinds[kind] == nil { kinds[kind] = way(control) }
}

final class Flex {
  var gap: CGFloat = 0, padding = Padding(), grow: CGFloat = 0
  /// When a row is too narrow, the ones with shrink above zero share the shortfall in proportion to their widths
  var shrink: CGFloat = 0
  var width: CGFloat?, height: CGFloat?
  /// height = width × aspect
  var aspect: CGFloat?
  /// Only useful inside a free container: JS gives the position directly
  var x: CGFloat = 0, y: CGFloat = 0
  var visible = true
  /// Slides when it moves no further than this, otherwise jumps straight there; 0 never slides
  var glide: CGFloat = 0
  /// Control type and identifier, for tests and screen readers
  var type = "", id: String?
  /// It is one choice among several, so screen readers need to know whether it is the chosen one
  var selectable = false
  /// It or a descendant changed and needs layout. Unchanged subtrees are skipped whole.
  var dirty = true
  var measured: [CGFloat: CGSize] = [:]
  /// Where only the height was asked for: at which width, and the answer
  var tall: (width: CGFloat, height: CGFloat)?
  /// Its size may be another one now
  func forget() { measured.removeAll(keepingCapacity: true); tall = nil }
  var placed: CGSize?
  /// Content is laid out from below the toolbar
  var belowToolbar = false
  /// On iOS: and ends above the bars and the keyboard at the bottom
  var aboveBars = false
  /// Properties that use the accent color; set again when it changes
  var tints: [String: String] = [:]
  /// Drawn in another window, so it takes up no room here
  var detached = false
  /// How it appears and disappears: "fade" fades, "trailing" slides in and out from the right; empty means at once
  var transition = ""
  /// Just added to UI on screen; its entrance starts once it has a position
  var entering = false
  /// JS no longer has it; it is only playing its exit
  var leaving = false
  var align: String, justify = "start"
  /// JS callbacks. Cleared when the node is removed, or JS and the view would keep each other alive.
  var handlers: [String: (Any) -> Void] = [:]
  var menu: JSValue? { didSet { menuChanged() } }
  /// What a swipe to the left offers, on iOS
  var swipe: JSValue? { didSet { menuChanged() } }
  /// iOS has to be told in advance that there is a menu
  var menuChanged: () -> Void = {}
  /// The control that keeps it, if it is not simply a view inside its parent
  weak var keeper: Keeper?
  /// The input has the cursor as soon as it appears
  var focus = false
  init(align: String = "stretch") { self.align = align }
}

// MARK: Text

/// Draws text, so it has something to do when the user picks another text size
protocol Lettered: Control { func restyle() }

func textWeight(_ value: Any) -> PFont.Weight { ["regular": .regular, "medium": .medium, "semibold": .semibold, "bold": .bold][value as? String ?? ""] ?? .regular }

/// A line as thin as this screen can draw it, at the bottom of a place one point high
final class Hairline: PView, Control {
  let flex = Flex()
  private let line = Surface()
  init() { super.init(frame: .zero); line.fill = "separator"; addSubview(line) }
  required init?(coder: NSCoder) { fatalError() }
  func set(_ key: String, _ value: Any) -> Bool { if key != "color" { return false }; line.fill = value as? String; return true }
  func natural(_ maxWidth: CGFloat) -> CGSize { CGSize(width: 0, height: 1) }
  #if os(macOS)
  override var isFlipped: Bool { true }
  override func layout() { super.layout(); place(window?.backingScaleFactor ?? 2) }
  #else
  override func layoutSubviews() { super.layoutSubviews(); place(max(1, traitCollection.displayScale)) }
  #endif
  private func place(_ scale: CGFloat) { line.frame = CGRect(x: 0, y: bounds.height - 1 / scale, width: bounds.width, height: 1 / scale) }
}

#if os(macOS)
typealias TextView = NSView
#else
typealias TextView = UILabel
#endif
final class Label: TextView, Lettered {
  let flex = Flex()
  private var content = "", size = defaultFontSize, weight = PFont.Weight.regular, color = "label", strike = false, lines = 0, mono = false, serif = false, centered = false
  /// How many leading characters are lit; without it, all of them
  private(set) var lit: Int?
  var string: String { content }

  func set(_ key: String, _ value: Any) -> Bool {
    switch key {
    case "text": content = value as? String ?? "\(value)"
    case "size": size = points(value)
    case "weight": weight = textWeight(value)
    case "color": color = value as? String ?? "label"
    case "serif": serif = value as? Bool ?? false
    case "strike": strike = value as? Bool ?? false
    case "mono": mono = value as? Bool ?? false
    case "centered": centered = value as? Bool ?? false
    case "selectable": pick(value as? Bool ?? false)
    case "lines": lines = Int(number(value)); limit(lines)
    case "lit":
      let next = Int(number(value))
      if let lit, lit != next { fade() }
      lit = next
    default: return false
    }
    if key != "text" { styled = false }
    drawn = false
    #if os(macOS)
    needsLayout = true
    #else
    setNeedsLayout()
    #endif
    return true
  }
  func restyle() { (styled, drawn) = (false, false); draw() }
  /// Whether it shows the text and the look it was given. Several are often set in a row, and drawing text costs something, so it waits until somebody needs to know its size or it is laid out
  private var drawn = true, styled = false
  private var face: PFont {
    let size = legible(size)
    if mono { return .monospacedSystemFont(ofSize: size, weight: weight) }
    if serif {
      let look = PFont.systemFont(ofSize: size, weight: weight).fontDescriptor.withDesign(.serif)
      #if os(macOS)
      if let look, let font = PFont(descriptor: look, size: size) { return font }
      #else
      if let look { return PFont(descriptor: look, size: size) }
      #endif
    }
    return .monospacedDigitSystemFont(ofSize: size, weight: weight)
  }
  private func draw() {
    if drawn && styled { return }
    drawn = true
    #if !os(macOS)
    // The plain kind, which nearly all text is, takes the system less work
    if !strike, lit == nil {
      if attributed { attributedText = nil; attributed = false; styled = false }
      if !styled { (font, textColor, textAlignment, styled) = (face, platformColor(color), centered ? .center : .natural, true) }
      text = content
      return
    }
    attributed = true
    #endif
    styled = true
    var attributes: [NSAttributedString.Key: Any] = [.font: face, .foregroundColor: platformColor(color)]
    if lines == 1 || centered {
      let paragraph = NSMutableParagraphStyle()
      if lines == 1 { paragraph.lineBreakMode = .byTruncatingTail }
      if centered { paragraph.alignment = .center }
      attributes[.paragraphStyle] = paragraph
    }
    if strike { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
    let whole = NSMutableAttributedString(string: content, attributes: attributes)
    if let lit, lit < whole.length { whole.addAttribute(.foregroundColor, value: platformColor(color).withAlphaComponent(0.4), range: NSRange(location: lit, length: whole.length - lit)) }
    show(whole)
  }
  /// The next drawing fades over from the old look
  private func fade() {
    let change = CATransition()
    change.type = .fade
    change.duration = 0.2
    #if os(macOS)
    field.wantsLayer = true
    field.layer?.add(change, forKey: "lit")
    #else
    layer.add(change, forKey: "lit")
    #endif
  }

  // ---- Its size ----
  // Asking the system for the size of a text is most of the work of laying out a list, and in a list the same short ones (a time, a number) come again and again
  private struct Look: Hashable { let size: CGFloat, weight: CGFloat, mono: Bool, serif: Bool }
  private struct Words: Hashable { let look: Look, text: String }
  private static var sizes: [Words: CGSize] = [:], heights: [Look: CGFloat] = [:]
  private var look: Look { Look(size: legible(size), weight: weight.rawValue, mono: mono, serif: serif) }
  /// One line in one look, and only letters that the system font has itself: however long, it is as tall as the font. Others may come from a taller one. (0xC9 is where UTF-8 leaves the Latin letters)
  private var simple: Bool { lines == 1 && !strike && lit == nil && !content.isEmpty && content.utf8.allSatisfy { $0 >= 0x20 && $0 < 0xC9 } }
  func natural(_ maxWidth: CGFloat) -> CGSize {
    guard simple else { return fits(maxWidth) }
    // Measured with all the room in the world: one that was cut short says nothing about how long it really is
    let words = Words(look: look, text: content), known = Label.sizes[words], whole = known ?? fits(.greatestFiniteMagnitude)
    if known == nil {
      if Label.sizes.count >= 1000 { Label.sizes.removeAll(keepingCapacity: true) }
      Label.sizes[words] = whole
    }
    return whole.width <= maxWidth ? whole : fits(maxWidth)
  }
  func tall(_ maxWidth: CGFloat) -> CGFloat? {
    guard maxWidth > 0, simple else { return nil }
    if let height = Label.heights[look] { return height }
    let height = fits(maxWidth).height
    Label.heights[look] = height
    return height
  }

  #if os(macOS)
  private let field = NSTextField(wrappingLabelWithString: "")
  init() { super.init(frame: .zero); field.isSelectable = false; addSubview(field) }
  private func show(_ s: NSAttributedString) { field.attributedStringValue = s }
  private func limit(_ n: Int) { field.maximumNumberOfLines = n }
  private func pick(_ on: Bool) { field.isSelectable = on; field.allowsEditingTextAttributes = on } // without the latter, selecting would drop colors and fonts
  override func hitTest(_ point: NSPoint) -> NSView? { field.isSelectable ? super.hitTest(point) : nil } // text does not block clicks
  private func fits(_ maxWidth: CGFloat) -> CGSize {
    draw()
    return field.cell!.cellSize(forBounds: CGRect(x: 0, y: 0, width: maxWidth, height: .greatestFiniteMagnitude))
  }
  override func layout() { super.layout(); draw(); field.frame = bounds }
  #else
  /// It shows text in more than one look, or struck through
  private var attributed = false
  init() { super.init(frame: .zero); numberOfLines = 0 }
  private func show(_ s: NSAttributedString) { attributedText = s }
  private func limit(_ n: Int) { numberOfLines = n }
  /// Touching and holding offers to copy it, all of it
  private func pick(_ on: Bool) {
    #if os(iOS) // tvOS has no clipboard
    isUserInteractionEnabled = on
    guard on, interactions.isEmpty else { return }
    let menu = UIEditMenuInteraction(delegate: self)
    addInteraction(menu)
    addGestureRecognizer(Held { [weak self] at in if let self, self.isUserInteractionEnabled { menu.presentEditMenu(with: UIEditMenuConfiguration(identifier: nil, sourcePoint: at)) } })
    #endif
  }
  private final class Held: UILongPressGestureRecognizer {
    private let act: (CGPoint) -> Void
    init(_ act: @escaping (CGPoint) -> Void) { self.act = act; super.init(target: nil, action: nil); addTarget(self, action: #selector(held)) }
    @objc private func held() { if state == .began { act(location(in: view)) } }
  }
  private func fits(_ maxWidth: CGFloat) -> CGSize {
    draw()
    let size = sizeThatFits(CGSize(width: maxWidth, height: .greatestFiniteMagnitude))
    return CGSize(width: min(size.width, maxWidth), height: size.height)
  }
  override func layoutSubviews() { draw(); super.layoutSubviews() }
  #endif
  required init?(coder: NSCoder) { fatalError() }
}
#if os(iOS)
extension Label: UIEditMenuInteractionDelegate {
  func editMenuInteraction(_ menu: UIEditMenuInteraction, menuFor configuration: UIEditMenuConfiguration, suggestedActions: [UIMenuElement]) -> UIMenu? {
    // The system's own word for it, in the user's language
    UIMenu(children: [UIAction(title: Bundle(for: UIView.self).localizedString(forKey: "Copy", value: "Copy", table: nil)) { [string] _ in Outside.copy(string) }])
  }
  func editMenuInteraction(_ menu: UIEditMenuInteraction, targetRectFor configuration: UIEditMenuConfiguration) -> CGRect { bounds }
}
#endif

#if os(macOS)
// MARK: AppKit controls

final class Button: NSButton, Control {
  let flex = Flex()
  init() {
    super.init(frame: .zero)
    bezelStyle = .push
    target = self
    action = #selector(fire)
  }
  func set(_ key: String, _ value: Any) -> Bool {
    switch key {
    case "text": title = value as? String ?? ""
    case "symbol":
      let name = value as? String ?? ""
      image = name.isEmpty ? nil : NSImage(systemSymbolName: name, accessibilityDescription: nil)
      imagePosition = name.isEmpty ? .noImage : .imageLeading
      imageHugsTitle = true
    case "enabled": isEnabled = value as? Bool ?? true
    case "large": controlSize = value as? Bool == true ? .large : .regular
    case "kind":
      if ["primary", "glass-primary"].contains(value as? String) { bezelColor = accentColor }
      if value as? String == "plain" { isBordered = false; contentTintColor = accentColor }
    default: return false
    }
    return true
  }
  @objc private func fire() { flex.handlers["onPress"]?(NSNull()) }
  func natural(_ maxWidth: CGFloat) -> CGSize { intrinsicContentSize }
  required init?(coder: NSCoder) { fatalError() }
}

final class Toggle: NSSwitch, Control {
  let flex = Flex()
  init() {
    super.init(frame: .zero)
    controlSize = .small
    target = self
    action = #selector(fire)
  }
  func set(_ key: String, _ value: Any) -> Bool {
    switch key {
    case "value": state = value as? Bool == true ? .on : .off
    case "enabled": isEnabled = value as? Bool ?? true
    case "label": setAccessibilityLabel(value as? String)
    default: return false
    }
    return true
  }
  @objc private func fire() { flex.handlers["onChange"]?(state == .on) }
  func natural(_ maxWidth: CGFloat) -> CGSize { intrinsicContentSize }
  required init?(coder: NSCoder) { fatalError() }
}

/// Single-line inputs. A password input has to be a subclass of NSSecureTextField (the system checks), so it cannot inherit from the plain one; what they share is written here.
protocol Field: NSTextField, NSTextFieldDelegate, Control {}
extension Field {
  func prepare() {
    bezelStyle = .roundedBezel
    controlSize = .large
    cell!.isScrollable = true
    delegate = self
  }
  func set(_ key: String, _ value: Any) -> Bool {
    switch key {
    case "value": if let s = value as? String, s != stringValue { stringValue = s }
    case "placeholder": placeholderString = value as? String
    case "submit", "weight": break // Return has no label on a Mac
    case "focus": focus(value as? Bool ?? false)
    case "look": // no border, only text
      isBezeled = false
      isBordered = false
      drawsBackground = false
      focusRingType = .none
    case "size": font = .systemFont(ofSize: points(value))
    default: return false
    }
    return true
  }
  func natural(_ maxWidth: CGFloat) -> CGSize { CGSize(width: 120, height: intrinsicContentSize.height) }
  func arrived() { if flex.focus, let window { DispatchQueue.main.async { window.makeFirstResponder(self) } } }
  fileprivate func focus(_ on: Bool) {
    if flex.focus == on { return }
    flex.focus = on
    if on { arrived() } else if let window, currentEditor() != nil { window.makeFirstResponder(nil) }
  }
  func focused(_ on: Bool) { flex.focus = on; flex.handlers["onFocus"]?(on) }
  func changed() { flex.handlers["onInput"]?(stringValue) }
  func submit(_ selector: Selector) -> Bool {
    guard selector == #selector(NSResponder.insertNewline), let submit = flex.handlers["onSubmit"] else { return false }
    submit(NSNull())
    return true
  }
}
final class Input: NSTextField, Field {
  let flex = Flex()
  override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); arrived() }
  init() { super.init(frame: .zero); prepare() }
  required init?(coder: NSCoder) { fatalError() }
  func controlTextDidChange(_ note: Notification) { changed() }
  func controlTextDidBeginEditing(_ note: Notification) { focused(true) }
  func controlTextDidEndEditing(_ note: Notification) { focused(false) }
  func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool { submit(selector) }
}
/// An input that hides what is typed
final class Secret: NSSecureTextField, Field {
  let flex = Flex()
  override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); arrived() }
  init() { super.init(frame: .zero); prepare() }
  required init?(coder: NSCoder) { fatalError() }
  func controlTextDidChange(_ note: Notification) { changed() }
  func controlTextDidBeginEditing(_ note: Notification) { focused(true) }
  func controlTextDidEndEditing(_ note: Notification) { focused(false) }
  func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool { submit(selector) }
}
/// An input of several lines, only text, that grows with what is in it. Return submits if there is somewhere to submit to, ⇧Return and ⌥Return start a new line;
/// a Return that belongs to an input method (choosing Chinese or Japanese characters) never gets here
final class TextArea: NSTextField, Field {
  let flex = Flex()
  private var most = CGFloat.greatestFiniteMagnitude
  init() {
    super.init(frame: .zero)
    isBezeled = false
    isBordered = false
    drawsBackground = false
    focusRingType = .none
    font = .systemFont(ofSize: defaultFontSize)
    lineBreakMode = .byWordWrapping
    usesSingleLineMode = false
    cell!.wraps = true
    cell!.isScrollable = false
    delegate = self
  }
  required init?(coder: NSCoder) { fatalError() }
  /// However the text got here, it may need another height
  override var stringValue: String { didSet { mark(self) } }
  override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); arrived() }
  func set(_ key: String, _ value: Any) -> Bool {
    switch key {
    case "value": if let text = value as? String, text != stringValue { stringValue = text }
    case "placeholder": placeholderString = value as? String; mark(self)
    case "submit", "weight": break
    case "label": setAccessibilityLabel(value as? String)
    case "size": font = .systemFont(ofSize: points(value)) // the bridge lays it out again
    case "most": most = number(value); mark(self)
    case "focus": focus(value as? Bool ?? false)
    default: return false
    }
    return true
  }
  func natural(_ maxWidth: CGFloat) -> CGSize {
    // A last line that is still empty takes room too, and so does all of the placeholder. The field keeps 2 points on either side
    let shown = stringValue.isEmpty ? placeholderString ?? "" : stringValue, text = shown.isEmpty || shown.hasSuffix("\n") ? shown + " " : shown
    let height = (text as NSString).boundingRect(with: CGSize(width: max(1, maxWidth - 4), height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font!]).height
    return CGSize(width: maxWidth, height: min(most, ceil(height) + 2))
  }
  func controlTextDidChange(_ note: Notification) { changed(); mark(self) }
  func controlTextDidBeginEditing(_ note: Notification) { focused(true) }
  func controlTextDidEndEditing(_ note: Notification) { focused(false) }
  func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
    if selector == #selector(NSResponder.insertNewline), flex.handlers["onSubmit"] == nil || NSApp.currentEvent?.modifierFlags.contains(.shift) == true {
      textView.insertNewlineIgnoringFieldEditor(nil)
      return true
    }
    return submit(selector)
  }
}

/// Background and rounded corners. Colors are resolved while drawing, so they follow light and dark mode.
class Surface: NSView {
  var fill: String? { didSet { wantsLayer = true; needsDisplay = true } }
  var radius: CGFloat = 0 { didSet { wantsLayer = true; needsDisplay = true } }
  /// A gradient from top to bottom, behind the content
  private var shade: CAGradientLayer?
  var gradient: [(at: Double, color: String)] = [] {
    didSet {
      wantsLayer = true
      let layer = shade ?? CAGradientLayer()
      if shade == nil { shade = layer; self.layer!.insertSublayer(layer, at: 0) }
      layer.zPosition = -1
      layer.colors = gradient.map { platformColor($0.color).cgColor }
      layer.locations = gradient.map { NSNumber(value: $0.at) }
      layer.frame = bounds
    }
  }
  override func setFrameSize(_ size: NSSize) {
    super.setFrameSize(size)
    guard let shade else { return }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    shade.frame = bounds
    shade.cornerRadius = radius
    CATransaction.commit()
  }
  override var isFlipped: Bool { true }
  override var wantsUpdateLayer: Bool { fill != nil }
  override func updateLayer() {
    layer?.backgroundColor = fill.map { platformColor($0).cgColor }
    layer?.cornerRadius = radius
  }
}

final class Scroll: NSScrollView, Control, Wrapper {
  let content = Box(.column)
  var flex: Flex { content.flex }
  private var reported: [Double] = []
  private var started = false
  private(set) var sideways = false
  init() {
    super.init(frame: .zero)
    drawsBackground = false
    hasVerticalScroller = true
    autohidesScrollers = true
    documentView = content
    contentView.postsBoundsChangedNotifications = true
    NotificationCenter.default.addObserver(self, selector: #selector(scrolled), name: NSView.boundsDidChangeNotification, object: contentView)
    NotificationCenter.default.addObserver(self, selector: #selector(browsed), name: NSScrollView.willStartLiveScrollNotification, object: self)
  }
  @objc private func scrolled() {
    started = started || !Root.arranging
    if report() { root(of: self)?.flush() }
  }
  @objc func browsed() { flex.handlers["onBrowse"]?(NSNull()) }
  /// Who this scroll gesture belongs to is settled at its start and does not change midway
  private var mine = true
  override func scrollWheel(with event: NSEvent) {
    if !sideways { if event.phase.isEmpty { browsed() }; return super.scrollWheel(with: event) }
    if event.phase == .mayBegin { super.scrollWheel(with: event); nextResponder?.scrollWheel(with: event); return }
    if event.phase == .began || (event.phase.isEmpty && event.momentumPhase.isEmpty) { mine = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) }
    if mine { super.scrollWheel(with: event) } else { nextResponder?.scrollWheel(with: event) }
  }

  /// Tells JS when the visible area changed; returns whether it did.
  @discardableResult func report() -> Bool {
    guard let handler = flex.handlers["onViewport"] else { return false }
    let v = contentView.bounds
    let next = [v.minY, v.width, v.height, contentInsets.top, v.minX].map(Double.init)
    if next == reported || v.width <= 0 { return false }
    reported = next
    handler(next)
    return true
  }
  func fit(_ size: CGSize) {
    if content.frame.size != size { content.frame = CGRect(origin: .zero, size: size) }
    // Stays at the very top until the user has scrolled; the system turns the toolbar's height into contentInsets
    if !started, contentView.bounds.minY != -contentInsets.top { contentView.scroll(to: CGPoint(x: 0, y: -contentInsets.top)) }
    if let (y, smooth) = wanted {
      wanted = nil
      let to = CGPoint(x: 0, y: max(-contentInsets.top, min(y, size.height - contentView.bounds.height)))
      if smooth { return glide(to) }
      started = true
      reported = [] // report wherever it ends up: JS thinks it reached y, but either end may have stopped it
      contentView.scroll(to: to)
      reflectScrolledClipView(contentView)
    }
  }
  /// Where JS wants to scroll. It waits until the content's new height is laid out, so both take effect in the same frame.
  private var wanted: (y: CGFloat, smooth: Bool)?
  func set(_ key: String, _ value: Any) -> Bool {
    switch key {
    case "offset": if let to = value as? [String: Any], let y = to["y"] { wanted = (number(y), to["smooth"] as? Bool ?? false) }
    case "reveal": target = (value as? [String: Any])?["id"] as? String; if target == nil { revealed = nil }
    case "fades": break
    case "bare": hasVerticalScroller = value as? Bool != true
    case "sideways":
      sideways = value as? Bool ?? false
      hasVerticalScroller = !sideways
      automaticallyAdjustsContentInsets = !sideways
      verticalScrollElasticity = sideways ? .none : .automatic
    default: return content.set(key, value)
    }
    return true
  }
  /// The control to scroll to the middle. Scrolls once it has a position
  private var target: String?
  private(set) var revealed: String?
  func revealTarget() {
    func search(_ view: NSView) -> NSView? {
      if control(view)?.flex.id == target { return view }
      for child in view.subviews { if let found = search(child) { return found } }
      return nil
    }
    guard target != nil, let view = search(content) else { return }
    revealed = target
    target = nil
    let top = contentInsets.top, seen = contentView.bounds.height - top
    let middle = content.convert(view.bounds, from: view).midY
    glide(CGPoint(x: 0, y: max(-top, min(middle - top - seen / 2, content.frame.height - contentView.bounds.height))))
  }
  private func glide(_ to: CGPoint) {
    if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || !started { started = true; return contentView.scroll(to: to) }
    NSAnimationContext.runAnimationGroup {
      $0.duration = 0.4
      $0.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
      contentView.animator().setBoundsOrigin(to)
    }
  }
  func natural(_ maxWidth: CGFloat) -> CGSize { content.natural(maxWidth) }
  required init?(coder: NSCoder) { fatalError() }
}
#endif

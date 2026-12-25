// AppKit 和 UIKit 的差异都收在这个文件里，其余代码两端共用。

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
let platformName = "iOS"
let defaultFontSize: CGFloat = 17
#endif

#if os(macOS)
/// App 可以换成自己的强调色，开着的窗口马上跟着变
var accentColor = NSColor.controlAccentColor {
  didSet {
    accents += 1
    func tint(_ view: NSView) {
      if let control = view as? Control {
        for (key, value) in control.flex.tints { _ = control.set(key, value) }
        (control as? Slider)?.trackFillColor = accentColor
      }
      view.subviews.forEach(tint)
    }
    for window in NSApp.windows { window.contentView.map(tint) }
  }
}
/// 换过几次强调色
private(set) var accents = 0
let namedAccents: [String: NSColor] = ["red": .systemRed, "orange": .systemOrange, "yellow": .systemYellow, "green": .systemGreen, "blue": .systemBlue, "purple": .systemPurple, "pink": .systemPink]
#endif

func platformColor(_ name: String) -> PColor {
  if name.hasPrefix("#"), let v = UInt32(name.dropFirst(), radix: 16) {
    let solid = name.count <= 7, rgb = solid ? v : v >> 8 // 八位的，最后两位是不透明度
    return PColor(red: CGFloat(rgb >> 16 & 255) / 255, green: CGFloat(rgb >> 8 & 255) / 255, blue: CGFloat(rgb & 255) / 255, alpha: solid ? 1 : CGFloat(v & 255) / 255)
  }
  #if os(macOS)
  switch name {
  case "clear": return .clear
  case "secondary": return .secondaryLabelColor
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
  case "accent": return .tintColor
  case "danger": return .systemRed
  case "card": return .secondarySystemBackground
  case "separator": return .separator
  default: return .label
  }
  #endif
}

/// 平台控件的统一接口。每个实例都带着自己的布局属性和事件回调。
protocol Control: PView {
  var flex: Flex { get }
  func set(_ key: String, _ value: Any) -> Bool
  func natural(_ maxWidth: CGFloat) -> CGSize
}

final class Flex {
  var gap: CGFloat = 0, padding: CGFloat = 0, grow: CGFloat = 0
  /// 横排放不下时，差的宽度由 shrink 大于零的几个按原来的宽度分担
  var shrink: CGFloat = 0
  var width: CGFloat?, height: CGFloat?
  /// 高 = 宽 × aspect
  var aspect: CGFloat?
  /// 只在 free 容器里有用：由 JS 直接给出位置
  var x: CGFloat = 0, y: CGFloat = 0
  var visible = true
  /// 位置变动不超过这么远时滑过去，再远就直接到位；0 是从不滑动
  var glide: CGFloat = 0
  /// 控件类型和标识，给测试和读屏软件用
  var type = "", id: String?
  /// 是几个里选一个的那种，要告诉读屏软件选没选中
  var selectable = false
  /// 自己或子孙变过，需要重排。没变过的子树整棵跳过。
  var dirty = true
  var measured: [CGFloat: CGSize] = [:]
  var placed: CGSize?
  /// 内容从工具栏下面开始排
  var belowToolbar = false
  /// 用到强调色的属性，换颜色时重新设一遍
  var tints: [String: String] = [:]
  /// 画在别的窗口里，不占这里的位置
  var detached = false
  /// 出现和消失的样子："fade" 淡入淡出，"trailing" 从右边滑进滑出；空的就是立刻
  var transition = ""
  /// 刚放进正在显示的界面，排好位置就开始入场
  var entering = false
  /// JS 那边已经没有它了，只是还在退场
  var leaving = false
  var align: String, justify = "start"
  /// JS 回调。节点移除时清空，否则 JS 和视图会互相持有。
  var handlers: [String: (Any) -> Void] = [:]
  var menu: JSValue?
  /// 输入框一出现光标就在里面
  var focus = false
  init(align: String = "stretch") { self.align = align }
}

// MARK: 文字

final class Label: PView, Control {
  let flex = Flex()
  private var content = "", size = defaultFontSize, weight = PFont.Weight.regular, color = "label", strike = false, lines = 0, mono = false, centered = false
  /// 亮着前几个字；没有就全亮
  private(set) var lit: Int?
  var string: String { content }

  func set(_ key: String, _ value: Any) -> Bool {
    switch key {
    case "text": content = value as? String ?? "\(value)"
    case "size": size = number(value)
    case "weight": weight = ["semibold": .semibold, "bold": .bold][value as? String ?? ""] ?? .regular
    case "color": color = value as? String ?? "label"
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
    var attributes: [NSAttributedString.Key: Any] = [
      .font: mono ? PFont.monospacedSystemFont(ofSize: size, weight: weight) : PFont.monospacedDigitSystemFont(ofSize: size, weight: weight), .foregroundColor: platformColor(color),
    ]
    if lines == 1 || centered {
      let paragraph = NSMutableParagraphStyle()
      if lines == 1 { paragraph.lineBreakMode = .byTruncatingTail }
      if centered { paragraph.alignment = .center }
      attributes[.paragraphStyle] = paragraph
    }
    if strike { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
    let styled = NSMutableAttributedString(string: content, attributes: attributes)
    if let lit, lit < styled.length { styled.addAttribute(.foregroundColor, value: platformColor(color).withAlphaComponent(0.4), range: NSRange(location: lit, length: styled.length - lit)) }
    show(styled)
    return true
  }
  /// 下一次画的时候从旧样子淡过去
  private func fade() {
    let change = CATransition()
    change.type = .fade
    change.duration = 0.2
    #if os(macOS)
    field.wantsLayer = true
    field.layer?.add(change, forKey: "lit")
    #else
    field.layer.add(change, forKey: "lit")
    #endif
  }

  #if os(macOS)
  private let field = NSTextField(wrappingLabelWithString: "")
  init() { super.init(frame: .zero); field.isSelectable = false; addSubview(field) }
  private func show(_ s: NSAttributedString) { field.attributedStringValue = s }
  private func limit(_ n: Int) { field.maximumNumberOfLines = n }
  private func pick(_ on: Bool) { field.isSelectable = on; field.allowsEditingTextAttributes = on } // 不开后面这个，一选中颜色和字体就没了
  override func hitTest(_ point: NSPoint) -> NSView? { field.isSelectable ? super.hitTest(point) : nil } // 文字不挡点击
  func natural(_ maxWidth: CGFloat) -> CGSize {
    field.cell!.cellSize(forBounds: CGRect(x: 0, y: 0, width: maxWidth, height: .greatestFiniteMagnitude))
  }
  override func layout() { super.layout(); field.frame = bounds }
  #else
  private let field = UILabel()
  init() { super.init(frame: .zero); field.numberOfLines = 0; addSubview(field) }
  private func show(_ s: NSAttributedString) { field.attributedText = s }
  private func limit(_ n: Int) { field.numberOfLines = n }
  private func pick(_ on: Bool) {}
  func natural(_ maxWidth: CGFloat) -> CGSize { field.sizeThatFits(CGSize(width: maxWidth, height: .greatestFiniteMagnitude)) }
  override func layoutSubviews() { super.layoutSubviews(); field.frame = bounds }
  #endif
  required init?(coder: NSCoder) { fatalError() }
}

#if os(macOS)
// MARK: AppKit 控件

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
    case "kind":
      if value as? String == "primary" { bezelColor = accentColor }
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
    case "label": setAccessibilityLabel(value as? String)
    default: return false
    }
    return true
  }
  @objc private func fire() { flex.handlers["onChange"]?(state == .on) }
  func natural(_ maxWidth: CGFloat) -> CGSize { intrinsicContentSize }
  required init?(coder: NSCoder) { fatalError() }
}

/// 单行输入框。密码框必须是 NSSecureTextField 的子类（系统会检查），没法继承普通的那个，所以共用的写在这里。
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
    case "focus": flex.focus = value as? Bool ?? false
    case "look": // 没有边框，只有字
      isBezeled = false
      isBordered = false
      drawsBackground = false
      focusRingType = .none
    case "size": font = .systemFont(ofSize: number(value))
    default: return false
    }
    return true
  }
  func natural(_ maxWidth: CGFloat) -> CGSize { CGSize(width: 120, height: intrinsicContentSize.height) }
  func arrived() { if flex.focus, let window { DispatchQueue.main.async { window.makeFirstResponder(self) } } }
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
  func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool { submit(selector) }
}
/// 不显示内容的输入框
final class Secret: NSSecureTextField, Field {
  let flex = Flex()
  override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); arrived() }
  init() { super.init(frame: .zero); prepare() }
  required init?(coder: NSCoder) { fatalError() }
  func controlTextDidChange(_ note: Notification) { changed() }
  func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool { submit(selector) }
}

/// 背景和圆角。颜色在绘制时解析，深浅色切换会自动跟随。
class Surface: NSView {
  var fill: String? { didSet { wantsLayer = true; needsDisplay = true } }
  var radius: CGFloat = 0 { didSet { wantsLayer = true; needsDisplay = true } }
  /// 从上到下的渐变，垫在内容下面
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
  /// 这一次滚动手势归谁，开始时就定下来，中途不换
  private var mine = true
  override func scrollWheel(with event: NSEvent) {
    if !sideways { if event.phase.isEmpty { browsed() }; return super.scrollWheel(with: event) }
    if event.phase == .mayBegin { super.scrollWheel(with: event); nextResponder?.scrollWheel(with: event); return }
    if event.phase == .began || (event.phase.isEmpty && event.momentumPhase.isEmpty) { mine = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) }
    if mine { super.scrollWheel(with: event) } else { nextResponder?.scrollWheel(with: event) }
  }

  /// 可视区域变了就告诉 JS；返回有没有变。
  @discardableResult func report() -> Bool {
    guard let handler = flex.handlers["onViewport"] else { return false }
    let v = contentView.bounds
    let next = [v.minY, v.width, v.height, contentInsets.top, v.minX].map(Double.init)
    if next == reported || v.width <= 0 { return false }
    reported = next
    handler(["y": next[0], "width": next[1], "height": next[2], "top": next[3], "x": next[4]])
    return true
  }
  func fit(_ size: CGSize) {
    if content.frame.size != size { content.frame = CGRect(origin: .zero, size: size) }
    // 用户还没滚过时停在最顶端；工具栏的高度由系统算成 contentInsets
    if !started, contentView.bounds.minY != -contentInsets.top { contentView.scroll(to: CGPoint(x: 0, y: -contentInsets.top)) }
    if let (y, smooth) = wanted {
      wanted = nil
      let to = CGPoint(x: 0, y: max(-contentInsets.top, min(y, size.height - contentView.bounds.height)))
      if smooth { return glide(to) }
      started = true
      reported = [] // 不管最后停在哪都报一次：JS 以为到了 y，实际可能被两头挡住
      contentView.scroll(to: to)
      reflectScrolledClipView(contentView)
    }
  }
  /// JS 要滚到哪里。等内容的新高度排好了再滚，两者在同一帧生效。
  private var wanted: (y: CGFloat, smooth: Bool)?
  func set(_ key: String, _ value: Any) -> Bool {
    switch key {
    case "offset": if let to = value as? [String: Any], let y = to["y"] { wanted = (number(y), to["smooth"] as? Bool ?? false) }
    case "reveal": target = (value as? [String: Any])?["id"] as? String; if target == nil { revealed = nil }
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
  /// 要滚到正中间的控件。等它排好了位置再滚
  private var target: String?
  private(set) var revealed: String?
  func revealTarget() {
    func search(_ view: NSView) -> NSView? {
      if (view as? Control)?.flex.id == target { return view }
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
#else
// MARK: UIKit 控件

final class Button: UIButton, Control {
  let flex = Flex()
  init() {
    super.init(frame: .zero)
    configuration = .gray()
    addAction(UIAction { [unowned self] _ in flex.handlers["onPress"]?(NSNull()) }, for: .primaryActionTriggered)
  }
  func set(_ key: String, _ value: Any) -> Bool {
    switch key {
    case "text": configuration?.title = value as? String
    case "symbol": configuration?.image = (value as? String).flatMap { UIImage(systemName: $0) }; configuration?.imagePadding = 5
    case "enabled": isEnabled = value as? Bool ?? true
    case "kind":
      let title = configuration?.title
      if value as? String == "primary" { configuration = .filled() }
      if value as? String == "plain" {
        configuration = .plain()
        configuration?.contentInsets = .init(top: 6, leading: 4, bottom: 6, trailing: 4)
      }
      configuration?.title = title
    default: return false
    }
    return true
  }
  func natural(_ maxWidth: CGFloat) -> CGSize { intrinsicContentSize }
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
    case "label": accessibilityLabel = value as? String
    default: return false
    }
    return true
  }
  func natural(_ maxWidth: CGFloat) -> CGSize { intrinsicContentSize }
  required init?(coder: NSCoder) { fatalError() }
}

final class Secret: Input {
  override init() { super.init(); isSecureTextEntry = true; textContentType = .password }
  required init?(coder: NSCoder) { fatalError() }
}
class Input: UITextField, UITextFieldDelegate, Control {
  let flex = Flex()
  init() {
    super.init(frame: .zero)
    borderStyle = .roundedRect
    returnKeyType = .done
    delegate = self
    addAction(UIAction { [unowned self] _ in flex.handlers["onInput"]?(text ?? "") }, for: .editingChanged)
  }
  func set(_ key: String, _ value: Any) -> Bool {
    switch key {
    case "value": if let s = value as? String, s != text { text = s }
    case "placeholder": placeholder = value as? String
    default: return false
    }
    return true
  }
  func textFieldShouldReturn(_ field: UITextField) -> Bool {
    flex.handlers["onSubmit"]?(NSNull())
    return false
  }
  func natural(_ maxWidth: CGFloat) -> CGSize { CGSize(width: 120, height: 38) }
  required init?(coder: NSCoder) { fatalError() }
}

class Surface: UIView {
  var fill: String? { didSet { backgroundColor = fill.map(platformColor) } }
  var radius: CGFloat = 0 { didSet { layer.cornerRadius = radius; layer.cornerCurve = .continuous } }
}

final class Scroll: UIScrollView, Control, Wrapper {
  let content = Box(.column)
  var flex: Flex { content.flex }
  init() {
    super.init(frame: .zero)
    alwaysBounceVertical = true
    keyboardDismissMode = .interactive
    addSubview(content)
  }
  func report() -> Bool { false }
  func fit(_ size: CGSize) { content.frame = CGRect(origin: .zero, size: size); contentSize = size }
  func set(_ key: String, _ value: Any) -> Bool { content.set(key, value) }
  func natural(_ maxWidth: CGFloat) -> CGSize { content.natural(maxWidth) }
  required init?(coder: NSCoder) { fatalError() }
}
#endif

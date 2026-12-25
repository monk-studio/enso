// macOS 专属控件，对应 src/mac.ts。
#if os(macOS)
import AppKit
import CryptoKit
import JavaScriptCore
import UniformTypeIdentifiers

func macControl(_ type: String) -> Control? {
  switch type {
  case "image": return Picture()
  case "icon-button": return IconButton()
  case "slider": return Slider()
  case "glass": return Glass()
  case "chrome": return Chrome()
  case "select": return Select()
  case "pane": return Pane()
  case "progress": return Progress()
  default: return nil
  }
}

/// 忙着的小圈；给了 value 就是进度条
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

// MARK: 菜单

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
/// 点开的这一刻才去问 JS 有哪些项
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
/// 从按钮下面弹出来
private func drop(_ menu: NSMenu?, from view: NSView, x: CGFloat = 0) {
  menu?.popUp(positioning: nil, at: CGPoint(x: x, y: view.isFlipped ? view.bounds.maxY + 4 : -4), in: view)
}

// MARK: 图片

/// 取来的图在本机留一份。网址里带着图的版本，图换了网址就换，所以不用问新不新；三十天没看过的删掉。
private final class Kept {
  private let queue = DispatchQueue(label: "kept images", qos: .utility)
  private let folder: URL = {
    #if DRIVER || SELFTEST
    Disk.shared.folder.appendingPathComponent("images")
    #else
    FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent(Bundle.main.bundleIdentifier!).appendingPathComponent("images")
    #endif
  }()
  private let month: TimeInterval = 30 * 86_400, day: TimeInterval = 86_400
  init() {
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    queue.async { [self] in for (url, seen, _) in all() where seen < Date().addingTimeInterval(-month) { try? FileManager.default.removeItem(at: url) } }
  }
  private func file(_ source: String) -> URL { folder.appendingPathComponent(SHA256.hash(data: Data(source.utf8)).map { String(format: "%02x", $0) }.joined()) }
  private func all() -> [(URL, Date, Int)] {
    ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey])) ?? []).map {
      let facts = try? $0.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
      return ($0, facts?.contentModificationDate ?? .distantPast, facts?.fileSize ?? 0)
    }
  }
  func read(_ source: String) -> Data? {
    let url = file(source)
    guard let data = try? Data(contentsOf: url) else { return nil }
    // 看过一次就再留三十天；一天记一次就够
    queue.async { [day] in
      if let seen = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, seen < Date().addingTimeInterval(-day) {
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
      }
    }
    return data
  }
  func write(_ source: String, _ data: Data) { queue.async { [self] in try? data.write(to: file(source), options: .atomic) } }
  func size(_ done: @escaping (Int) -> Void) { queue.async { [self] in let bytes = all().reduce(0) { $0 + $1.2 }; DispatchQueue.main.async { done(bytes) } } }
  func clear(_ done: @escaping () -> Void) { queue.async { [self] in for (url, _, _) in all() { try? FileManager.default.removeItem(at: url) }; DispatchQueue.main.async(execute: done) } }
}

/// 解码在后台做，结果按「来源 + 像素尺寸」缓存。
final class ImageStore {
  static let shared = ImageStore()
  private let cache = NSCache<NSString, CGImage>()
  private let queue = DispatchQueue(label: "images", qos: .userInitiated, attributes: .concurrent)
  init() { cache.totalCostLimit = 192 << 20 }

  private let kept = Kept()
  /// 本机留着的那份够用，系统就不用再留一份
  private let session: URLSession = { let config = URLSessionConfiguration.default; config.urlCache = nil; return URLSession(configuration: config) }()
  /// 留着的一共多少字节
  func size(_ done: @escaping (Int) -> Void) { kept.size(done) }
  func clear(_ done: @escaping () -> Void) { cache.removeAllObjects(); kept.clear(done) }
  /// 抄一份到临时文件里，给系统的通知用；取不到就没有
  func file(_ source: String, _ done: @escaping (URL?) -> Void) {
    let finish = { (url: URL?) in DispatchQueue.main.async { done(url) } }
    let copy = { (data: Data) -> URL? in
      guard let picture = CGImageSourceCreateWithData(data as CFData, nil), let type = CGImageSourceGetType(picture), let end = UTType(type as String)?.preferredFilenameExtension else { return nil }
      let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).\(end)")
      return (try? data.write(to: url)) == nil ? nil : url
    }
    first(of: source.split(separator: "#")[...], copy, finish)
  }

  func cached(_ key: String) -> CGImage? { cache.object(forKey: key as NSString) }
  func load(_ source: String, _ pixels: Int, _ key: String, _ done: @escaping (CGImage?) -> Void) {
    let screen = NSScreen.main?.colorSpace?.cgColorSpace
    let finish = { [cache] (image: CGImage?) in
      let image = image.map { suited($0, screen) }
      if let image { cache.setObject(image, forKey: key as NSString, cost: image.bytesPerRow * image.height) }
      DispatchQueue.main.async { done(image) }
    }
    if key.hasPrefix("blur ") {
      return load(source, pixels, String(key.dropFirst(5))) { [queue] image in queue.async { finish(image.flatMap(blurred)) } }
    }
    if source.hasPrefix("cover:") {
      return queue.async {
        #if DRIVER
        // 模拟网络：每张图快慢不一，到达顺序和请求顺序不同
        if ProcessInfo.processInfo.environment["SLOW_COVERS"] != nil { usleep(UInt32.random(in: 0..<120_000)) }
        #endif
        finish(sampleCover(String(source.dropFirst(6)), pixels))
      }
    }
    first(of: source.split(separator: "#")[...], { thumbnail($0, pixels) }, finish)
  }
  /// 「a#b」是同一张图的两个来处，比如本机存着的和服务器上的：a 取不到，或者取来的不是图，就用 b
  private func first<A>(of sources: ArraySlice<Substring>, _ read: @escaping (Data) -> A?, _ done: @escaping (A?) -> Void) {
    guard let source = sources.first else { return done(nil) }
    let got = { [self] (data: Data?) in if let value = data.flatMap(read) { done(value) } else { first(of: sources.dropFirst(), read, done) } }
    let name = String(source)
    if name.hasPrefix("asset:") { return queue.async { got(Bundle.main.resourceURL.flatMap { try? Data(contentsOf: $0.appendingPathComponent(String(name.dropFirst(6)))) }) } }
    guard let url = URL(string: name) else { return got(nil) }
    if url.isFileURL { return queue.async { got(try? Data(contentsOf: url)) } }
    queue.async { [kept, session] in
      if let data = kept.read(name) { return got(data) }
      DispatchQueue.main.async {
        var request = URLRequest(url: url)
        for (header, value) in Dress.headers(name) { request.setValue(value, forHTTPHeaderField: header) }
        session.dataTask(with: request) { data, answer, _ in
          // 不是图的不留：下次还得再问
          if let data, (answer as? HTTPURLResponse)?.statusCode == 200, CGImageSourceCreateWithData(data as CFData, nil).map({ CGImageSourceGetCount($0) > 0 }) == true { kept.write(name, data) }
          got(data)
        }.resume()
      }
    }
  }
  /// 会动的才给原始数据；只有一帧的不给
  func movie(_ source: String, _ done: @escaping (Data?) -> Void) {
    let finish = { (data: Data?) in DispatchQueue.main.async { done(data) } }
    let moving = { (data: Data) in CGImageSourceCreateWithData(data as CFData, nil).map { CGImageSourceGetCount($0) > 1 } == true ? data : nil }
    #if DRIVER
    if source.hasPrefix("cover:") { return finish(source.hasPrefix("cover:moving") ? sampleMovie() : nil) }
    #endif
    first(of: source.split(separator: "#")[...], moving, finish)
  }
}
private func thumbnail(_ data: Data, _ pixels: Int) -> CGImage? {
  guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
  return CGImageSourceCreateThumbnailAtIndex(source, 0, [
    kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
    kCGImageSourceThumbnailMaxPixelSize: pixels, kCGImageSourceShouldCacheImmediately: true,
  ] as CFDictionary)
}
/// 换成屏幕自己的颜色格式。不换的话，系统会在主线程上、显示的那一刻才换，滚动就卡在这里
private func suited(_ image: CGImage, _ screen: CGColorSpace?) -> CGImage {
  let opaque = [.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo)
  guard let screen, let c = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0, space: screen,
    bitmapInfo: (opaque ? CGImageAlphaInfo.noneSkipFirst : .premultipliedFirst).rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return image }
  c.setBlendMode(.copy)
  c.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
  return c.makeImage() ?? image
}
/// 图已经缩得很小了，糊起来很便宜；放大到整个窗口就是一片柔和的颜色。
private func blurred(_ image: CGImage) -> CGImage? {
  let input = CIImage(cgImage: image)
  return CIContext().createCGImage(input.clampedToExtent().applyingGaussianBlur(sigma: Double(image.width) / 7), from: input.extent)
}
/// 示例封面：同一个名字永远画出同一张图。
private func sampleCover(_ seed: String, _ pixels: Int) -> CGImage? {
  var hash: UInt64 = 5381
  for byte in seed.utf8 { hash = (hash &* 33) ^ UInt64(byte) }
  func next(_ n: UInt64) -> CGFloat { hash = hash &* 6364136223846793005 &+ 1442695040888963407; return CGFloat((hash >> 33) % n) }
  let space = CGColorSpace(name: CGColorSpace.sRGB)!, size = CGFloat(pixels)
  guard let c = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                          bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
  let hue = next(360) / 360
  func color(_ shift: CGFloat, _ s: CGFloat, _ b: CGFloat) -> CGColor {
    NSColor(hue: (hue + shift).truncatingRemainder(dividingBy: 1), saturation: s, brightness: b, alpha: 1).cgColor
  }
  c.drawLinearGradient(CGGradient(colorsSpace: space, colors: [color(0, 0.55, 0.75), color(0.12, 0.7, 0.28)] as CFArray, locations: nil)!,
                       start: .zero, end: CGPoint(x: size, y: size), options: [])
  for _ in 0..<3 {
    let d = size * (0.3 + next(60) / 100)
    c.setFillColor(color(next(30) / 100, 0.5, 0.95).copy(alpha: 0.22)!)
    c.fillEllipse(in: CGRect(x: next(100) / 100 * size - d / 2, y: next(100) / 100 * size - d / 2, width: d, height: d))
  }
  return c.makeImage()
}

#if DRIVER
/// 两帧来回换的动图
private func sampleMovie() -> Data {
  let data = NSMutableData(), out = CGImageDestinationCreateWithData(data, "com.compuserve.gif" as CFString, 2, nil)!
  for seed in ["one", "two"] { CGImageDestinationAddImage(out, sampleCover(seed, 64)!, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.05]] as CFDictionary) }
  CGImageDestinationFinalize(out)
  return data as Data
}
#endif

final class Picture: NSView, Control {
  let flex = Flex()
  private var source = "", fallback = "", size: CGFloat = 13, color = "label", radius: CGFloat = 0, blur = false, animated = false
  private var wanted = ""
  /// 取不到图的那个来源：顶替的图标一直留着，直到换了别的图
  private var missing = ""
  /// 现在真正显示的来源；测试用它确认格子复用后没有串图
  private(set) var shown: String?
  private lazy var symbol: NSImageView = { let v = NSImageView(); addSubview(v); return v }()

  init() { super.init(frame: .zero); wantsLayer = true; layer!.contentsGravity = .resizeAspectFill; layer!.masksToBounds = true }
  required init?(coder: NSCoder) { fatalError() }
  override var isFlipped: Bool { true }
  override func hitTest(_ point: NSPoint) -> NSView? { nil }

  func set(_ key: String, _ value: Any) -> Bool {
    switch key {
    case "source": source = value as? String ?? ""; missing = ""
    case "fallback": fallback = value as? String ?? ""
    case "size": size = number(value)
    case "color": color = value as? String ?? "label"
    case "radius": radius = number(value); layer!.cornerRadius = radius; layer!.cornerCurve = .continuous
    case "blur": blur = value as? Bool ?? false
    case "animated": animated = value as? Bool ?? false
    default: return false
    }
    refresh()
    return true
  }
  func natural(_ maxWidth: CGFloat) -> CGSize { source.hasPrefix("symbol:") ? symbol.intrinsicContentSize : CGSize(width: size, height: size) }
  override func layout() { super.layout(); refresh() }

  private var drawn = ""
  private func refresh() {
    // 图标：本来就要图标，或者没有图片时顶替的
    let icon = source.hasPrefix("symbol:") ? source : (source.isEmpty || source == missing) && !fallback.isEmpty ? "symbol:\(fallback)" : ""
    if icon.isEmpty { if !drawn.isEmpty { symbol.isHidden = true; drawn = "" } } else {
      let look = "\(icon) \(size) \(color) \(accents)"
      if look != drawn {
        drawn = look
        symbol.isHidden = false
        symbol.image = NSImage(systemSymbolName: String(icon.dropFirst(7)), accessibilityDescription: nil)?
          .withSymbolConfiguration(.init(pointSize: size, weight: .medium))
        symbol.contentTintColor = platformColor(color)
      }
      symbol.frame = bounds
    }
    if source.isEmpty || !icon.isEmpty {
      wanted = ""
      show(nil, icon.isEmpty ? nil : icon, plain: source == icon)
      return
    }
    // 尺寸按 64 像素一档取整，窗口缩放时不会反复解码
    let pixels = blur ? 64 : Int((max(bounds.width, bounds.height) * (window?.backingScaleFactor ?? 2) / 64).rounded(.up)) * 64
    guard pixels > 0 else { return }
    let key = "\(blur ? "blur " : "")\(source)@\(pixels)"
    if key == wanted { return }
    wanted = key
    if let image = ImageStore.shared.cached(key) { show(image, source); return play(key, source) }
    if shown != source { show(nil, nil) }
    ImageStore.shared.load(source, pixels, key) { [weak self, source] image in
      // 等图的时候格子可能已经换了别的专辑
      guard let self, self.wanted == key else { return }
      guard let image else { self.missing = source; return self.refresh() }
      self.show(image, source, fading: true)
      self.play(key, source)
    }
  }
  /// 会动的图：先有第一帧，再接着动。换了图、不在窗口里了，就停
  private(set) var frames = 0
  private func play(_ key: String, _ source: String) {
    guard animated else { return }
    frames = 0
    ImageStore.shared.movie(source) { [weak self] data in
      guard let data, let self, self.wanted == key else { return }
      CGAnimateImageDataWithBlock(data as CFData, nil) { [weak self] _, image, stop in
        guard let self, self.wanted == key, self.window != nil else { stop.pointee = true; return }
        self.frames += 1
        self.show(image, source, moving: true)
      }
    }
  }
  private func show(_ image: CGImage?, _ from: String?, plain: Bool = false, fading: Bool = false, moving: Bool = false) {
    if fading { // 等来的图淡进来；本来就有的直接显示
      let fade = CATransition()
      fade.duration = 0.3
      layer!.add(fade, forKey: "fade")
    } else if !moving { layer!.removeAnimation(forKey: "fade") }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    layer!.contents = image
    layer!.backgroundColor = image == nil && !plain ? NSColor.quaternarySystemFill.cgColor : nil
    CATransaction.commit()
    shown = from
  }
}

// MARK: 按钮和滑块

extension NSView {
  /// 绕着中心放大或还原，只在画面上变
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
    case "size": size = number(value)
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
  // 鼠标移上去：次要的颜色变成正常的，再大一点点
  var hoverable: Bool { isEnabled }
  func hover(_ on: Bool) { hovering = on; tint(); zoom(on ? 1.1 : 1) }
  private func tint() { contentTintColor = platformColor(hovering && color == "secondary" ? "label" : color) }
  required init?(coder: NSCoder) { fatalError() }
}

/// 按住一拖就跟着变的东西。测试要知道每个值在窗口里的什么地方
protocol Slides: NSView { func place(of value: Double) -> CGPoint }
final class Slider: NSSlider, Control {
  let flex = Flex()
  private(set) var dragging = false
  init() {
    super.init(frame: .zero)
    controlSize = .mini
    trackFillColor = accentColor
    target = self
    action = #selector(fire)
  }
  func set(_ key: String, _ value: Any) -> Bool {
    switch key {
    case "value": if !dragging { doubleValue = Double(number(value)); paint() }
    case "max": maxValue = Double(number(value)); paint()
    case "look": if value as? String == "bar" { strip() }
    case "label": setAccessibilityLabel(value as? String)
    default: return false
    }
    return true
  }
  /// 拖着的时候随时报告到了哪里，松手才算数。键盘和读屏软件调的，直接算数
  override func mouseDown(with event: NSEvent) {
    guard isEnabled else { return }
    let before = doubleValue
    dragging = true
    paint()
    if track == nil { super.mouseDown(with: event) } else { follow(event) } // 到松手才返回
    dragging = false
    if doubleValue != before { flex.handlers["onChange"]?(doubleValue) }
    flex.handlers["onSlide"]?(NSNull())
    paint()
  }
  /// 自己画的那条没有把手，按在哪里就是哪里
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

  // ---- 没有把手的一条：拖着的时候变粗、变亮 ----
  /// 操作、键盘、读屏软件都还是系统的滑块，只是换个画法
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
    CATransaction.setDisableActions(!changed) // 粗细慢慢变，进度直接到位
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
      values = options.map { $0["value"]! }
      removeAllItems()
      addItems(withTitles: options.map { $0["title"]! })
    case "value": self.value = value as? String ?? ""
    case "label": setAccessibilityLabel(value as? String); return true
    case "enabled": isEnabled = value as? Bool ?? true; return true
    default: return false
    }
    selectItem(at: values.firstIndex(of: self.value) ?? -1)
    return true
  }
  /// 选了哪个由 JS 说了算：它没改，就还显示原来的
  @objc private func fire() {
    let picked = values[indexOfSelectedItem]
    selectItem(at: values.firstIndex(of: value) ?? -1)
    flex.handlers["onChange"]?(picked)
  }
  func natural(_ maxWidth: CGFloat) -> CGSize { intrinsicContentSize }
  required init?(coder: NSCoder) { fatalError() }
}

// MARK: 玻璃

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

// MARK: 画在别处的一块

/// 从窗口顶上落下来的面板、单独的窗口、浮在最前面的小窗口。在控件树里它待在原来的位置，只是画在自己的窗口里。
final class Pane: NSView, Control, Wrapper, NSWindowDelegate {
  final class Panel: NSPanel {
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { (delegate as? Pane)?.asked() }
    override func keyDown(with event: NSEvent) { if event.keyCode == 53 { cancelOperation(nil) } else { super.keyDown(with: event) } }
  }
  /// 现在开着的，后开的在后面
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
    case "kind": kind = value as? String ?? ""
    case "title": title = value as? String ?? ""; panel?.title = title
    default: return content.set(key, value)
    }
    return true
  }
  func natural(_ maxWidth: CGFloat) -> CGSize { .zero }
  private func asked() { flex.handlers["onClose"]?(NSNull()) }
  func windowShouldClose(_ sender: NSWindow) -> Bool { asked(); return false }

  /// 窗口跟着内容变高变矮，上边缘不动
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
    // 弹窗开着也能退出
    panel.preventsApplicationTerminationWhenModal = false
    // 不让系统自己把光标放进第一个输入框：谁要光标，谁写 focus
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
      // 记住用户把它放在哪；只记位置，大小由内容决定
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
    // 从这个窗口里再打开的，先跟着关掉：它们画在别的窗口里，不会自己知道
    for inner in Pane.open where inner.window === panel { inner.hide() }
    self.panel = nil
    Pane.open.removeAll { $0 === self }
    if let owner = panel.sheetParent { owner.endSheet(panel) }
    if kind == "mini", let main = Chrome.window { Chrome.show(main) }
    panel.orderOut(nil)
  }
}

// MARK: 窗口标题栏和工具栏

/// "⌥⌘←" 这样的写法
private func shortcut(_ text: String) -> (String, NSEvent.ModifierFlags) {
  let marks: [Character: NSEvent.ModifierFlags] = ["⌃": .control, "⌥": .option, "⇧": .shift, "⌘": .command]
  let keys = ["Space": " ", "←": NSLeftArrowFunctionKey, "→": NSRightArrowFunctionKey, "↑": NSUpArrowFunctionKey, "↓": NSDownArrowFunctionKey] as [String: Any]
  let flags = text.prefix { marks[$0] != nil }, key = String(text.dropFirst(flags.count))
  return ((keys[key] as? Int).map { String(UnicodeScalar($0)!) } ?? keys[key] as? String ?? key.lowercased(), NSEvent.ModifierFlags(flags.map { marks[$0]! }))
}

private extension NSToolbarItem {
  /// 整个按钮能藏是 macOS 15 才有的；之前的系统只藏里面的控件
  func hide(_ hidden: Bool) { if #available(macOS 15, *) { isHidden = hidden } else { view?.isHidden = hidden } }
}

/// 没人处理的 Esc 会一路传到窗口
final class MainWindow: NSWindow {
  override func cancelOperation(_ sender: Any?) { Chrome.current?.run("escape") }
  override func keyDown(with event: NSEvent) { if event.keyCode == 53 { cancelOperation(nil) } else { super.keyDown(with: event) } }
}

final class Chrome: NSView, Control, NSToolbarDelegate, NSSearchFieldDelegate, NSMenuItemValidation {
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
  /// 菜单按钮，数量随页面变
  private let buttons = NSSegmentedControl(images: [], trackingMode: .momentary, target: nil, action: nil)
  private let buttonsItem = NSToolbarItem(itemIdentifier: .init("actions"))
  var actions: JSValue? { didSet { showActions() } }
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
    let toolbar = NSToolbar(identifier: "main")
    toolbar.delegate = self
    toolbar.displayMode = .iconOnly
    Chrome.window?.toolbar = toolbar
    Chrome.current = self
  }
  required init?(coder: NSCoder) { fatalError() }
  func natural(_ maxWidth: CGFloat) -> CGSize { .zero }
  func set(_ key: String, _ value: Any) -> Bool {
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
  /// 工具栏本身一直在，只藏里面的东西：高度不变，下面的内容就不会跳
  private func tidy() {
    Chrome.window?.titleVisibility = bare ? .hidden : .visible
    for item in Chrome.window?.toolbar?.items ?? [] { item.hide(bare || (item === buttonsItem && facts.isEmpty)) }
  }
  /// 每个按钮的标识和名字
  private(set) var facts: [(id: String, label: String)] = []
  private func showActions() {
    let list = (actions?.toArray() ?? []) as! [[String: Any]]
    facts = list.map { ($0["id"] as! String, $0["label"] as! String) }
    buttons.segmentCount = list.count
    for (i, item) in list.enumerated() {
      buttons.setImage(NSImage(systemSymbolName: item["symbol"] as! String, accessibilityDescription: facts[i].label), forSegment: i)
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
  /// 直接做事的按钮；是菜单就返回 false
  func pressAction(_ id: String) -> Bool {
    guard let i = facts.firstIndex(where: { $0.id == id }), let action = actions?.atIndex(i), action.hasProperty("onPress") else { return false }
    action.invokeMethod("onPress", withArguments: [])
    return true
  }
  /// 在窗口里的位置，给测试看
  var actionsFrame: CGRect { buttons.convert(buttons.bounds, to: nil) }
  @objc private func navigate() { flex.handlers[arrows.selectedSegment == 0 ? "onBack" : "onForward"]?(NSNull()) }
  @objc func command(_ item: NSMenuItem) { run(item.representedObject as! String) }
  func run(_ name: String) {
    // 先让界面把搜索框露出来
    if name == "find" { DispatchQueue.main.async { [search] in search.beginSearchInteraction() } }
    if front.contains(name), let main = Chrome.window { Chrome.show(main) }
    flex.handlers["onCommand"]?(name)
  }
  func controlTextDidChange(_ note: Notification) { flex.handlers["onSearch"]?(search.searchField.stringValue) }

  // ---- 菜单栏 ----
  /// 自己加进去的，走的时候收走
  private var added: [NSMenuItem] = []
  /// 要先叫出主窗口的命令；有弹窗盖着也能用的命令
  private var front: Set<String> = [], through: Set<String> = []
  func validateMenuItem(_ item: NSMenuItem) -> Bool { Pane.sheet == nil || through.contains(item.representedObject as? String ?? "") }
  private func addMenus(_ menus: [[String: Any]]) {
    removeMenus()
    guard let bar = NSApp.mainMenu else { return }
    for (place, menu) in menus.enumerated() {
      let title = menu["title"] as! String, items = menu["items"] as! [Any]
      let existing = bar.items.first { $0.identifier?.rawValue == menu["name"] as? String }
      let holder = existing ?? NSMenuItem(title: title, action: nil, keyEquivalent: "")
      if existing == nil { holder.submenu = NSMenu(title: title); added.append(holder) } else { bar.removeItem(holder) }
      bar.insertItem(holder, at: min(place, bar.numberOfItems))
      for (i, value) in (items + (existing == nil ? [] : ["-"])).enumerated() {
        let item: NSMenuItem
        if let command = value as? [String: Any] {
          item = NSMenuItem(title: command["title"] as! String, action: #selector(command(_:)), keyEquivalent: "")
          item.target = self
          item.representedObject = command["command"]
          if command["front"] as? Bool == true { front.insert(command["command"] as! String) }
          if command["through"] as? Bool == true { through.insert(command["command"] as! String) }
          (item.keyEquivalent, item.keyEquivalentModifierMask) = shortcut(command["key"] as? String ?? "")
        } else { item = .separator() }
        holder.submenu!.insertItem(item, at: i)
        added.append(item)
      }
    }
  }
  private func removeMenus() { for item in added { item.menu?.removeItem(item) }; added = []; front = []; through = [] }
  override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); if window == nil { left() } }
  /// 主界面没有了，也没有新的接上：窗口上不留它的标题和按钮
  private func left() {
    removeMenus()
    guard Chrome.current === self else { return }
    bare = true
    Chrome.window?.title = "Finer"
    Chrome.window?.subtitle = ""
  }

  func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
    [.toggleSidebar, .sidebarTrackingSeparator, .init("arrows"), .flexibleSpace, .init("actions"), .init("search")]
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

// Controls only macOS has, matching src/mac.ts.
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

// MARK: Images

/// Fetched images are kept on this machine. The URL carries the image's version, so a new image has a new URL and there is no need to ask whether one is fresh; those not seen for thirty days are deleted.
private final class Kept {
  private let queue = DispatchQueue(label: "kept images", qos: .utility)
  private let folder: URL = {
    #if DRIVER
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
    // Being seen keeps it for another thirty days; noting that once a day is enough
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

/// Decoding happens in the background, and results are cached by source + pixel size.
final class ImageStore {
  static let shared = ImageStore()
  private let cache = NSCache<NSString, CGImage>()
  private let queue = DispatchQueue(label: "images", qos: .userInitiated, attributes: .concurrent)
  init() { cache.totalCostLimit = 192 << 20 }

  private let kept = Kept()
  /// The copy kept on this machine is enough; the system need not keep another
  private let session: URLSession = { let config = URLSessionConfiguration.default; config.urlCache = nil; return URLSession(configuration: config) }()
  /// Total size of everything kept, in bytes
  func size(_ done: @escaping (Int) -> Void) { kept.size(done) }
  func clear(_ done: @escaping () -> Void) { cache.removeAllObjects(); kept.clear(done) }
  /// Copies it to a temporary file for system notifications; nothing if it cannot be fetched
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
        // Simulated network: every image takes a different time, so they do not arrive in the order requested
        if ProcessInfo.processInfo.environment["SLOW_COVERS"] != nil { usleep(UInt32.random(in: 0..<120_000)) }
        #endif
        finish(sampleCover(String(source.dropFirst(6)), pixels))
      }
    }
    first(of: source.split(separator: "#")[...], { thumbnail($0, pixels) }, finish)
  }
  /// "a#b" is one image with two places to get it, such as the copy on disk and the server: if a cannot be fetched, or is not an image, b is used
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
          // Not an image, so not kept: ask again next time
          if let data, (answer as? HTTPURLResponse)?.statusCode == 200, CGImageSourceCreateWithData(data as CFData, nil).map({ CGImageSourceGetCount($0) > 0 }) == true { kept.write(name, data) }
          got(data)
        }.resume()
      }
    }
  }
  /// Raw data only for images that move; not for those with a single frame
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
/// Converts to the screen's own color format. Otherwise the system converts on the main thread at the moment of display, and scrolling stutters right there
private func suited(_ image: CGImage, _ screen: CGColorSpace?) -> CGImage {
  let opaque = [.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo)
  guard let screen, let c = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0, space: screen,
    bitmapInfo: (opaque ? CGImageAlphaInfo.noneSkipFirst : .premultipliedFirst).rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return image }
  c.setBlendMode(.copy)
  c.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
  return c.makeImage() ?? image
}
/// The image is already scaled down a lot, so blurring is cheap; enlarged to the whole window it is a soft wash of color.
private func blurred(_ image: CGImage) -> CGImage? {
  let input = CIImage(cgImage: image)
  return CIContext().createCGImage(input.clampedToExtent().applyingGaussianBlur(sigma: Double(image.width) / 7), from: input.extent)
}
/// Sample covers: the same name always draws the same picture.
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
/// An animated image that alternates between two frames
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
  /// The source that could not be fetched: the icon in its place stays until another image is set
  private var missing = ""
  /// The source really on display; tests use it to make sure a reused cell does not show the wrong image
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
    // The icon: either one was asked for, or it stands in for a missing image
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
    // Rounded to steps of 64 pixels, so resizing the window does not decode over and over
    let pixels = blur ? 64 : Int((max(bounds.width, bounds.height) * (window?.backingScaleFactor ?? 2) / 64).rounded(.up)) * 64
    guard pixels > 0 else { return }
    let key = "\(blur ? "blur " : "")\(source)@\(pixels)"
    if key == wanted { return }
    wanted = key
    if let image = ImageStore.shared.cached(key) { show(image, source); return play(key, source) }
    if shown != source { show(nil, nil) }
    ImageStore.shared.load(source, pixels, key) { [weak self, source] image in
      // While waiting for the image, the cell may have moved on to another album
      guard let self, self.wanted == key else { return }
      guard let image else { self.missing = source; return self.refresh() }
      self.show(image, source, fading: true)
      self.play(key, source)
    }
  }
  /// An animated image: the first frame comes first, then it starts moving. It stops when the image changes or leaves the window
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
    if fading { // an image that had to be waited for fades in; one already there shows at once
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
    case "kind": kind = value as? String ?? ""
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
  /// Menu buttons; how many depends on the page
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
  /// The toolbar itself always stays and only what is in it is hidden: its height never changes, so the content below does not jump
  private func tidy() {
    Chrome.window?.titleVisibility = bare ? .hidden : .visible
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

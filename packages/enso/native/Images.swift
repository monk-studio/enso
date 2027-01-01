// Images: fetching, keeping, decoding and showing them. Shared by both platforms.

import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#else
import UIKit
import CoreImage
#endif

/// Fetched images are kept on this machine. The URL carries the image's version, so a new image has a new URL and there is no need to ask whether one is fresh; those not seen for thirty days are deleted. So are the ones not seen for longest once all of them together are too large.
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
  /// In bytes. Whole photos from a camera soon add up. Going down further than the limit keeps this from happening again with the next image
  private let most = 1 << 30, enough = 800 << 20
  /// Written since it was last looked at how much there is
  private var fresh = 0
  init() {
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    queue.async { [self] in for (url, seen, _) in all() where seen < Date().addingTimeInterval(-month) { try? FileManager.default.removeItem(at: url) }; trim() }
  }
  private func trim() {
    fresh = 0
    let all = all()
    var total = all.reduce(0) { $0 + $1.2 }
    guard total > most else { return }
    for (url, _, size) in all.sorted(by: { $0.1 < $1.1 }) where total > enough { if (try? FileManager.default.removeItem(at: url)) != nil { total -= size } }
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
  func write(_ source: String, _ data: Data) { queue.async { [self] in try? data.write(to: file(source), options: .atomic); fresh += data.count; if fresh > 100 << 20 { trim() } } }
  func size(_ done: @escaping (Int) -> Void) { queue.async { [self] in let bytes = all().reduce(0) { $0 + $1.2 }; DispatchQueue.main.async { done(bytes) } } }
  func clear(_ done: @escaping () -> Void) { queue.async { [self] in for (url, _, _) in all() { try? FileManager.default.removeItem(at: url) }; DispatchQueue.main.async(execute: done) } }
}

/// Decoding happens in the background, and results are cached by source + pixel size.
final class ImageStore {
  static let shared = ImageStore()
  private let cache = NSCache<NSString, CGImage>()
  private let queue = DispatchQueue(label: "images", qos: .userInitiated, attributes: .concurrent)
  init() {
    #if os(macOS)
    cache.totalCostLimit = 192 << 20
    #else
    cache.totalCostLimit = 96 << 20
    #endif
  }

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
    let screen = screenColors()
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
/// The color format of the screen
func screenColors() -> CGColorSpace? {
  #if os(macOS)
  NSScreen.main?.colorSpace?.cgColorSpace
  #else
  CGColorSpace(name: CGColorSpace.displayP3)
  #endif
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
    PColor(hue: (hue + shift).truncatingRemainder(dividingBy: 1), saturation: s, brightness: b, alpha: 1).cgColor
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

final class Picture: PView, Lettered {
  let flex = Flex()
  private var source = "", fallback = "", size: CGFloat = 13, weight = PFont.Weight.medium, color = "label", radius: CGFloat = 0, blur = false, fit = false, animated = false
  private var wanted = ""
  /// The source that could not be fetched: the icon in its place stays until another image is set
  private var missing = ""
  /// The source really on display; tests use it to make sure a reused cell does not show the wrong image
  private(set) var shown: String?
  #if os(macOS)
  private lazy var symbol: NSImageView = { let v = NSImageView(); addSubview(v); return v }()
  private var paper: CALayer { layer! }
  private var scale: CGFloat { window?.backingScaleFactor ?? 2 }
  init() { super.init(frame: .zero); wantsLayer = true; prepare() }
  override var isFlipped: Bool { true }
  override func hitTest(_ point: NSPoint) -> NSView? { nil }
  override func layout() { super.layout(); refresh() }
  private func symbolImage(_ name: String) -> NSImage? { NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: size, weight: weight)) }
  private func dye(_ color: NSColor) { symbol.contentTintColor = color }
  #else
  private lazy var symbol: UIImageView = { let v = UIImageView(); v.contentMode = .center; addSubview(v); return v }()
  private var paper: CALayer { layer }
  private var scale: CGFloat { traitCollection.displayScale > 0 ? traitCollection.displayScale : 3 }
  init() {
    super.init(frame: .zero)
    isUserInteractionEnabled = false
    prepare()
    registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: Picture, _) in if view.empty { view.paper.backgroundColor = view.blank } }
  }
  override func layoutSubviews() { super.layoutSubviews(); refresh() }
  private func symbolImage(_ name: String) -> UIImage? { UIImage(systemName: name, withConfiguration: UIImage.SymbolConfiguration(pointSize: legible(size), weight: weight.symbolWeight())) }
  private func dye(_ color: UIColor) { symbol.tintColor = color }
  #endif
  required init?(coder: NSCoder) { fatalError() }
  private func prepare() { paper.contentsGravity = .resizeAspectFill; paper.masksToBounds = true }
  /// What shows until there is an image
  private var blank: CGColor {
    #if os(macOS)
    NSColor.quaternarySystemFill.cgColor
    #else
    blankColor.resolvedColor(with: traitCollection).cgColor
    #endif
  }
  private var empty = false

  func set(_ key: String, _ value: Any) -> Bool {
    switch key {
    case "source": source = value as? String ?? ""; missing = ""
    case "fallback": fallback = value as? String ?? ""
    case "size": size = points(value)
    case "weight": weight = textWeight(value)
    case "color": color = value as? String ?? "label"
    case "radius": radius = number(value); paper.cornerRadius = radius; paper.cornerCurve = .continuous
    case "blur": blur = value as? Bool ?? false
    case "fit": fit = value as? Bool ?? false; paper.contentsGravity = fit ? .resizeAspect : .resizeAspectFill
    case "animated": animated = value as? Bool ?? false
    default: return false
    }
    refresh()
    return true
  }
  func natural(_ maxWidth: CGFloat) -> CGSize { source.hasPrefix("symbol:") ? symbol.intrinsicContentSize : CGSize(width: size, height: size) }

  func restyle() { refresh() }
  private var drawn = ""
  private func refresh() {
    // The icon: either one was asked for, or it stands in for a missing image
    let icon = source.hasPrefix("symbol:") ? source : (source.isEmpty || source == missing) && !fallback.isEmpty ? "symbol:\(fallback)" : ""
    if icon.isEmpty { if !drawn.isEmpty { symbol.isHidden = true; drawn = "" } } else {
      let look = "\(icon) \(legible(size)) \(weight.rawValue) \(color) \(accents)"
      if look != drawn {
        drawn = look
        symbol.isHidden = false
        symbol.image = symbolImage(String(icon.dropFirst(7)))
        dye(platformColor(color))
      }
      symbol.frame = bounds
    }
    if source.isEmpty || !icon.isEmpty {
      wanted = ""
      show(nil, icon.isEmpty ? nil : icon, plain: source == icon)
      return
    }
    // Rounded to steps of 64 pixels, so resizing the window does not decode over and over
    let pixels = blur ? 64 : Int((max(bounds.width, bounds.height) * scale / 64).rounded(.up)) * 64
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
      paper.add(fade, forKey: "fade")
    } else if !moving { paper.removeAnimation(forKey: "fade") }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    paper.contents = image
    empty = image == nil && !plain && !fit // how much of its place it will take is not known yet
    paper.backgroundColor = empty ? blank : nil
    CATransaction.commit()
    shown = from
  }
}

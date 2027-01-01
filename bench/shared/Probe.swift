// The same measuring code runs inside every app. It knows nothing about who made the list: it looks for the scroll view on the screen,
// moves it itself, and checks by geometry whether rows cover it. What the probe costs is measured too, and taken off.

import UIKit

final class Probe: NSObject {
  static let row: CGFloat = 64
  private static var running: Probe?

  /// Call as early as possible, on the main thread
  @objc static func start() {
    guard running == nil else { return }
    let probe = Probe()
    running = probe
    probe.watch()
  }

  private let phases = (ProcessInfo.processInfo.environment["BENCH_SPEEDS"] ?? "").split(separator: ",").compactMap { Double($0) }
  private let seconds = Double(ProcessInfo.processInfo.environment["BENCH_SECONDS"] ?? "") ?? 5
  private let idle = Double(ProcessInfo.processInfo.environment["BENCH_IDLE"] ?? "") ?? 2.5
  private var result: [String: Any] = [:], scrolls: [[String: Any]] = []
  private weak var list: UIScrollView?
  private var observer: CFRunLoopObserver?

  // ---- Launch: the system loads the app and what it links to (load), then the app gets to its first full screen of rows (start) ----

  /// When the app got its place on the screen
  private var scene = 0.0
  /// When rows first covered the list, and how long looking at the pixels took while there was nothing to see
  private var covered = 0.0, looked = 0.0

  private func watch() {
    NotificationCenter.default.addObserver(forName: UIScene.willConnectNotification, object: nil, queue: nil) { [unowned self] _ in if scene == 0 { scene = Date().timeIntervalSince1970 } }
    // Core Animation commits at 2,000,000; this looks right after it
    observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, true, .max) { [unowned self] _, _ in
      guard let found = Probe.find(), Probe.covered(found) > 0.999 else { return }
      let now = Date().timeIntervalSince1970
      // A row can be in its place and not show yet
      if covered == 0 { covered = now }
      guard Probe.drawn(found) else { looked += Date().timeIntervalSince1970 - now; return }
      CFRunLoopRemoveObserver(CFRunLoopGetMain(), observer, .commonModes)
      list = found
      let loaded = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "bench_loaded").load(as: Double.self) // see born.c; -2 is RTLD_DEFAULT
      result["load_ms"] = (loaded - Probe.born()) * 1000
      result["start_ms"] = (now - loaded - looked) * 1000
      result["covered_ms"] = (covered - loaded) * 1000
      result["list"] = String(describing: type(of: found))
      result["scene_ms"] = (scene - loaded) * 1000
      if ProcessInfo.processInfo.environment["BENCH_PHOTO"] != nil { // to see that the rows really are there by now
        let photo = UIGraphicsImageRenderer(bounds: found.window!.bounds).pngData { _ in found.window!.drawHierarchy(in: found.window!.bounds, afterScreenUpdates: false) }
        try! photo.write(to: URL(fileURLWithPath: NSHomeDirectory() + "/Documents/ready.png"))
      }
      // Let it finish whatever it puts off until after the first screen
      DispatchQueue.main.asyncAfter(deadline: .now() + idle) { [self] in
        UIApplication.shared.isIdleTimerDisabled = true // an iPhone would turn its screen off
        result["memory_mb"] = Probe.memory().now
        next()
      }
    }
    CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
  }

  private static func find() -> UIScrollView? {
    let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
    var queue: [UIView] = windows.filter { !$0.isHidden }
    while !queue.isEmpty {
      let view = queue.removeFirst()
      if let scroll = view as? UIScrollView, scroll.contentSize.height > 5000, scroll.bounds.height > 400 { return scroll }
      queue += view.subviews
    }
    return nil
  }

  #if os(tvOS)
  /// From the top of one row of tiles to the next, and a tile's own height
  static let step: CGFloat = 280, tile: CGFloat = 240
  /// Every tile between these heights, in the list's own coordinates. Asked of the focus system, as SwiftUI need not have a view for each
  private static func tiles(_ list: UIScrollView, _ from: CGFloat, _ to: CGFloat) -> [CGRect] {
    var found: [CGRect] = []
    func look(_ container: any UIFocusItemContainer, _ depth: Int) {
      let space = container.coordinateSpace
      for item in container.focusItems(in: list.convert(CGRect(x: 0, y: from, width: list.bounds.width, height: to - from), to: space)) {
        let frame = list.convert(item.frame, from: space)
        if item.canBecomeFocused, abs(frame.midX.truncatingRemainder(dividingBy: 1)) < 1.1, frame.width > 400, frame.width < 450 { found.append(frame) }
        else if depth < 8, let inner = item.focusItemContainer { look(inner, depth + 1) }
      }
    }
    look(list, 0)
    return found
  }
  /// Four tiles in each row that shows
  private static func covered(_ list: UIScrollView) -> Double {
    let from = max(0, list.contentOffset.y), to = min(list.contentSize.height, list.contentOffset.y + list.bounds.height)
    let there = Dictionary(grouping: tiles(list, from, to)) { Int(($0.midY / step).rounded(.down)) }.mapValues { Set($0.map { Int($0.midX / 100) }).count }
    let rows = Int((from + tile / 2) / step)...max(0, Int((to - tile / 2) / step))
    return Double(rows.reduce(0) { $0 + min(4, there[$1] ?? 0) }) / Double(rows.count * 4)
  }
  /// The first three rows are colored where their tiles are, on black
  private static func drawn(_ list: UIScrollView) -> Bool {
    let window = list.window!, w = Int(window.bounds.width), h = Int(window.bounds.height)
    var pixels = [UInt8](repeating: 0, count: w * h * 4)
    let context = CGContext(data: &pixels, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.translateBy(x: 0, y: CGFloat(h))
    context.scaleBy(x: 1, y: -1)
    UIGraphicsPushContext(context)
    window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
    UIGraphicsPopContext()
    let some = tiles(list, 0, 3 * step - 1).map { list.convert(CGPoint(x: $0.midX, y: $0.minY + 60), to: nil) }.filter { $0.y > 0 && Int($0.y) < h }
    return some.count >= 12 && some.allSatisfy { at in (0..<3).reduce(0) { $0 + Int(pixels[(Int(at.y) * w + Int(at.x)) * 4 + $1]) } > 60 }
  }
  #else
  /// Whether the first ten rows are really there to see: the colored tile of each, and white next to it
  private static func drawn(_ list: UIScrollView) -> Bool {
    let window = list.window!, w = Int(window.bounds.width), h = Int(window.bounds.height)
    var pixels = [UInt8](repeating: 0, count: w * h * 4)
    let context = CGContext(data: &pixels, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.translateBy(x: 0, y: CGFloat(h))
    context.scaleBy(x: 1, y: -1)
    UIGraphicsPushContext(context)
    window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
    UIGraphicsPopContext()
    return (0..<10).allSatisfy { row in
      let y = Int(list.convert(CGPoint(x: 0, y: CGFloat(row) * Probe.row + 32), to: nil).y)
      let light = { (x: Int) in pixels[(y * w + x) * 4 + 3] < 255 ? -1 : (0..<3).reduce(0) { $0 + Int(pixels[(y * w + x) * 4 + $1]) } }
      return light(8) > 740 && (0..<700).contains(light(21))
    }
  }

  /// How much of what shows of the list has a row on it, 0 to 1
  private static func covered(_ list: UIScrollView) -> Double {
    let from = max(0, list.contentOffset.y), to = min(list.contentSize.height, list.contentOffset.y + list.bounds.height)
    var spans: [(CGFloat, CGFloat)] = []
    func look(_ view: UIView, _ y: CGFloat, _ depth: Int) {
      for child in view.subviews where !child.isHidden && child.alpha > 0.01 {
        let frame = child.frame, top = y + frame.minY
        if abs(frame.height - row) < 1, frame.width > 300 { if top < to, top + frame.height > from { spans.append((max(from, top), min(to, top + frame.height))) } }
        else if depth < 6, frame.height > row { look(child, top, depth + 1) }
      }
    }
    look(list, 0, 0)
    spans.sort { $0.0 < $1.0 }
    var end = from, sum: CGFloat = 0
    for (a, b) in spans where b > end { sum += b - max(a, end); end = b }
    return Double(sum / max(1, to - from))
  }
  #endif

  // ---- Scrolling: so many points a second, one step per frame ----

  private var link: CADisplayLink?
  private var speed = 0.0, started = 0.0, last = 0.0, cpu = 0.0, main = 0.0, own = 0.0, turn = 0.0
  private var works: [Double] = [], gaps: [Double] = [], blanks: [Double] = [], late = 0

  private func next() {
    #if os(tvOS)
    if scrolls.count == phases.count, moves.count < paces.count { return walk() }
    #endif
    guard let list, scrolls.count < phases.count else { return finish() }
    list.setContentOffset(CGPoint(x: 0, y: -list.adjustedContentInset.top), animated: false)
    speed = phases[scrolls.count]
    // As when a finger takes hold of it: some lists stay at the top until then
    list.delegate?.scrollViewWillBeginDragging?(list)
    DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [self] in
      works = []; gaps = []; blanks = []; late = 0; started = 0; own = 0
      link = CADisplayLink(target: self, selector: #selector(step))
      link!.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
      link!.add(to: .main, forMode: .common)
    }
  }

  #if os(tvOS)
  // ---- The focus: down by one row, so many times a second, through the system's own engine as if someone pressed the remote ----

  private let paces = (ProcessInfo.processInfo.environment["BENCH_PACES"] ?? "").split(separator: ",").compactMap { Double($0) }
  private var moves: [[String: Any]] = [], walking = false, asked = 0, first = 0

  private func row() -> Int {
    guard let list, let item = UIFocusSystem.focusSystem(for: list)?.focusedItem, let space = item.parentFocusEnvironment?.focusItemContainer?.coordinateSpace else { return -1 }
    return Int((list.convert(item.frame, from: space).midY / Probe.step).rounded(.down))
  }
  private func down() {
    guard let list, let system = UIFocusSystem.focusSystem(for: list) else { return }
    asked += 1
    _ = unsafeBitCast(dlsym(UnsafeMutableRawPointer(bitPattern: -2), "bench_down"), to: (@convention(c) (UIFocusSystem) -> Bool).self)(system) // see tv/down.m
  }
  private func walk() {
    guard let list else { return finish() }
    list.setContentOffset(CGPoint(x: 0, y: -list.adjustedContentInset.top), animated: false)
    speed = paces[moves.count]
    DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [self] in
      works = []; gaps = []; blanks = []; late = 0; started = 0; own = 0; asked = 0; first = row(); walking = true
      link = CADisplayLink(target: self, selector: #selector(step))
      link!.add(to: .main, forMode: .common)
    }
  }
  #endif

  @objc private func step(_ link: CADisplayLink) {
    guard let list else { return }
    let begin = Probe.clock(CLOCK_THREAD_CPUTIME_ID)
    if started == 0 {
      started = link.timestamp; last = link.timestamp
      cpu = Probe.clock(CLOCK_PROCESS_CPUTIME_ID); main = begin; turn = begin
    } else {
      // What was committed for the frame that has just been shown
      blanks.append(1 - Probe.covered(list))
      works.append(begin - turn)
      let gap = link.timestamp - last, frame = link.targetTimestamp - link.timestamp
      gaps.append(gap)
      late += max(0, Int((gap / frame).rounded()) - 1)
      last = link.timestamp
    }
    let passed = link.timestamp - started
    if passed >= seconds { return done(passed, link) }
    let after = Probe.clock(CLOCK_THREAD_CPUTIME_ID)
    own += after - begin
    turn = after
    #if os(tvOS)
    // What a move costs belongs to the app
    if walking { if speed > 0, passed < seconds - 1, passed * speed >= Double(asked) { down() }; return }
    #endif
    let end = list.contentSize.height - list.bounds.height
    list.contentOffset.y = min(end, -list.adjustedContentInset.top + passed * speed)
  }

  private func done(_ passed: Double, _ link: CADisplayLink) {
    let all = Probe.clock(CLOCK_PROCESS_CPUTIME_ID) - cpu - own, mine = Probe.clock(CLOCK_THREAD_CPUTIME_ID) - main - own
    link.invalidate()
    let sorted = works.sorted(), at = { (p: Double) in (sorted[min(sorted.count - 1, Int(Double(sorted.count) * p))] * 1000) }
    let numbers: [String: Any] = [
      "speed": speed, "frames": works.count, "seconds": passed, "hz": (Double(gaps.count) / gaps.reduce(0, +)).rounded(), "late": late,
      "main_p50_ms": at(0.5), "main_p95_ms": at(0.95), "main_p99_ms": at(0.99), "main_max_ms": sorted.last! * 1000,
      "main_cpu": mine / passed, "cpu": all / passed, "probe_ms": own / Double(works.count) * 1000,
      "blank_mean": blanks.reduce(0, +) / Double(blanks.count), "blank_max": blanks.max()!, "blank_frames": Double(blanks.filter { $0 > 0.001 }.count) / Double(blanks.count),
      "reached": list!.contentOffset.y,
    ]
    #if os(tvOS)
    if walking {
      walking = false
      moves.append(numbers.merging(["asked": asked, "moved": row() - first, "from": first]) { $1 })
      return next()
    }
    #endif
    scrolls.append(numbers)
    next()
  }

  private func finish() {
    let memory = Probe.memory()
    result["memory_after_mb"] = memory.now
    result["memory_peak_mb"] = memory.peak
    result["scrolls"] = scrolls
    #if os(tvOS)
    result["moves"] = moves
    #endif
    // What would make an iPhone slower, or its texts more work
    result["heat"] = ProcessInfo.processInfo.thermalState.rawValue
    result["saving_power"] = ProcessInfo.processInfo.isLowPowerModeEnabled
    if let looked = dlsym(dlopen("/usr/lib/libAccessibility.dylib", RTLD_LAZY), "_AXSApplicationAccessibilityEnabled") {
      result["accessibility"] = unsafeBitCast(looked, to: (@convention(c) () -> UInt8).self)() != 0
    }
    let json = String(decoding: try! JSONSerialization.data(withJSONObject: result, options: .sortedKeys), as: UTF8.self)
    try! json.write(toFile: NSHomeDirectory() + "/Documents/bench.json", atomically: true, encoding: .utf8)
    // From an iPhone, this is how the result gets to the Mac
    if ProcessInfo.processInfo.environment["BENCH_PRINT"] != nil { print("BENCH \(json)"); exit(0) }
  }

  // ---- What the system knows ----

  private static func clock(_ id: clockid_t) -> Double { Double(clock_gettime_nsec_np(id)) / 1e9 }

  private static func born() -> Double {
    var info = kinfo_proc(), size = MemoryLayout<kinfo_proc>.stride, name = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
    sysctl(&name, 4, &info, &size, nil, 0)
    let at = info.kp_proc.p_starttime
    return Double(at.tv_sec) + Double(at.tv_usec) / 1e6
  }

  private static func memory() -> (now: Double, peak: Double) {
    var info = task_vm_info_data_t(), count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    _ = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) } }
    return (Double(info.phys_footprint) / 1048576, Double(info.ledger_phys_footprint_peak) / 1048576)
  }
}

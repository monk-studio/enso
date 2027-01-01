// Unexpected errors as data, Swift's side of src/faults.ts. Everything passes through here: what JS reports, what Swift had to skip,
// exceptions the system raised, and crashes. Each is kept on disk as one file until the server has it, so nothing is lost offline or in a crash.

import CryptoKit
import Foundation
import MachO
#if os(macOS)
import AppKit
#else
import UIKit
#endif

enum Faults {
  private static let queue = DispatchQueue(label: "faults", qos: .utility)
  private static let folder = Disk.shared.folder.appendingPathComponent("faults")
  private static let run = UUID().uuidString.lowercased()
  private static var started = false
  private static var server: URL?
  private static var seen: [String: Int] = [:]

  /// Call it first thing, so nothing goes wrong unseen; the bridge does if the app has not. Without an address, faults are collected but nothing leaves the device
  static func start(server address: URL? = nil) {
    if let address { queue.async { server = address; send(after: 1) } }
    guard !started else { return }
    started = true
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    queue.async {
      // What earlier runs left. This one's own crash file only comes into being when it dies
      let left = files { $0 != "json" }.filter { $0.deletingPathExtension().lastPathComponent != run }
      for file in left { if file.pathExtension == "crash" { pickUp(file) } else { try? FileManager.default.removeItem(at: file) } } // the app died while writing the others
    }
    Crash.watch(folder.appendingPathComponent("\(run).crash").path)
    Crash.describe(context)
    catchExceptions()
    DispatchQueue.main.async { catchExceptions() } // NSApplication puts in a handler of its own when it is created
    #if os(macOS)
    // On the main thread AppKit catches exceptions, prints them and goes on
    if let theirs = class_getInstanceMethod(NSApplication.self, #selector(NSApplication.reportException)),
       let ours = class_getInstanceMethod(NSApplication.self, #selector(NSApplication.reportFault)) { method_exchangeImplementations(theirs, ours) }
    #endif
  }

  // MARK: What it happened in

  /// The same for the whole run; the script is known a little later than the rest, and on iOS from another thread
  private static var context: [String: Any] { lock.withLock { known } }
  private static let lock = NSLock()
  private static var known: [String: Any] = {
    let info = Bundle.main.infoDictionary ?? [:], v = ProcessInfo.processInfo.operatingSystemVersion
    #if os(macOS)
    let name = "macOS", key = "hw.model"
    #else
    let name = platformName, key = "hw.machine"
    #endif
    var size = 0, model = "?"
    sysctlbyname(key, nil, &size, nil, 0)
    var bytes = [CChar](repeating: 0, count: size + 1)
    if sysctlbyname(key, &bytes, &size, nil, 0) == 0 { model = String(cString: bytes) }
    return [
      "version": 1, "run": run,
      "app": ["id": Bundle.main.bundleIdentifier ?? "?", "version": info["CFBundleShortVersionString"] as? String ?? "0",
              "build": info["CFBundleVersion"] as? String ?? "0", "binary": Binary.uuid],
      "system": ["name": name, "version": "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)", "model": model],
    ]
  }()
  /// Which script is running, so its stack can be matched to the right source map
  static func running(_ script: Data) {
    let hash = SHA256.hash(data: script).prefix(6).map { String(format: "%02x", $0) }.joined()
    lock.withLock {
      var app = known["app"] as? [String: Any] ?? [:]
      app["script"] = hash
      known["app"] = app
    }
    Crash.describe(context)
  }

  // MARK: Collecting

  /// From JS: a Fault as JSON, already counted there
  static func report(_ json: String) {
    guard let fault = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] else { return }
    record(fault, at: Date(), in: context)
  }
  /// JS threw before it could report for itself: most likely the script does not even load
  static func report(_ kind: String, js name: String, _ message: String, line: Int, column: Int) {
    count(["from": "js", "kind": kind, "name": name, "message": scrub(message), "stack": [["file": "app.js", "line": line, "column": column]]])
  }
  /// Something here does not make sense, and was skipped. Say what kind of thing it was, never what was in it: that may be the user's
  static func note(_ name: String, _ message: String, on control: Control? = nil, _ property: String? = nil) {
    var fault: [String: Any] = ["from": "native", "kind": "bridge", "name": name, "message": message, "stack": []]
    if let control {
      var place = ["control": control.flex.type]
      place["id"] = control.flex.id.map { scrub($0) }
      place["property"] = property
      fault["where"] = place
    }
    count(fault)
  }
  fileprivate static func note(_ exception: NSException) { if !dying { count(described(exception, "exception")) } }
  private static var before: (@convention(c) (NSException) -> Void)?, dying = false
  private static func catchExceptions() {
    let ours: @convention(c) (NSException) -> Void = { Faults.died(of: $0) }, now = NSGetUncaughtExceptionHandler()
    if now.map({ unsafeBitCast($0, to: UInt.self) }) == unsafeBitCast(ours, to: UInt.self) { return }
    before = now
    NSSetUncaughtExceptionHandler(ours)
  }
  /// Nobody caught it, so the app ends here
  private static func died(of exception: NSException) {
    dying = true
    record(described(exception, "crash"), at: Date(), in: context)
    queue.sync {}
    Crash.ignore() // the abort that follows is the same fault
    before?(exception)
  }

  /// The same rule as in src/faults.ts: at 1, 10, 100 and so on, and no more than 50 different ones
  private static func count(_ fault: [String: Any]) {
    let place = fault["where"] as? [String: String] ?? [:], at = Date(), now = context
    let same = [fault["kind"], fault["name"], fault["message"], place["control"], place["property"]].map { $0 as? String ?? "" }.joined(separator: "|")
    queue.async {
      let times = (seen[same] ?? 0) + 1
      if times == 1 && seen.count >= 50 { return }
      seen[same] = times
      var tens = 1
      while tens < times { tens *= 10 }
      guard tens == times else { return }
      print("\(fault["kind"]!) fault: \(fault["name"]!): \(fault["message"]!)\(place.isEmpty ? "" : " (\(place["control"] ?? "")\(place["id"].map { "#\($0)" } ?? "")\(place["property"].map { ".\($0)" } ?? ""))")")
      record(fault.merging(["count": times]) { $1 }, at: at, in: now)
    }
  }

  private static func record(_ fault: [String: Any], at: Date, in context: [String: Any]) {
    let ms = Int(at.timeIntervalSince1970 * 1000), id = UUID().uuidString.lowercased()
    let report = ["count": 1].merging(fault) { $1 }.merging(context) { $1 }.merging(["id": id, "at": ms]) { $1 }
    queue.async {
      // Offline for months, or an address nobody answers at: the oldest say the most, so they stay
      guard files("json").count < 200, JSONSerialization.isValidJSONObject(report), let data = try? JSONSerialization.data(withJSONObject: report) else { return }
      try? data.write(to: folder.appendingPathComponent("\(ms)-\(id).json"), options: .atomic)
      send(after: 1)
    }
  }
  private static func files(_ type: String) -> [URL] { files { $0 == type } }
  private static func files(where fits: (String) -> Bool) -> [URL] {
    ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
      .filter { fits($0.pathExtension) }.sorted { $0.lastPathComponent < $1.lastPathComponent }
  }

  /// Turns what a dying run left behind into a report. That run may have been another version, so its own context counts, not this one's
  private static func pickUp(_ file: URL) {
    defer { try? FileManager.default.removeItem(at: file) }
    guard let text = try? String(contentsOf: file, encoding: .utf8) else { return }
    let parts = text.split(separator: "\n", maxSplits: 2, omittingEmptySubsequences: false)
    guard parts.count == 3, let left = (try? JSONSerialization.jsonObject(with: Data(parts[0].utf8))) as? [String: Any],
          let context = left["context"] as? [String: Any], let number = Int32(parts[1]) else { return }
    let (name, message) = Crash.names[number] ?? ("signal \(number)", "")
    let at = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? Date()
    let stack = parts[2].split(separator: "\n").compactMap { frame($0, base: UInt64(left["base"] as? String ?? "", radix: 16) ?? 0) }
    record(["from": "native", "kind": "crash", "name": name, "message": message, "stack": stack], at: at, in: context)
  }

  private static func described(_ exception: NSException, _ kind: String) -> [String: Any] {
    ["from": "native", "kind": kind, "name": exception.name.rawValue, "message": scrub(exception.reason ?? ""),
     "stack": exception.callStackSymbols.prefix(30).compactMap { frame($0[...], base: Binary.base) }]
  }
  /// "3   Finer   0x0000000104a2c3d4 symbol + 123". For the app's own code, where in the binary that is: that and the uuid are what `atos` needs
  private static func frame(_ line: Substring, base: UInt64) -> [String: Any]? {
    guard let m = line.wholeMatch(of: #/\d+\s+(.+?)\s+0x([0-9a-f]+)\s+(.+?)(?: \+ \d+)?/#), let address = UInt64(m.2, radix: 16) else { return nil }
    var out: [String: Any] = ["file": String(m.1), "name": String(m.3.prefix(300))]
    if String(m.1) == Binary.name, address >= base { out["offset"] = Int(address - base) }
    return out
  }

  /// Addresses, names in paths and long identifiers say who somebody is, not what went wrong. The same list as in src/faults.ts
  static func scrub(_ text: String) -> String {
    var out = String(text.prefix(2000))
    for (what, instead) in [
      (#"\b[a-zA-Z][a-zA-Z0-9+.-]*://[^\s"'`<>)\]]+"#, "<url>"), (#"[^\s"'`<>@]+@[^\s"'`<>@]+\.[a-zA-Z]{2,}"#, "<email>"),
      (#"\b\d{1,3}(?:\.\d{1,3}){3}(?::\d+)?\b"#, "<ip>"), (#"/(Users|home)/[^/\s"'`]+"#, "/$1/<user>"), (#"\b(?=[\w-]*\d)[\w-]{16,}"#, "<id>"),
    ] { out = out.replacingOccurrences(of: what, with: instead, options: .regularExpression) }
    return out.count > 500 ? out.prefix(500) + "…" : out
  }

  // MARK: Sending

  private static let web: URLSession = {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.timeoutIntervalForRequest = 20
    return URLSession(configuration: configuration)
  }()
  private static var due: DispatchWorkItem?, sending = false, pause = 0.0

  /// Several at once usually have one cause, so it waits a moment and sends them together
  private static func send(after seconds: Double) {
    guard server != nil, !sending, pause == 0 || seconds >= pause else { return }
    due?.cancel()
    due = DispatchWorkItem { send() }
    queue.asyncAfter(deadline: .now() + seconds, execute: due!)
  }
  private static func send() {
    let batch = files("json").prefix(20)
    guard let server, !batch.isEmpty else { return }
    let reports = batch.compactMap { (try? Data(contentsOf: $0)).flatMap { try? JSONSerialization.jsonObject(with: $0) } }
    var request = URLRequest(url: server.appendingPathComponent("v1/faults"))
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = try? JSONSerialization.data(withJSONObject: ["reports": reports])
    sending = true
    web.dataTask(with: request) { _, response, _ in
      queue.async {
        sending = false
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        // Not understood is as final as accepted: sending the same again gets the same answer. Anything else may be better later
        if (200..<300).contains(status) || status == 400 || status == 413 {
          batch.forEach { try? FileManager.default.removeItem(at: $0) }
          pause = 0
          send(after: 0)
        } else {
          pause = min(max(pause * 2, 60), 3600)
          send(after: pause)
        }
      }
    }.resume()
  }
}

#if os(macOS)
extension NSApplication {
  /// Swapped with reportException, so inside it this name means the original
  @objc fileprivate func reportFault(_ exception: NSException) { Faults.note(exception); reportFault(exception) }
}
#endif

/// The app's own executable
private enum Binary {
  static let name = Bundle.main.executableURL?.lastPathComponent ?? ""
  static let base = UInt64(UInt(bitPattern: _dyld_get_image_header(0)))
  static let uuid: String = {
    guard let header = _dyld_get_image_header(0) else { return "?" }
    var at = UnsafeRawPointer(header) + MemoryLayout<mach_header_64>.size
    for _ in 0..<header.pointee.ncmds {
      let command = at.loadUnaligned(as: load_command.self)
      if command.cmd == LC_UUID { return UUID(uuid: at.loadUnaligned(as: uuid_command.self).uuid).uuidString.lowercased() }
      at += Int(command.cmdsize)
    }
    return "?"
  }()
}

// MARK: Crashes

// What the signal handler works with. It may run while memory is in any state, so everything is allocated and filled in beforehand,
// and it only calls functions that take no memory of their own
private var crashPath: UnsafeMutablePointer<CChar>?
private var crashContext: UnsafeMutablePointer<UInt8>?
private var crashContextLength = 0
private var crashFrames: UnsafeMutablePointer<UnsafeMutableRawPointer?>?
private var crashBefore: UnsafeMutablePointer<sigaction>?

private func onCrash(_ signal: Int32, _ info: UnsafeMutablePointer<siginfo_t>?, _ state: UnsafeMutableRawPointer?) {
  if let path = crashPath, let context = crashContext, let frames = crashFrames {
    crashPath = nil // one crash, one report, even if two threads die together
    let file = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0o600)
    write(file, context, crashContextLength)
    var number = (UInt8(48 + signal / 10), UInt8(48 + signal % 10), UInt8(10))
    write(file, &number, 3)
    var count: Int32 = 0
    if let state {
      let cpu = state.assumingMemoryBound(to: ucontext_t.self).pointee.uc_mcontext.pointee.__ss
      #if arch(arm64)
      let pc = cpu.__pc, fp = cpu.__fp
      #else
      let pc = cpu.__rip, fp = cpu.__rbp
      #endif
      frames[0] = UnsafeMutableRawPointer(bitPattern: UInt(pc))
      count = 1
      // By hand: backtrace_from_fp finds nothing when called from the handler's own stack. Each frame holds where the one before it is, and the address to return to
      let top = UInt(bitPattern: pthread_get_stackaddr_np(pthread_self())), bottom = top - UInt(pthread_get_stacksize_np(pthread_self()))
      var frame = UInt(fp)
      while count < 30, frame >= bottom, frame <= top - 16, frame % 8 == 0, let at = UnsafePointer<UInt>(bitPattern: frame), at[1] != 0 {
        frames[Int(count)] = UnsafeMutableRawPointer(bitPattern: at[1] & 0x7fff_ffff_ffff) // without the signature some system code puts in the upper bits
        count += 1
        if at[0] <= frame { break }
        frame = at[0]
      }
    }
    backtrace_symbols_fd(frames, count, file)
    close(file)
  }
  // Back to how it was before: on return the same instruction fails again, and the system makes its own crash report as usual
  if let crashBefore { sigaction(signal, crashBefore + Int(signal), nil) }
}

private enum Crash {
  static let names: [Int32: (String, String)] = [
    SIGTRAP: ("SIGTRAP", "a check in Swift failed: a missing value, an index out of range, an overflow, or fatalError"),
    SIGILL: ("SIGILL", "illegal instruction"), SIGABRT: ("SIGABRT", "a wrong cast in Swift, or a library that gave up"), SIGFPE: ("SIGFPE", "arithmetic error"),
    SIGSEGV: ("SIGSEGV", "memory that is not there, or no stack left"), SIGBUS: ("SIGBUS", "memory that is not there"),
  ]
  static func watch(_ path: String) {
    crashPath = strdup(path)
    crashFrames = .allocate(capacity: 30)
    crashFrames!.initialize(repeating: nil, count: 30)
    crashBefore = .allocate(capacity: 32)
    crashBefore!.initialize(repeating: sigaction(), count: 32)
    _ = backtrace(crashFrames!, 30) // the first call loads what it needs, which is too late inside the handler
    // If the main thread ran out of stack, the handler needs some of its own
    var spare = stack_t(ss_sp: .allocate(byteCount: 1 << 16, alignment: 16), ss_size: 1 << 16, ss_flags: 0)
    #if os(tvOS) // does not allow it: running out of stack goes unreported there
    _ = spare
    #else
    sigaltstack(&spare, nil)
    #endif
    for signal in names.keys {
      var action = sigaction()
      action.__sigaction_u.__sa_sigaction = onCrash
      action.sa_flags = SA_SIGINFO | SA_ONSTACK
      sigaction(signal, &action, crashBefore! + Int(signal))
    }
  }
  /// The first line of the crash file. The old one is not freed: the handler may be reading it right now
  static func describe(_ context: [String: Any]) {
    guard var line = try? JSONSerialization.data(withJSONObject: ["context": context, "base": String(Binary.base, radix: 16)]) else { return }
    line.append(10)
    let bytes = UnsafeMutablePointer<UInt8>.allocate(capacity: line.count)
    line.copyBytes(to: bytes, count: line.count)
    crashContextLength = 0
    crashContext = bytes
    crashContextLength = line.count
  }
  static func ignore() { crashPath = nil }
}

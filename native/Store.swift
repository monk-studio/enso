// Native database, files and network state, matching Database, Files and Network in src/system.ts.

import Foundation
import Network
import SQLite3

/// One SQLite file and one background queue per name, opened on first use. Names are layered with /, so deleting and measuring also work on an upper layer.
final class Databases {
  static let shared = Databases()
  private let folder = Disk.shared.folder.appendingPathComponent("databases")
  private var open: [String: Connection] = [:]

  /// Without the extension
  private func place(_ name: String) -> URL {
    name.split(separator: "/").reduce(folder) { $0.appendingPathComponent($1.addingPercentEncoding(withAllowedCharacters: .alphanumerics)!) }
  }
  private func file(_ name: String) -> URL { URL(fileURLWithPath: place(name).path + ".sqlite") }
  private func connection(_ name: String) -> Connection {
    if let known = open[name] { return known }
    let made = Connection(file(name))
    open[name] = made
    return made
  }
  /// work: [{sql, args?, each?}]. done runs on the main thread and gets JSON: one set of rows per statement
  func run(_ name: String, _ work: String, _ done: @escaping (String?, String) -> Void) {
    let connection = connection(name)
    connection.queue.async {
      do {
        let rows = try connection.run(JSONSerialization.jsonObject(with: Data(work.utf8)) as! [[String: Any]])
        let text = String(decoding: try JSONSerialization.data(withJSONObject: rows), as: UTF8.self)
        DispatchQueue.main.async { done(text, "") }
      } catch {
        DispatchQueue.main.async { done(nil, "\(error)") }
      }
    }
  }
  func drop(_ name: String, _ done: @escaping () -> Void) {
    let all = DispatchGroup(), folder = place(name)
    _ = connection(name)
    for (known, connection) in open where known == name || known.hasPrefix(name + "/") {
      open[known] = nil
      connection.queue.async(group: all) { connection.remove() }
    }
    all.notify(queue: .global(qos: .utility)) {
      try? FileManager.default.removeItem(at: folder)
      DispatchQueue.main.async(execute: done)
    }
  }
  func size(_ name: String, _ done: @escaping (Int) -> Void) {
    let file = file(name), folder = place(name)
    DispatchQueue.global(qos: .utility).async {
      let bytes = Connection.parts(file).reduce(bytesUnder(folder)) { $0 + bytesOf($1) }
      DispatchQueue.main.async { done(bytes) }
    }
  }
  func flush() { for connection in open.values { connection.queue.sync {} } }

  struct Failure: Error, CustomStringConvertible { let description: String }

  /// Everything except queue and init is used only on its own queue
  private final class Connection {
    let queue = DispatchQueue(label: "database", qos: .userInitiated)
    private let file: URL
    private var handle: OpaquePointer?
    /// The same statement is not compiled again each time
    private var ready: [String: OpaquePointer] = [:]
    init(_ file: URL) { self.file = file }

    static func parts(_ file: URL) -> [URL] { ["", "-wal", "-shm"].map { URL(fileURLWithPath: file.path + $0) } }
    private func failure() -> Failure { Failure(description: handle.map { String(cString: sqlite3_errmsg($0)) } ?? "not open") }
    private func plain(_ sql: String) throws { if sqlite3_exec(handle, sql, nil, nil, nil) != SQLITE_OK { throw failure() } }
    private func opened() throws {
      guard handle == nil else { return }
      let folder = file.deletingLastPathComponent()
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      keepOutOfBackups(folder)
      guard sqlite3_open_v2(file.path, &handle, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else {
        let why = failure()
        close()
        throw why
      }
      sqlite3_busy_timeout(handle, 5000)
      try plain("PRAGMA journal_mode = WAL; PRAGMA synchronous = NORMAL; PRAGMA foreign_keys = ON")
    }
    private func close() {
      ready.values.forEach { sqlite3_finalize($0) }
      ready = [:]
      sqlite3_close_v2(handle)
      handle = nil
    }
    func remove() {
      close()
      for part in Self.parts(file) { try? FileManager.default.removeItem(at: part) }
    }

    func run(_ work: [[String: Any]]) throws -> [[[Any]]] {
      try opened()
      try plain("BEGIN IMMEDIATE")
      do {
        let out = try work.map { item in
          let statement = try prepare(item["sql"] as! String)
          defer { sqlite3_reset(statement); sqlite3_clear_bindings(statement) }
          return try (item["each"] as? [[Any]] ?? [item["args"] as? [Any] ?? []]).flatMap { try rows(statement, $0) }
        }
        try plain("COMMIT")
        return out
      } catch {
        try? plain("ROLLBACK")
        throw error
      }
    }
    private func prepare(_ sql: String) throws -> OpaquePointer {
      if let known = ready[sql] { return known }
      var made: OpaquePointer?
      guard sqlite3_prepare_v2(handle, sql, -1, &made, nil) == SQLITE_OK, let made else { throw failure() }
      if ready.count > 100 { ready.values.forEach { sqlite3_finalize($0) }; ready = [:] }
      ready[sql] = made
      return made
    }
    private func rows(_ statement: OpaquePointer, _ args: [Any]) throws -> [[Any]] {
      let copied = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
      sqlite3_reset(statement)
      for (i, value) in args.enumerated() {
        let at = Int32(i + 1), result: Int32
        switch value {
        case let text as String: result = sqlite3_bind_text(statement, at, text, -1, copied)
        case let number as NSNumber: result = CFNumberIsFloatType(number) ? sqlite3_bind_double(statement, at, number.doubleValue) : sqlite3_bind_int64(statement, at, number.int64Value)
        default: result = sqlite3_bind_null(statement, at)
        }
        if result != SQLITE_OK { throw failure() }
      }
      var out: [[Any]] = []
      while true {
        switch sqlite3_step(statement) {
        case SQLITE_DONE: return out
        case SQLITE_ROW:
          out.append((0..<sqlite3_column_count(statement)).map { column in
            switch sqlite3_column_type(statement, column) {
            case SQLITE_NULL: return NSNull()
            case SQLITE_INTEGER: return Int(sqlite3_column_int64(statement, column))
            case SQLITE_FLOAT: return sqlite3_column_double(statement, column)
            default: return sqlite3_column_text(statement, column).map { String(cString: $0) } ?? ""
            }
          })
        default: throw failure()
        }
      }
    }
  }
}

private func bytesOf(_ url: URL) -> Int { (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0 }
/// A file, or a whole folder
private func bytesUnder(_ root: URL) -> Int {
  var bytes = bytesOf(root)
  let inside = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.fileSizeKey])
  while let file = inside?.nextObject() as? URL { bytes += bytesOf(file) }
  return bytes
}
/// All of it can be fetched again, so it need not take up space in backups
private func keepOutOfBackups(_ folder: URL) {
  var folder = folder, values = URLResourceValues()
  values.isExcludedFromBackup = true
  try? folder.setResourceValues(values)
}

/// A folder that belongs to the app. Downloads are written off to the side and put in place only once complete.
final class Files {
  static let shared = Files()
  private let folder = Disk.shared.folder.appendingPathComponent("files")
  private let queue = DispatchQueue(label: "files", qos: .utility)
  private let session: URLSession = {
    let config = URLSessionConfiguration.ephemeral
    config.urlCache = nil
    config.httpShouldSetCookies = false
    return URLSession(configuration: config)
  }()
  private var jobs: [Int: URLSessionDownloadTask] = [:]
  private var last = 0

  init() {
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    keepOutOfBackups(folder)
  }
  func url(_ path: String) -> URL { path.split(separator: "/").reduce(folder) { $0.appendingPathComponent(String($1)) } }

  /// done(status, size in bytes, type); no answer is done(0, 0, reason). Always on the main thread
  func fetch(_ urls: [String], _ headers: [String: String], _ to: String, _ done: @escaping (Int, Int, String) -> Void) -> Int {
    last += 1
    let id = last, part = FileManager.default.temporaryDirectory.appendingPathComponent("part-\(UUID().uuidString)"), target = url(to)
    func end(_ status: Int, _ bytes: Int, _ type: String) { // main thread
      guard jobs.removeValue(forKey: id) != nil else { return } // cancelled: say nothing more
      done(status, bytes, type)
    }
    func step(_ i: Int, _ type: String) { // main thread
      guard let url = URL(string: urls[i]) else { return end(0, 0, "bad address") }
      var request = URLRequest(url: url)
      for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
      let task = session.downloadTask(with: request) { temp, response, error in
        var answer: (Int, Int, String)?
        if let temp, let response = response as? HTTPURLResponse {
          let kind = i == 0 ? response.value(forHTTPHeaderField: "Content-Type") ?? "" : type
          do {
            if !(200..<300).contains(response.statusCode) { answer = (response.statusCode, 0, kind) } else {
              if i == 0 { try FileManager.default.moveItem(at: temp, to: part) } else { try append(temp, to: part) }
              if i + 1 < urls.count {
                return DispatchQueue.main.async { [self] in if jobs[id] == nil { try? FileManager.default.removeItem(at: part) } else { step(i + 1, kind) } }
              }
              let bytes = bytesOf(part)
              return DispatchQueue.main.async { [self] in
                guard jobs[id] != nil else { try? FileManager.default.removeItem(at: part); return }
                put(part, target)
                end(response.statusCode, bytes, kind)
              }
            }
          } catch { answer = (0, 0, "\(error)") }
        }
        try? FileManager.default.removeItem(at: part)
        let (status, bytes, text) = answer ?? (0, 0, (error as NSError?).map { "\($0.domain) \($0.code)" } ?? "no answer")
        DispatchQueue.main.async { end(status, bytes, text) }
      }
      jobs[id] = task
      task.resume()
    }
    if urls.isEmpty || URL(string: urls[0]) == nil {
      DispatchQueue.main.async { done(0, 0, "bad address") }
    } else { step(0, "") }
    return id
  }
  func cancel(_ id: Int) { jobs.removeValue(forKey: id)?.cancel() }

  private func put(_ from: URL, _ to: URL) {
    try? FileManager.default.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
    try? FileManager.default.removeItem(at: to)
    do { try FileManager.default.moveItem(at: from, to: to) } catch { print("could not put the file in place: \(error)") }
  }
  private func later(_ work: @escaping () -> Void, _ done: @escaping () -> Void) { queue.async { work(); DispatchQueue.main.async(execute: done) } }
  func move(_ from: String, _ to: String, _ done: @escaping () -> Void) { later({ [self] in put(url(from), url(to)) }, done) }
  func remove(_ path: String, _ done: @escaping () -> Void) { later({ [self] in try? FileManager.default.removeItem(at: url(path)) }, done) }
  func size(_ path: String, _ done: @escaping (Int) -> Void) {
    var bytes = 0
    later({ [self] in bytes = bytesUnder(url(path)) }, { done(bytes) })
  }
}
private func append(_ more: URL, to file: URL) throws {
  let out = try FileHandle(forWritingTo: file)
  defer { try? out.close() }
  try out.seekToEnd()
  try out.write(contentsOf: Data(contentsOf: more, options: .alwaysMapped))
}

/// Whether the network is up, and which path it uses.
final class NetworkWatch {
  private let monitor = NWPathMonitor()
  private var last: (Bool, String)?
  var heard: ((Bool, String) -> Void)? { didSet { if let last { heard?(last.0, last.1) } } }

  init() {
    monitor.pathUpdateHandler = { [weak self] path in
      let via = [(NWInterface.InterfaceType.wifi, "wifi"), (.cellular, "cellular"), (.wiredEthernet, "wired")].filter { path.usesInterfaceType($0.0) }.map(\.1).joined(separator: "+")
      DispatchQueue.main.async { self?.tell(path.status == .satisfied, via) }
    }
    monitor.start(queue: .global(qos: .utility))
    #if DRIVER
    Self.current = self
    #endif
  }
  private func tell(_ on: Bool, _ via: String) {
    #if DRIVER
    if pretending { return }
    #endif
    if let last, last == (on, via) { return }
    last = (on, via)
    heard?(on, via)
  }
  #if DRIVER
  /// Tests pretend to pull the cable or switch networks
  static weak var current: NetworkWatch?
  private var pretending = false
  func pretend(_ on: Bool, _ via: String) { pretending = false; tell(on, via); pretending = true }
  #endif
}

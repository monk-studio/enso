// 系统能力的原生实现，对应 src/system.ts：网络、存盘、钥匙串。

import Foundation
import JavaScriptCore
import UserNotifications
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// 每个键一个文件，在后台按顺序写；没写完时读到的也是最新的。
final class Disk {
  static let shared = Disk()
  let folder: URL
  private let queue = DispatchQueue(label: "disk", qos: .utility)
  private var recent: [String: String?] = [:]

  init() {
    #if DRIVER || SELFTEST
    // 测试之间互不相干，也碰不到正式版的数据
    folder = ProcessInfo.processInfo.environment["STORE"].map { URL(fileURLWithPath: $0) }
      ?? FileManager.default.temporaryDirectory.appendingPathComponent("enso-\(UUID().uuidString)")
    #else
    folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent(Bundle.main.bundleIdentifier!)
    #endif
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  }
  private func file(_ key: String) -> URL { folder.appendingPathComponent(key.addingPercentEncoding(withAllowedCharacters: .alphanumerics)!) }
  func load(_ key: String) -> String? {
    if let value = recent[key] { return value }
    return try? String(contentsOf: file(key), encoding: .utf8)
  }
  func save(_ key: String, _ value: String?) {
    recent[key] = .some(value)
    let url = file(key)
    queue.async {
      do {
        if let value { try value.write(to: url, atomically: true, encoding: .utf8) } else { try? FileManager.default.removeItem(at: url) }
      } catch { print("存盘失败 \(key): \(error)") }
    }
  }
  func flush() { queue.sync {} }
}

enum Vault {
  #if DRIVER
  // 测试要重开 App 时（给了 STORE）才落盘，里面只会是测试服务器的令牌；其余时候只留在内存里
  private static let keep = ProcessInfo.processInfo.environment["STORE"] != nil
  private static var memory: [String: String] = [:]
  static func load(_ key: String) -> String? { keep ? Disk.shared.load("secret \(key)") : memory[key] }
  static func save(_ key: String, _ value: String?) { if keep { Disk.shared.save("secret \(key)", value) } else { memory[key] = value } }
  #else
  private static func query(_ key: String) -> [CFString: Any] {
    [kSecClass: kSecClassGenericPassword, kSecAttrService: Bundle.main.bundleIdentifier!, kSecAttrAccount: key]
  }
  static func load(_ key: String) -> String? {
    var out: CFTypeRef?
    let status = SecItemCopyMatching(query(key).merging([kSecReturnData: true]) { a, _ in a } as CFDictionary, &out)
    if status != errSecSuccess, status != errSecItemNotFound { print("读不到钥匙串：\(status)") }
    return (out as? Data).map { String(decoding: $0, as: UTF8.self) }
  }
  static func save(_ key: String, _ value: String?) {
    SecItemDelete(query(key) as CFDictionary)
    guard let value else { return }
    let status = SecItemAdd(query(key).merging([kSecValueData: Data(value.utf8), kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]) { a, _ in a } as CFDictionary, nil)
    if status != errSecSuccess { print("写不进钥匙串：\(status)") }
  }
  #endif
}

/// 用户的语言，和这种语言里每句话怎么说。挑哪种语言由系统定：每种语言一个 lproj 文件夹，里面一份 words.json
enum Words {
  static let language = Bundle.main.preferredLocalizations.first ?? "en"
  static let file = Bundle.main.url(forResource: "words", withExtension: "json").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "{}"
  private static let all = (try? JSONSerialization.jsonObject(with: Data(file.utf8))) as? [String: String] ?? [:]
  /// 句子里的 %@ 换成 part
  static func say(_ english: String, _ part: String = "") -> String { (all[english] ?? english).replacingOccurrences(of: "%@", with: part) }
}

/// 剪贴板和别的 App。测试的时候只记下来，不碰用户的
enum Outside {
  #if DRIVER
  static var copied: String?
  static var opened: [String] = []
  static func copy(_ text: String) { copied = text }
  static func open(_ url: URL) { opened.append(url.absoluteString) }
  #elseif os(macOS)
  static func copy(_ text: String) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string) }
  static func open(_ url: URL) { NSWorkspace.shared.open(url) }
  #else
  static func copy(_ text: String) { UIPasteboard.general.string = text }
  static func open(_ url: URL) { UIApplication.shared.open(url) }
  #endif
}

/// 通知。测试的时候只记下来：不问用户，也不真的弹
final class Notes: NSObject, UNUserNotificationCenterDelegate {
  static let shared = Notes()
  #if DRIVER
  private(set) var sent: [[String: Any]] = []
  private let allows = ProcessInfo.processInfo.environment["NOTES"] != "denied"
  func allowed(_ done: @escaping (Bool) -> Void) { DispatchQueue.main.async { [allows] in done(allows) } }
  private func send(_ title: String, _ subtitle: String, _ cover: URL?) {
    sent.append(["title": title, "subtitle": subtitle, "cover": cover.flatMap { try? Data(contentsOf: $0).count } ?? 0])
    if let cover { try? FileManager.default.removeItem(at: cover) }
  }
  #else
  func allowed(_ done: @escaping (Bool) -> Void) {
    UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) { yes, _ in DispatchQueue.main.async { done(yes) } }
  }
  private func send(_ title: String, _ subtitle: String, _ cover: URL?) {
    let content = UNMutableNotificationContent(), center = UNUserNotificationCenter.current()
    content.title = title
    content.subtitle = subtitle
    // 系统会把这个文件搬走
    if let cover, let picture = try? UNNotificationAttachment(identifier: "cover", url: cover) { content.attachments = [picture] }
    center.delegate = self
    center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)) { if let error = $0 { print("通知没发出去：\(error.localizedDescription)") } }
  }
  #endif
  /// 正在用 App 的时候也弹出来
  func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler show: @escaping (UNNotificationPresentationOptions) -> Void) {
    show([.banner, .list])
  }
  func show(_ title: String, _ subtitle: String, _ image: String) {
    #if os(macOS)
    ImageStore.shared.file(image) { self.send(title, subtitle, $0) }
    #else
    send(title, subtitle, nil)
    #endif
  }
}

final class Web {
  private let session: URLSession = {
    let config = URLSessionConfiguration.ephemeral
    config.requestCachePolicy = .reloadIgnoringLocalCacheData
    config.httpShouldSetCookies = false
    return URLSession(configuration: config)
  }()
  private var tasks: [Int: URLSessionDataTask] = [:]
  private var last = 0

  /// done(状态码, 正文, 头, 多大) 是有回答；done(0, 原因, [:], 是不是等太久了) 是没得到回答。
  func send(_ method: String, _ address: String, _ headers: [String: String], _ body: String?, _ timeout: Double, _ done: @escaping (Int, String, [String: String], Int) -> Void) -> Int {
    last += 1
    let id = last
    guard let url = URL(string: address), url.host != nil else {
      DispatchQueue.main.async { done(0, "bad address", [:], 0) }
      return id
    }
    var request = URLRequest(url: url, timeoutInterval: timeout / 1000)
    request.httpMethod = method
    request.httpBody = body.map { Data($0.utf8) }
    for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
    let task = session.dataTask(with: request) { data, response, error in
      DispatchQueue.main.async { [self] in
        guard tasks.removeValue(forKey: id) != nil else { return } // 取消了的不再回话
        if let response = response as? HTTPURLResponse {
          let headers = response.allHeaderFields.reduce(into: [String: String]()) { $0["\($1.key)".lowercased()] = "\($1.value)" }
          done(response.statusCode, String(decoding: data ?? Data(), as: UTF8.self), headers, data?.count ?? 0)
        } else { done(0, error?.localizedDescription ?? "no answer", [:], (error as? URLError)?.code == .timedOut ? 1 : 0) }
      }
    }
    tasks[id] = task
    task.resume()
    return id
  }
  func cancel(_ id: Int) { tasks.removeValue(forKey: id)?.cancel() }
}

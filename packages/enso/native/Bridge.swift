// The bridge between JS and native: implements the Bridge declared in src/native.ts.

import Foundation
import JavaScriptCore
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// The system fetches images and audio by itself; it asks here first which request headers to send. Main thread only
enum Dress { static var headers: (String) -> [String: String] = { _ in [:] } }

/// JS handed over something of another type than agreed. That one property is skipped and reported
private struct Mismatch: Error { let wanted: Any.Type, got: Any.Type }
private func cast<T>(_ value: Any) throws -> T {
  guard let right = value as? T else { throw Mismatch(wanted: T.self, got: type(of: value as AnyObject)) }
  return right
}

/// Takes a list of things with functions in them, which only make sense as the JS values they are
protocol Lists { func take(_ key: String, _ value: JSValue) -> Bool }

/// What a function called from JS returns when there is nothing: a nil would arrive as undefined, and native.ts promises null
private func orNull(_ value: Any?) -> Any { value ?? NSNull() }

final class Bridge {
  let root = Root()
  /// Optional second root, for the sidebar
  let sidebar = Root()
  /// Optional third root, in front of everything
  let front = Root()
  private let context = JSContext()!
  private var timers: [Int: Timer] = [:]
  private var nextTimer = 0
  private let web = Web()
  private let path = NetworkWatch()
  private var quitting: JSValue?
  /// Controls the app adds itself: type name → how to make one
  var controls: [String: () -> Control] = [:] { didSet { Bridge.controls = controls } }
  /// The same, for bars at the top, which can hold one too
  private(set) static var controls: [String: () -> Control] = [:]

  init() { Faults.start() }

  /// extend: lets the app add a few functions of its own for JS
  func start(script: URL, extend: (_ expose: (String, Any) -> Void) -> Void = { _ in }) throws {
    context.isInspectable = true // Safari's Develop menu can connect for debugging
    var starting = true
    defer { starting = false }
    // Whatever JS throws while Swift is calling it ends up here
    context.exceptionHandler = { context, error in
      guard let context, let error else { return }
      let kind = starting ? "start" : "callback"
      if let report = context.objectForKeyedSubscript("__fault"), report.isObject { report.call(withArguments: [kind, error]); return }
      let part = { (key: String) in error.objectForKeyedSubscript(key) }
      Faults.report(kind, js: part("name")?.toString() ?? "Error", part("message")?.toString() ?? "", line: Int(part("line")?.toInt32() ?? 0), column: Int(part("column")?.toInt32() ?? 0))
    }
    let native = JSValue(newObjectIn: context)!
    func expose(_ name: String, _ block: Any) { native.setObject(block, forKeyedSubscript: name as NSString) }

    expose("platform", platformName)
    expose("root", root)
    expose("sidebar", sidebar)
    expose("front", front)

    let create: @convention(block) (String) -> PView = { [unowned self] type in
      let view: Control
      switch type {
      case "column": view = Box(.column)
      case "row": view = Box(.row)
      case "overlay": view = Box(.overlay)
      case "free": view = Box(.free)
      case "scroll": view = Scroll()
      case "text": view = Label()
      case "button": view = Button()
      case "input": view = Input()
      case "password": view = Secret()
      case "toggle": view = Toggle()
      case "image": view = Picture()
      case "hairline": view = Hairline()
      default:
        var made = controls[type]?()
        #if os(macOS)
        made = made ?? macControl(type)
        #else
        made = made ?? phoneControl(type)
        #endif
        if made == nil { Faults.note("UnknownControl", "native does not know the control \(type)") }
        view = made ?? Box(.column) // an empty place, so the rest can go on
      }
      view.flex.type = type
      return view
    }
    let set: @convention(block) (JSValue, String, JSValue) -> Void = { [unowned self] node, key, value in
      guard let view = node.toObject() as? Control else { return Faults.note("NotAControl", "set \(key) on something that is no control") }
      do { if try apply(view, key, value) { mark(view); view.flex.keeper?.changed() } } catch {
        let why = (error as? Mismatch).map { "expected \($0.wanted), got \($0.got)" } ?? "\(type(of: error))"
        Faults.note("WrongType", why, on: view, key)
      }
    }
    let insert: @convention(block) (JSValue, JSValue, JSValue) -> Void = { parent, child, before in
      guard let target = parent.toObject() as? PView, let view = child.toObject() as? PView else { return Faults.note("NotAControl", "insert with something that is no control") }
      if let keeper = target as? Keeper, let control = view as? Control { return keeper.keep(control, before: before.toObject() as? PView) }
      let container = (target as? Wrapper)?.content ?? target
      if let box = view as? Box, !box.flex.transition.isEmpty, box.superview == nil, container.window != nil { box.flex.entering = true }
      if let anchor = before.toObject() as? PView {
        #if os(macOS)
        container.addSubview(view, positioned: .below, relativeTo: anchor)
        #else
        container.insertSubview(view, belowSubview: anchor)
        #endif
      } else {
        container.addSubview(view)
      }
      mark(container)
    }
    let remove: @convention(block) (JSValue) -> Void = { [unowned self] node in
      guard let view = node.toObject() as? PView else { return Faults.note("NotAControl", "remove something that is no control") }
      let parent = view.superview
      release(view)
      if let control = view as? Control, let keeper = control.flex.keeper { return keeper.drop(control) }
      if let box = view as? Box, !box.flex.transition.isEmpty, seen(box) { box.leave() } else { view.removeFromSuperview() }
      if let parent { mark(parent) }
    }
    let setTimer: @convention(block) (JSValue, Double) -> Int = { [unowned self] callback, ms in
      nextTimer += 1
      let id = nextTimer
      let timer = Timer(timeInterval: max(0, ms) / 1000, repeats: false) { [unowned self] _ in
        timers[id] = nil
        callback.call(withArguments: [])
      }
      timers[id] = timer
      RunLoop.main.add(timer, forMode: .common) // Keeps going while scrolling or dragging the window
      return id
    }
    let clearTimer: @convention(block) (Int) -> Void = { [unowned self] id in timers.removeValue(forKey: id)?.invalidate() }
    let now: @convention(block) () -> Double = { ProcessInfo.processInfo.systemUptime * 1000 }
    let log: @convention(block) (String) -> Void = { print("js: \($0)") }
    let env: @convention(block) (String) -> Any = { orNull(ProcessInfo.processInfo.environment[$0]) }
    let load: @convention(block) (String) -> Any = { orNull(Disk.shared.load($0)) }
    let save: @convention(block) (String, JSValue) -> Void = { Disk.shared.save($0, $1.isString ? $1.toString() : nil) }
    let loadSecret: @convention(block) (String) -> Any = { orNull(Vault.load($0)) }
    let saveSecret: @convention(block) (String, JSValue) -> Void = { Vault.save($0, $1.isString ? $1.toString() : nil) }
    let http: @convention(block) (String, String, [String: String], JSValue, Double, JSValue) -> Int = { [unowned self] method, url, headers, body, timeout, done in
      web.send(method, url, headers, body.isString ? body.toString() : nil, timeout) { done.call(withArguments: [$0, $1, $2, $3]) }
    }
    let cancelHttp: @convention(block) (Int) -> Void = { [unowned self] in web.cancel($0) }
    let database: @convention(block) (String, String, JSValue) -> Void = { name, work, done in
      Databases.shared.run(name, work) { done.call(withArguments: [$0 as Any? ?? NSNull(), $1]) }
    }
    let databaseDrop: @convention(block) (String, JSValue) -> Void = { name, done in Databases.shared.drop(name) { done.call(withArguments: []) } }
    let databaseSize: @convention(block) (String, JSValue) -> Void = { name, done in Databases.shared.size(name) { done.call(withArguments: [$0]) } }
    let fileFetch: @convention(block) ([String], [String: String], String, JSValue) -> Int = { urls, headers, to, done in
      Files.shared.fetch(urls, headers, to) { done.call(withArguments: [$0, $1, $2]) }
    }
    let cancelFetch: @convention(block) (Int) -> Void = { Files.shared.cancel($0) }
    let fileMove: @convention(block) (String, String, JSValue) -> Void = { from, to, done in Files.shared.move(from, to) { done.call(withArguments: []) } }
    let fileRemove: @convention(block) (String, JSValue) -> Void = { path, done in Files.shared.remove(path) { done.call(withArguments: []) } }
    let fileSize: @convention(block) (String, JSValue) -> Void = { path, done in Files.shared.size(path) { done.call(withArguments: [$0]) } }
    let fileUrl: @convention(block) (String) -> String = { Files.shared.url($0).absoluteString }
    let networkListen: @convention(block) (JSValue) -> Void = { [unowned self] heard in
      path.heard = heard.isNull ? nil : { heard.call(withArguments: [$0, $1]) }
    }
    let about: @convention(block) () -> [String: String] = {
      let info = Bundle.main.infoDictionary ?? [:], v = ProcessInfo.processInfo.operatingSystemVersion
      #if os(macOS)
      let device = Foundation.Host.current().localizedName ?? "Mac", name = "macOS"
      #else
      let device = UIDevice.current.name, name = "iOS"
      #endif
      return ["device": device, "version": info["CFBundleShortVersionString"] as? String ?? "0", "build": info["CFBundleVersion"] as? String ?? "0",
              "system": "\(name) \(v.majorVersion).\(v.minorVersion)" + (v.patchVersion > 0 ? ".\(v.patchVersion)" : "")]
    }
    let words: @convention(block) () -> [String] = { [Words.language, Words.file] }
    let copy: @convention(block) (String) -> Void = { Outside.copy($0) }
    let openUrl: @convention(block) (String) -> Void = { URL(string: $0).map(Outside.open) }
    let share: @convention(block) (String, String) -> Void = { [unowned self] text, id in Outside.share(text, from: id.isEmpty ? nil : find(id)) }
    let onLink: @convention(block) (JSValue) -> Void = { heard in Links.heard = { heard.call(withArguments: [$0]) } }
    let resource: @convention(block) (String) -> Any = { name in orNull(Bundle.main.url(forResource: name, withExtension: nil).flatMap { try? String(contentsOf: $0, encoding: .utf8) }) }
    let loadKept: @convention(block) (Bool, String) -> Any = { orNull(($0 ? Values.cloud : Values.defaults).load($1)) }
    let saveKept: @convention(block) (Bool, String, JSValue) -> Void = { ($0 ? Values.cloud : Values.defaults).save($1, $2.isNull ? nil : $2.isBoolean ? $2.toBool() : $2.toObject()) }
    let listenCloud: @convention(block) (JSValue) -> Void = { heard in Values.cloud.listen { heard.call(withArguments: [$0]) } }
    let dress: @convention(block) (JSValue) -> Void = { react in
      Dress.headers = { react.call(withArguments: [$0])?.toDictionary() as? [String: String] ?? [:] }
    }
    let notifyAllowed: @convention(block) (JSValue) -> Void = { done in Notes.shared.allowed { done.call(withArguments: [$0]) } }
    let notify: @convention(block) (String, String, String) -> Void = { Notes.shared.show($0, $1, $2) }
    let picturesSize: @convention(block) (JSValue) -> Void = { done in ImageStore.shared.size { done.call(withArguments: [$0]) } }
    let picturesClear: @convention(block) (JSValue) -> Void = { done in ImageStore.shared.clear { done.call(withArguments: []) } }
    let shopProducts: @convention(block) ([String], JSValue) -> Void = { ids, done in Till.shared.products(ids) { done.call(withArguments: [$0 as Any? ?? NSNull(), $1]) } }
    let shopBuy: @convention(block) (String, JSValue) -> Void = { id, done in Till.shared.buy(id) { done.call(withArguments: [$0 as Any? ?? NSNull(), $1]) } }
    let shopBought: @convention(block) (JSValue) -> Void = { done in Till.shared.bought { done.call(withArguments: [$0]) } }
    let shopListen: @convention(block) (JSValue) -> Void = { heard in Till.shared.listen { heard.call(withArguments: [$0]) } }
    let shopReview: @convention(block) () -> Void = { Till.shared.review() }
    let onQuit: @convention(block) (JSValue) -> Void = { [unowned self] in quitting = $0 }
    #if os(iOS)
    let onRest: @convention(block) (JSValue) -> Void = { [unowned self] in resting = $0 }
    expose("onRest", onRest)
    let feel: @convention(block) (String) -> Void = { Feel.it($0) }
    expose("feel", feel)
    #endif

    expose("create", create); expose("set", set); expose("insert", insert); expose("remove", remove)
    expose("setTimer", setTimer); expose("clearTimer", clearTimer); expose("now", now); expose("log", log)
    expose("env", env); expose("load", load); expose("save", save)
    expose("loadSecret", loadSecret); expose("saveSecret", saveSecret)
    expose("http", http); expose("cancelHttp", cancelHttp); expose("onQuit", onQuit)
    expose("database", database); expose("databaseDrop", databaseDrop); expose("databaseSize", databaseSize)
    expose("fileFetch", fileFetch); expose("cancelFetch", cancelFetch); expose("fileMove", fileMove); expose("fileRemove", fileRemove)
    expose("about", about); expose("words", words); expose("copy", copy); expose("openUrl", openUrl); expose("dress", dress)
    expose("share", share); expose("onLink", onLink); expose("resource", resource)
    expose("loadKept", loadKept); expose("saveKept", saveKept); expose("listenCloud", listenCloud)
    expose("notifyAllowed", notifyAllowed); expose("notify", notify); expose("picturesSize", picturesSize); expose("picturesClear", picturesClear)
    expose("shopProducts", shopProducts); expose("shopBuy", shopBuy); expose("shopBought", shopBought); expose("shopListen", shopListen); expose("shopReview", shopReview)
    expose("fileSize", fileSize); expose("fileUrl", fileUrl); expose("networkListen", networkListen)
    let report: @convention(block) (String) -> Void = { Faults.report($0) }
    expose("report", report)
    extend(expose)

    context.setObject(native, forKeyedSubscript: "__native" as NSString)
    let code = try Data(contentsOf: script)
    Faults.running(code)
    context.evaluateScript(String(decoding: code, as: UTF8.self), withSourceURL: script)
  }

  /// Lets JS wrap up before quitting (closing every Scope), waiting only so long.
  func quit(_ done: @escaping () -> Void) {
    var called = false
    let finish = { if !called { called = true; Disk.shared.flush(); Databases.shared.flush(); done() } }
    let end: @convention(block) () -> Void = finish
    quitting?.call(withArguments: [JSValue(object: end, in: context)!])
    let timer = Timer(timeInterval: 1.5, repeats: false) { _ in finish() }
    RunLoop.main.add(timer, forMode: .common)
  }

  #if os(iOS)
  /// The app goes to the background: JS hands over what it still has to save, and all of it is written down
  private var resting: JSValue?
  func rest(_ done: @escaping () -> Void) {
    resting?.call(withArguments: [])
    DispatchQueue.main.async { Disk.shared.flush(); Databases.shared.flush(); done() }
  }
  #endif

  /// Returns whether this change affects layout.
  private func apply(_ view: Control, _ key: String, _ value: JSValue) throws -> Bool {
    let flex = view.flex
    if key.hasPrefix("on") {
      flex.handlers[key] = { value.call(withArguments: [$0]) }
      #if os(iOS)
      if key == "onRefresh" { (view as? Scroll)?.pullable() }
      if ["onWide", "onEdges", "onScale"].contains(key) { (view as? Screen)?.tell() }
      #endif
      return key == "onViewport" || key == "onResize"
    }
    if key == "menu" { flex.menu = value; return false }
    if key == "swipe" { flex.swipe = value; return false }
    if let list = view as? Lists, list.take(key, value) { return false }
    let raw: Any = value.isBoolean ? value.toBool() : value.toObject() as Any
    switch key {
    case "gap": flex.gap = number(raw)
    case "padding": flex.padding = Padding(raw)
    case "grow": flex.grow = number(raw)
    case "shrink": flex.shrink = number(raw)
    case "width": flex.width = number(raw)
    case "height": flex.height = number(raw)
    case "aspect": flex.aspect = number(raw)
    case "belowToolbar": flex.belowToolbar = raw as? String == "top" ? true : try cast(raw); flex.aboveBars = raw as? Bool ?? false
    case "x": flex.x = number(raw)
    case "y": flex.y = number(raw)
    case "glide": flex.glide = number(raw); return false
    case "align": flex.align = try cast(raw)
    case "justify": flex.justify = try cast(raw)
    case "visible": flex.visible = try cast(raw); view.isHidden = !flex.visible
    case "id":
      flex.id = (raw as? String).flatMap { $0.isEmpty ? nil : $0 }
      #if os(macOS)
      view.setAccessibilityIdentifier(flex.id)
      #else
      view.accessibilityIdentifier = flex.id
      #endif
      return false
    case "opacity":
      #if os(macOS)
      view.alphaValue = number(raw)
      #else
      if let box = view as? Box { box.base = number(raw) } else { view.alpha = number(raw) }
      #endif
      return false
    default:
      if let name = raw as? String, name == "accent" || (key == "kind" && ["primary", "plain", "glass-primary"].contains(name)) { flex.tints[key] = name } else { flex.tints[key] = nil }
      if !view.set(key, raw) { Faults.note("UnknownProperty", "native does not know this property", on: view, key) }
      return ["text", "size", "weight", "lines", "symbol", "kind", "large", "serif", "offset", "reveal", "sideways", "options"].contains(key)
    }
    return true
  }

  /// The control with this identifier that is on screen
  private func find(_ id: String) -> PView? {
    func look(_ view: PView) -> PView? {
      if (view as? Control)?.flex.id == id, seen(view) { return view }
      for child in inside(view) { if let found = look(child) { return found } }
      return nil
    }
    return [front, root, sidebar].lazy.compactMap(look).first
  }
  private func release(_ view: PView) {
    if let flex = (view as? Control)?.flex { flex.handlers = [:]; flex.menu = nil; flex.swipe = nil }
    inside(view).forEach(release)
    #if os(iOS)
    (view as? Cover)?.close()
    #endif
  }
  private func seen(_ view: PView) -> Bool {
    #if os(macOS)
    view.window != nil && !view.isHiddenOrHasHiddenAncestor
    #else
    view.window != nil && !view.isHidden
    #endif
  }
}

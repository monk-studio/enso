// 测试驱动，只编进测试版（-D DRIVER）。每行一条 JSON 命令，操作的是真实控件；
// tree 导出真实控件树：类型、标识、文字、位置。协议对应 src/testing-native.ts。
#if DRIVER && os(macOS)
import AppKit

private struct Fail: Error { let why: String; init(_ why: String) { self.why = why } }

final class Driver {
  private let window: NSWindow, roots: [Root]
  /// App 登记的检查项：名字 → 读出当前的真实情况
  var facts: [String: () -> Any] = [:]
  private var link: CADisplayLink?, tick: ((CADisplayLink) -> Void)?
  init(_ window: NSWindow, _ roots: [Root]) {
    self.window = window
    self.roots = roots
    // 测试时真鼠标不算数，免得桌面上的鼠标碰巧路过
    if ProcessInfo.processInfo.environment["HANDS_ON"] == nil { Root.pointer = { _ in nil } }
  }

  func start() {
    Thread.detachNewThread { [self] in
      while let line = readLine() {
        let command = try! JSONSerialization.jsonObject(with: Data(line.utf8)) as! [String: Any]
        DispatchQueue.main.async { self.handle(command) }
      }
      exit(0) // 测试进程没了就跟着退出
    }
  }

  private func handle(_ command: [String: Any]) {
    let reply = { (body: [String: Any]) in
      let data = try! JSONSerialization.data(withJSONObject: body.merging(["seq": command["seq"]!]) { a, _ in a })
      print("@" + String(decoding: data, as: UTF8.self))
      fflush(stdout)
    }
    do {
      if command["do"] as! String == "scroll-bench" { return try scrollBench(command, reply) }
      let value = try run(command["do"] as! String, command)
      // 等这一轮的微任务和布局都落定再回话，测试就不用猜要等多久
      settled { [self] in
        window.layoutIfNeeded()
        Pane.open.forEach { $0.panel?.layoutIfNeeded() }
        reply(["value": value ?? (command["do"] as! String == "tree" ? tree() : NSNull())])
      }
    } catch { reply(["error": (error as? Fail)?.why ?? "\(error)"]) }
  }

  /// 拖动的事件要过系统的事件队列，等它真的处理完
  private var expected = 0
  private func settled(_ then: @escaping () -> Void, tries: Int = 400) {
    DispatchQueue.main.async { [self] in
      if (Box.followed >= expected && ready()) || tries == 0 { ready = { true }; return then() }
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.005) { self.settled(then, tries: tries - 1) }
    }
  }
  /// 除此之外还要等到什么
  private var ready: () -> Bool = { true }
  private var grabbed: CGPoint?
  /// 按住没松的滑块，和鼠标现在的位置
  private var held: (slider: Slider, at: CGPoint)?
  private func spot(_ slider: Slider, _ value: Double) -> CGPoint {
    let now = slider.doubleValue
    slider.doubleValue = value
    let knob = (slider.cell as! NSSliderCell).knobRect(flipped: slider.isFlipped)
    slider.doubleValue = now
    return slider.convert(CGPoint(x: knob.midX, y: knob.midY), to: nil)
  }
  private func mouse(_ type: NSEvent.EventType, _ at: CGPoint, in other: NSWindow? = nil, clicks: Int = 1) -> NSEvent {
    NSEvent.mouseEvent(with: type, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: (other ?? window).windowNumber,
                       context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)!
  }
  private func click(_ box: Box, _ n: Int = 1) {
    let at = center(box)
    if box.draggable != nil { window.postEvent(mouse(.leftMouseUp, at, clicks: n), atStart: false) } // 能拖的格子按下后会一直等到松手
    box.mouseDown(with: mouse(.leftMouseDown, at, in: box.window, clicks: n))
    box.mouseUp(with: mouse(.leftMouseUp, at, in: box.window, clicks: n))
  }
  private func post(_ event: NSEvent) { expected = Box.followed + 1; window.postEvent(event, atStart: false) }

  private func run(_ name: String, _ c: [String: Any]) throws -> Any? {
    switch name {
    case "tree": return nil
    case "press":
      if let id = c["id"] as? String, let chrome = Chrome.current, !chrome.barHidden, chrome.facts.contains(where: { $0.id == id }) {
        guard Pane.sheet == nil else { throw Fail("\(id) 被弹窗挡住了") }
        guard chrome.pressAction(id) else { throw Fail("\(id) 要用 menu 打开") }
        break
      }
      let view = try reachable(c)
      if let toggle = view as? Toggle { toggle.performClick(nil) } else if let button = view as? NSButton {
        guard button.isEnabled else { throw Fail("\(c["id"]!) 是禁用的") }
        button.performClick(nil)
      } else if let box = view as? Box, box.act != nil {
        click(box)
        if box.flex.handlers["onPress"] == nil { click(box, 2) }
      } else if !(view is Box), let button = inner(view) { button.performClick(nil) // App 自己包了一层的系统按钮
      } else { throw Fail("\(c["id"]!) 不能点") }
    case "click":
      guard let box = try reachable(c) as? Box, box.act != nil else { throw Fail("\(c["id"]!) 不能点") }
      click(box)
    case "grab": // 按住，挪开一点点，算是拿起来了
      guard let box = try reachable(c) as? Box, box.draggable != nil else { throw Fail("\(c["id"]!) 不能拖") }
      let at = center(box)
      grabbed = at
      expected = Box.followed + 1
      RunLoop.main.perform(inModes: [.common]) { [self] in
        window.postEvent(mouse(.leftMouseDragged, CGPoint(x: at.x + 5, y: at.y)), atStart: false)
        box.mouseDown(with: mouse(.leftMouseDown, at)) // 到松手才返回
      }
    case "pull":
      guard let from = grabbed else { throw Fail("手里没有东西") }
      let to = c["to"] as! String, y: CGFloat
      if to == "top" || to == "bottom" {
        guard let scroll = try find(["id": c["within"]!]) as? Scroll else { throw Fail("不是滚动区") }
        let r = scroll.convert(scroll.bounds, to: nil)
        y = to == "top" ? r.maxY - scroll.contentInsets.top : r.minY
      } else { y = center(try find(["id": to])).y }
      post(mouse(.leftMouseDragged, CGPoint(x: from.x + 5, y: y)))
      grabbed!.y = y
    case "drop":
      guard let at = grabbed else { throw Fail("手里没有东西") }
      grabbed = nil
      post(mouse(.leftMouseUp, CGPoint(x: at.x + 5, y: at.y)))
    case "escape":
      if grabbed == nil { // 没在拖东西：按给最前面的弹窗，没有弹窗就按给窗口
        let target = Pane.sheet?.panel ?? window
        target.sendEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: target.windowNumber, context: nil,
                                          characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)!)
        return NSNull()
      }
      grabbed = nil
      post(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                            characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)!)
    case "dismiss":
      guard let panel = Pane.open.last?.panel else { throw Fail("没有能关的窗口") }
      _ = panel.delegate?.windowShouldClose?(panel)
    case "hover":
      guard let view = try find(c) as? Hoverable, view.hoverable else { throw Fail("不支持悬停") }
      view.hover(c["value"] as! Bool)
    case "point": // 把鼠标放在这里（左上角为原点），之后不动
      let at = CGPoint(x: c["x"] as! Double, y: window.frame.height - (c["y"] as! Double))
      Root.pointer = { _ in at }
      roots.forEach { $0.track() }
    case "menu":
      // 子菜单用「外层 > 里层」
      var menu = try menuOf(c)
      let path = (c["title"] as! String).components(separatedBy: " > ")
      for (n, title) in path.enumerated() {
        let i = menu.indexOfItem(withTitle: title)
        guard i >= 0 else { throw Fail("菜单里没有 \(title)，只有 \(menu.items.map(\.title))") }
        guard menu.items[i].isEnabled else { throw Fail("菜单里的 \(title) 是禁用的") }
        if n < path.count - 1 {
          guard let inner = menu.items[i].submenu else { throw Fail("\(title) 没有子菜单") }
          menu = inner
        } else { menu.performActionForItem(at: i) }
      }
    case "items":
      func list(_ menu: NSMenu, _ prefix: String) -> [String] {
        menu.items.flatMap { item -> [String] in
          if item.isSeparatorItem { return ["-"] }
          if let inner = item.submenu { return list(inner, "\(prefix)\(item.title) > ") }
          return ["\(item.state == .on ? "✓ " : "")\(prefix)\(item.title)\(item.isEnabled ? "" : " ×")"]
        }
      }
      return list(try menuOf(c), "")
    case "choose":
      guard let select = try reachable(c) as? Select else { throw Fail("不是下拉选择") }
      guard select.isEnabled else { throw Fail("\(c["id"]!) 是禁用的") }
      guard select.itemTitles.contains(c["title"] as! String) else { throw Fail("没有 \(c["title"]!)，只有 \(select.itemTitles)") }
      select.selectItem(withTitle: c["title"] as! String)
      select.sendAction(select.action, to: select.target)
    case "slide":
      let control = try reachable(c)
      if let other = control as? Slides {
        let at = other.place(of: c["value"] as! Double)
        other.mouseDown(with: mouse(.leftMouseDown, at, in: other.window))
        other.mouseUp(with: mouse(.leftMouseUp, at, in: other.window))
        break
      }
      guard let slider = control as? Slider else { throw Fail("不是滑块") }
      slider.doubleValue = c["value"] as! Double
      slider.sendAction(slider.action, to: slider.target)
    case "scrub": // 真的按住滑块，拖到这里，不松手
      let value = c["value"] as! Double
      if let (slider, _) = held {
        let to = spot(slider, value)
        held!.at = to
        slider.window!.postEvent(mouse(.leftMouseDragged, to, in: slider.window), atStart: false)
      } else {
        guard let slider = try reachable(c) as? Slider else { throw Fail("不是滑块") }
        let from = spot(slider, slider.doubleValue), to = spot(slider, value)
        held = (slider, to)
        RunLoop.main.perform(inModes: [.common]) { [self] in
          slider.window!.postEvent(mouse(.leftMouseDragged, to, in: slider.window), atStart: false)
          slider.mouseDown(with: mouse(.leftMouseDown, from, in: slider.window)) // 到松手才返回
        }
      }
      let slider = held!.slider
      ready = { slider.dragging && abs(slider.doubleValue - value) <= (slider.maxValue - slider.minValue) / 40 }
    case "release":
      guard let (slider, at) = held else { throw Fail("没有按住滑块") }
      held = nil
      slider.window!.postEvent(mouse(.leftMouseUp, at, in: slider.window), atStart: false)
      ready = { !slider.dragging }
    case "look": return look(try find(c))
    case "type":
      guard let field = try reachable(c) as? Field else { throw Fail("不是输入框") }
      field.stringValue = c["text"] as! String
      field.changed()
    case "keys": // 一个键一个键地按，走系统完整的输入流程
      guard let field = try reachable(c) as? Field else { throw Fail("不是输入框") }
      let window = field.window!
      window.makeKey()
      window.makeFirstResponder(field)
      for character in c["text"] as! String {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
          window.sendEvent(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                                            characters: String(character), charactersIgnoringModifiers: String(character), isARepeat: false, keyCode: character == "\r" ? 36 : 0)!)
        }
      }
    case "ask":
      guard let fact = facts[c["name"] as! String] else { throw Fail("没有登记 \(c["name"]!)") }
      return fact()
    case "quit": RunLoop.main.perform { NSApp.terminate(nil) } // 和 ⌘Q 一样从事件循环里来：从主队列里退出，等的时候主队列就不派活了
    case "scroll":
      guard let scroll = try find(c) as? Scroll else { throw Fail("不是滚动区") }
      let inset = scroll.contentInsets.top, view = scroll.contentView
      scroll.browsed()
      if scroll.sideways {
        view.scroll(to: CGPoint(x: min(CGFloat(c["y"] as! Double), max(0, scroll.content.frame.width - view.bounds.width)), y: 0))
        return NSNull()
      }
      let bottom = max(0, scroll.content.frame.height - view.bounds.height + inset)
      view.scroll(to: CGPoint(x: 0, y: min(CGFloat(c["y"] as! Double), bottom) - inset))
      scroll.reflectScrolledClipView(view)
    case "search":
      let field = Chrome.current!.search.searchField
      field.stringValue = c["text"] as! String
      NotificationCenter.default.post(name: NSControl.textDidChangeNotification, object: field)
    case "back", "forward":
      let i = name == "back" ? 0 : 1
      guard Chrome.current!.canGo[i] else { throw Fail("\(name) 是禁用的") }
      Chrome.current!.flex.handlers[name == "back" ? "onBack" : "onForward"]?(NSNull())
    case "command":
      // 走真实的菜单项，顺便验证菜单接好了
      let want = c["name"] as! String
      for menu in NSApp.mainMenu!.items.compactMap(\.submenu) {
        if let i = menu.items.firstIndex(where: { $0.representedObject as? String == want }) {
          menu.update()
          guard menu.items[i].isEnabled else { throw Fail("\(want) 是灰的") }
          menu.performActionForItem(at: i)
          return NSNull()
        }
      }
      throw Fail("菜单里没有命令 \(want)")
    case "resize": window.setContentSize(CGSize(width: c["width"] as! Double, height: c["height"] as! Double))
    case "shot":
      let shot = Process(), window = (c["pane"] as? Bool == true ? Pane.open.last?.panel : nil) ?? window
      shot.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
      shot.arguments = ["-x", "-o", "-l\(window.windowNumber)", c["path"] as! String]
      try shot.run()
      shot.waitUntilExit()
    default: throw Fail("不认识命令 \(name)")
    }
    return NSNull()
  }

  // MARK: 画面上的样子，控件树里没有的

  private func look(_ view: Control) -> [String: Any] {
    var out: [String: Any] = ["scale": view.layer.map { Double($0.transform.m11) } ?? 1, "moving": (view.layer?.animationKeys() ?? []).count]
    window.effectiveAppearance.performAsCurrentDrawingAppearance {
      if let button = view as? IconButton, let c = button.contentTintColor?.usingColorSpace(.sRGB) { out["tint"] = String(format: "%.2f %.2f %.2f %.2f", c.redComponent, c.greenComponent, c.blueComponent, c.alphaComponent) }
    }
    if let picture = view as? Picture {
      out["frames"] = picture.frames
      if let shown = picture.layer?.contents, CFGetTypeID(shown as CFTypeRef) == CGImage.typeID { out["suited"] = (shown as! CGImage).colorSpace == NSScreen.main?.colorSpace?.cgColorSpace }
    }
    if !(view is Box) { out["moving"] = (view.layer?.sublayers ?? []).reduce(out["moving"] as! Int) { $0 + ($1.animationKeys() ?? []).count } }
    if let slider = view as? Slider { out["thick"] = Double(slider.thick) }
    return out
  }
  /// 正在退场的那些
  func leaving(_ view: NSView) -> [String] { (((view as? Box)?.flex.leaving ?? false) ? [(view as! Box).flex.id ?? "?"] : []) + view.subviews.flatMap(leaving) }

  // MARK: 找控件

  private func inner(_ view: NSView) -> NSButton? { view as? NSButton ?? view.subviews.lazy.compactMap { [self] in inner($0) }.first }
  private func search(_ view: NSView, _ id: String) -> Control? {
    if view.isHidden || (view as? Box)?.flex.leaving == true { return nil }
    if let control = view as? Control, control.flex.id == id { return control }
    for child in view.subviews { if let found = search(child, id) { return found } }
    return nil
  }
  private func find(_ c: [String: Any]) throws -> Control {
    for root in Pane.open.reversed().map(\.root) + roots { if let found = search(root, c["id"] as! String) { return found } }
    throw Fail("界面上没有 \(c["id"]!)")
  }
  /// 控件的右键菜单、点开的菜单，或者工具栏上的菜单
  private func menuOf(_ c: [String: Any]) throws -> NSMenu {
    if let menu = Chrome.current?.actionMenu(c["id"] as! String) { return menu }
    if c["id"] as! String == "dock", let menu = Chrome.current.flatMap({ contextMenu($0.flex) }) { return menu }
    guard let menu = contextMenu(try reachable(c).flex) else { throw Fail("没有菜单") }
    return menu
  }
  /// visibleRect 可能比控件本身还大，要再裁一次。
  private func visible(_ view: NSView) -> CGRect { view.visibleRect.intersection(view.bounds) }
  private func center(_ view: NSView) -> CGPoint {
    let r = visible(view)
    return view.convert(CGPoint(x: r.midX, y: r.midY), to: nil)
  }
  /// 用户真的点得到才算：没滚出屏幕，也没被别的东西盖住。
  private func reachable(_ c: [String: Any]) throws -> Control {
    let view = try find(c)
    if visible(view).isEmpty { throw Fail("\(c["id"]!) 在屏幕外") }
    let window = view.window!
    if let sheet = Pane.sheet?.panel, sheet !== window { throw Fail("\(c["id"]!) 被弹窗挡住了") }
    let frame = window.contentView!.superview!, hit = frame.hitTest(frame.convert(center(view), from: nil))
    guard let hit, hit === view || hit.isDescendant(of: view) else {
      let path = sequence(first: hit, next: { $0?.superview }).prefix(6).map { v in v.map { "\(type(of: $0))#\(($0 as? Control)?.flex.id ?? "")\($0.frame)" } ?? "无" }
      throw Fail("\(c["id"]!) 点不到，点到的是 \(path.joined(separator: " ← "))")
    }
    return view
  }

  // MARK: 导出

  private func tree() -> [String: Any] {
    let chrome = Chrome.current
    var bar = (chrome?.facts ?? []).enumerated().map { i, fact -> [String: Any] in
      let r = chrome!.actionsFrame
      return ["type": "toolbar-button", "id": fact.id, "text": fact.label, "frame": [r.minX + CGFloat(i) * 36, window.frame.height - r.maxY, 36, r.height], "children": [Any]()]
    }
    if let field = chrome?.search.searchField {
      let r = field.window == nil ? .zero : field.convert(field.bounds, to: nil)
      bar.append(["type": "search-field", "id": "search-text", "text": field.stringValue, "frame": [r.minX, window.frame.height - r.maxY, r.width, r.height], "children": [Any]()])
    }
    let panes = Pane.open.map { pane -> [String: Any] in
      ["type": pane.kind, "id": pane.flex.id as Any, "text": pane.panel!.title, "frame": [0, 0, pane.panel!.frame.width, pane.panel!.frame.height], "children": pane.content.subviews.compactMap(describe)]
    }
    return ["type": "window", "text": chrome?.title ?? "", "value": chrome?.subtitle ?? "", "enabled": chrome?.canGo ?? [],
            "frame": [0, 0, window.frame.width, window.frame.height], "children": roots.flatMap { $0.subviews.compactMap(describe) } + (chrome?.barHidden == false ? bar : []) + panes]
  }
  private func describe(_ view: NSView) -> [String: Any]? {
    guard let control = view as? Control, !view.isHidden, !(view is Pane), !control.flex.leaving else { return nil }
    let r = view.convert(view.bounds, to: nil), window = view.window ?? window
    var node: [String: Any] = ["type": control.flex.type, "frame": [r.minX, window.frame.height - r.maxY, r.width, r.height].map { ($0 * 10).rounded() / 10 }]
    node["id"] = control.flex.id
    let box = view as? Box
    if box?.gated == true { node["enabled"] = !box!.off }
    if view.alphaValue < 1, box?.off != true { node["opacity"] = (view.alphaValue * 100).rounded() / 100 }
    switch control {
    case let label as Label:
      node["text"] = label.string
      if let lit = label.lit { node["value"] = lit }
      if label.natural(r.width).height > r.height + 1 { node["cut"] = true }
    case let select as Select: node["text"] = select.titleOfSelectedItem ?? ""; node["label"] = select.accessibilityLabel() ?? ""; node["enabled"] = select.isEnabled
    case let toggle as Toggle: node["value"] = toggle.state == .on; node["text"] = toggle.accessibilityLabel() ?? ""
    case let scroll as Scroll: node["value"] = scroll.revealed
    case let button as NSButton:
      node["text"] = button.title.isEmpty || button is IconButton ? button.accessibilityLabel() ?? "" : button.title
      node["enabled"] = button.isEnabled
    case let slider as NSSlider: node["value"] = slider.doubleValue; node["text"] = slider.accessibilityLabel() ?? ""
    case let picture as Picture: node["value"] = picture.shown
    case let field as Field: node["text"] = field is Secret ? "" : field.stringValue
    case is Box: break
    default: node["label"] = view.accessibilityLabel()
    }
    if control.flex.selectable { node["value"] = view.isAccessibilitySelected() }
    if control.flex.handlers["onPress"] != nil || control.flex.handlers["onDoublePress"] != nil { node["pressable"] = true; if let s = view.accessibilityLabel() { node["label"] = s } }
    let inside = (control as? Wrapper)?.content ?? view
    node["children"] = inside.subviews.compactMap(describe)
    return node
  }

  // MARK: 滚动性能

  /// 每帧滚固定距离，记录主线程花了多久（JS + 布局 + 提交绘制），以及两帧的间隔。
  private func scrollBench(_ c: [String: Any], _ reply: @escaping ([String: Any]) -> Void) throws {
    guard let scroll = try find(c) as? Scroll else { throw Fail("不是滚动区") }
    let frames = c["frames"] as! Int, step = CGFloat(c["step"] as! Double), view = scroll.contentView
    var work: [Double] = [], stamps: [Double] = []
    window.level = .floating
    tick = { [self] link in
      stamps.append(link.timestamp)
      let from = CACurrentMediaTime()
      view.scroll(to: CGPoint(x: 0, y: view.bounds.minY + step))
      scroll.reflectScrolledClipView(view)
      window.displayIfNeeded()
      CATransaction.flush()
      work.append((CACurrentMediaTime() - from) * 1000)
      if work.count == frames {
        link.invalidate()
        window.level = .normal
        reply(["value": ["work": work, "gaps": zip(stamps.dropFirst(), stamps).map { ($0 - $1) * 1000 }, "refresh": link.duration * 1000]])
      }
    }
    link = view.displayLink(target: self, selector: #selector(step(_:)))
    link!.add(to: .main, forMode: .common)
  }
  @objc private func step(_ link: CADisplayLink) { tick?(link) }
}
#endif

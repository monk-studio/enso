// Test driver for iOS and tvOS, compiled into test builds only (-D DRIVER). The same protocol as Driver.swift, over a socket:
// the tests listen, and the app calls them (see src/testing-native.ts).
//
// It checks what a finger would hit and then sets off what a touch there does. Taps, swipes and drags themselves are the system's and are not tested here.
// On a TV it gives the focus to a control, which has to take it, and then does what Select does there. Where the focus goes from one control to the next is up to the system.
#if DRIVER && !os(macOS)
import JavaScriptCore
import UIKit

/// passing: something is still moving, such as a sheet the keyboard pushes up; worth another try
private struct Fail: Error { let why: String, passing: Bool; init(_ why: String, passing: Bool = false) { self.why = why; self.passing = passing } }

final class Driver {
  private let window: UIWindow, facts: [String: () -> Any]
  init(_ window: UIWindow, _ facts: [String: () -> Any]) {
    self.window = window
    self.facts = facts
    // Pages and sheets arrive at once, so tests need not wait for them; ANIMATE=1 is for watching
    if ProcessInfo.processInfo.environment["ANIMATE"] == nil { UIView.setAnimationsEnabled(false) }
  }

  func start() {
    guard let port = ProcessInfo.processInfo.environment["DRIVER_PORT"].flatMap(UInt16.init) else { return }
    var address = sockaddr_in()
    address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    address.sin_family = sa_family_t(AF_INET)
    address.sin_port = port.bigEndian
    address.sin_addr.s_addr = inet_addr("127.0.0.1")
    let line = socket(AF_INET, SOCK_STREAM, 0)
    let reached = withUnsafePointer(to: &address) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(line, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
    guard reached == 0 else { fatalError("nobody is listening on port \(port)") }
    // From here on readLine and print go to the tests
    dup2(line, 0)
    dup2(line, 1)
    setvbuf(stdout, nil, _IOLBF, 0)
    Thread.detachNewThread { [self] in
      while let line = readLine() {
        let command = try! JSONSerialization.jsonObject(with: Data(line.utf8)) as! [String: Any]
        DispatchQueue.main.async { self.handle(command) }
      }
      exit(0) // quit along with the test process
    }
  }

  private func handle(_ command: [String: Any], tries: Int = 50) {
    let reply = { (body: [String: Any]) in
      let data = try! JSONSerialization.data(withJSONObject: body.merging(["seq": command["seq"]!]) { a, _ in a })
      print("@" + String(decoding: data, as: UTF8.self))
    }
    do {
      let name = command["do"] as! String, value = try run(name, command)
      // Answers only once this round of microtasks and layout has settled, and pages and sheets have arrived
      settled { [self] in reply(["value": value ?? (name == "tree" ? tree() : NSNull())]) }
    } catch let fail as Fail where fail.passing && tries > 0 {
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { self.handle(command, tries: tries - 1) }
    } catch { reply(["error": (error as? Fail)?.why ?? "\(error)"]) }
  }
  private func settled(_ then: @escaping () -> Void, tries: Int = 400) {
    DispatchQueue.main.async { [self] in
      window.layoutIfNeeded()
      if (!closing && Covers.settled && !stacks.contains { $0.nav.transitionCoordinator != nil }) || tries == 0 { return DispatchQueue.main.async { self.window.layoutIfNeeded(); then() } }
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.005) { self.settled(then, tries: tries - 1) }
    }
  }

  private var closing = false
  private var held: Slider?
  private var hand: (drag: (Any) -> Void, scroll: Scroll, y: CGFloat)?
  private func tell(_ phase: String) throws {
    guard let hand else { throw Fail("nothing is being dragged") }
    hand.drag(["phase": phase, "y": Double(hand.y)] as [String: Any])
    if phase == "end" || phase == "cancel" { self.hand = nil }
  }

  private func run(_ name: String, _ c: [String: Any]) throws -> Any? {
    let id = c["id"] as? String ?? ""
    switch name {
    case "tree": return nil
    case "press", "click":
      if let alert = Covers.shown.last as? Alert {
        guard let i = alert.buttons.firstIndex(where: { $0.id == id }) else { throw Fail("\(id) is behind a dialog") }
        alert.press(i)
        break
      }
      if let entry = pages.lazy.compactMap({ $0.entry(id) }).first {
        guard !entry.off else { throw Fail("\(id) is disabled") }
        guard entry.js.hasProperty("onPress") else { throw Fail("\(id) has to be opened with menu") }
        entry.js.invokeMethod("onPress", withArguments: [])
        break
      }
      #if os(iOS)
      if let (bar, tab) = tab(id) {
        if bar.tabBarController(bar.bar, shouldSelectTab: tab.item) { bar.bar.selectedTab = tab.item; bar.pick(tab) }
        break
      }
      #endif
      let view = try reachable(c)
      switch view {
      case let toggle as Toggle:
        guard toggle.isEnabled else { throw Fail("\(id) is disabled") }
        toggle.setOn(!toggle.isOn, animated: false); toggle.sendActions(for: .valueChanged)
      case let button as UIButton:
        guard button.isEnabled else { throw Fail("\(id) is disabled") }
        guard !button.showsMenuAsPrimaryAction else { throw Fail("\(id) has to be opened with menu") }
        button.sendActions(for: .primaryActionTriggered)
      case let box as Box where box.act != nil: box.act!(NSNull())
      default: throw Fail("\(id) cannot be pressed")
      }
    case "menu":
      // Submenus are written "outer > inner"
      var items = try menuOf(c)
      let path = (c["title"] as! String).components(separatedBy: " > ")
      for (n, title) in path.enumerated() {
        guard let item = flat(items).first(where: { $0?.title == title }) ?? nil else { throw Fail("the menu has no \(title), only \(flat(items).map { $0?.title ?? "-" })") }
        if let menu = item as? UIMenu { items = menu.children; if n == path.count - 1 { throw Fail("\(title) is a submenu") }; continue }
        guard let action = item as? UIAction, !action.attributes.contains(.disabled) else { throw Fail("the menu item \(title) is disabled") }
        action.performWithSender(nil, target: nil)
      }
    case "items":
      func list(_ items: [UIMenuElement], _ prefix: String) -> [String] {
        flat(items).flatMap { item -> [String] in
          guard let item else { return ["-"] }
          if let menu = item as? UIMenu { return list(menu.children, "\(prefix)\(menu.title) > ") }
          let action = item as? UIAction
          return ["\(action?.state == .on ? "✓ " : "")\(prefix)\(item.title)\(action?.attributes.contains(.disabled) == true ? " ×" : "")"]
        }
      }
      return list(try menuOf(c), "")
    #if os(iOS)
    case "swipe":
      guard let box = try reachable(c) as? Box, let swipe = box.swipe else { throw Fail("\(id) cannot be swiped") }
      guard let item = swipe.items().first(where: { $0.title == c["title"] as? String }) else { throw Fail("a swipe offers only \(swipe.items().map(\.title))") }
      item.run()
    case "lift":
      guard let drawer = Covers.shown.lazy.compactMap({ $0 as? Drawer }).first(where: { $0.flex.id == id }), drawer.drag(to: c["height"] as? String ?? "\(Int(c["height"] as! Double))") else { throw Fail("\(id) does not rest at \(c["height"]!)") }
    #endif
    case "tell":
      guard let handler = try reachable(c).flex.handlers[c["handler"] as! String] else { throw Fail("\(id) has no \(c["handler"]!)") }
      handler(c["value"]!)
    case "open": Links.arrive(URL(string: c["url"] as! String)!)
    #if os(iOS)
    case "refresh":
      guard let scroll = try find(c) as? Scroll, let control = scroll.refreshControl else { throw Fail("\(id) cannot be pulled down") }
      control.beginRefreshing()
      control.sendActions(for: .valueChanged)
    #endif
    #if os(tvOS)
    case "focus": _ = try reachable(c)
    case "remote": try remote(c["key"] as! String)
    #endif
    case "choose":
      guard let select = try reachable(c) as? Select else { throw Fail("not a dropdown") }
      guard select.isEnabled else { throw Fail("\(id) is disabled") }
      guard let i = select.titles.firstIndex(of: c["title"] as! String) else { throw Fail("no option \(c["title"]!), only \(select.titles)") }
      select.pick(i)
    case "slide":
      let on = try reachable(c)
      if let other = on as? Slides { other.slide(to: c["value"] as! Double); break }
      guard let slider = on as? Slider else { throw Fail("not a slider") }
      slider.hold(); slider.move(to: c["value"] as! Double); slider.letGo()
    case "scrub":
      if held == nil {
        guard let slider = try reachable(c) as? Slider else { throw Fail("not a slider") }
        held = slider
        slider.hold()
      }
      held!.move(to: c["value"] as! Double)
    case "release":
      guard let slider = held else { throw Fail("no slider is being held") }
      held = nil
      slider.letGo()
    case "type":
      guard let field = try reachable(c) as? Input else { throw Fail("not an input") }
      if field.flex.handlers["onFocus"] != nil { field.becomeFirstResponder() } // it wants to know, so the test touches it first, as anyone would
      field.text = c["text"] as? String
      field.sendActions(for: .editingChanged)
    case "keys":
      // On a TV the focus is in the keyboard meanwhile, not on the input it types into
      let typing = try (find(c) as? Input).flatMap { $0.isFirstResponder ? $0 : nil }
      guard let field = try typing ?? (reachable(c) as? Input) else { throw Fail("not an input") }
      field.becomeFirstResponder()
      for character in c["text"] as! String { if character == "\r" { _ = field.textFieldShouldReturn(field) } else { field.insertText(String(character)) } }
    case "scroll":
      guard let scroll = try find(c) as? Scroll else { throw Fail("not a scroller") }
      scroll.browsed()
      let to = CGFloat(c["y"] as! Double)
      if scroll.sideways { scroll.contentOffset = CGPoint(x: min(to, max(0, scroll.contentSize.width - scroll.bounds.width)), y: 0) }
      else { scroll.contentOffset = CGPoint(x: 0, y: min(to - scroll.adjustedContentInset.top, scroll.last)) }
    case "grab":
      guard let box = try reachable(c) as? Box, box.grip, let (drag, scroll) = box.draggable else { throw Fail("\(id) cannot be dragged") }
      hand = (drag, scroll, middle(box, scroll))
      try tell("begin")
    case "pull":
      guard hand != nil else { throw Fail("nothing is being dragged") }
      let to = c["to"] as! String, scroll = hand!.scroll
      if to == "top" { hand!.y = scroll.adjustedContentInset.top } else if to == "bottom" { hand!.y = scroll.bounds.height } else { hand!.y = middle(try find(["id": to]), scroll) }
      try tell("move")
    case "drop": try tell("end")
    case "escape": if hand != nil { try tell("cancel") } else { fallthrough }
    case "dismiss":
      guard let pane = Covers.shown.last as? Pane else { throw Fail("nothing to close") }
      guard !pane.stays else { throw Fail("this cannot be closed by hand") }
      #if os(tvOS)
      pane.asked()
      #else
      let presentation = pane.controller.presentationController!
      closing = true
      pane.controller.dismiss(animated: false) { self.closing = false; pane.presentationControllerDidDismiss(presentation) }
      #endif
    case "back":
      guard let stack = stacks.last(where: { $0.nav.viewControllers.count > 1 }) else { throw Fail("back is disabled") }
      stack.nav.popViewController(animated: UIView.areAnimationsEnabled)
    case "look":
      var out: [String: Any] = [:]
      let view = try find(c)
      out["scale"] = 1
      out["moving"] = (view.layer.animationKeys() ?? []).count + (view.layer.sublayers ?? []).reduce(0) { $0 + ($1.animationKeys() ?? []).count }
      if let picture = view as? Picture { out["frames"] = picture.frames; out["suited"] = (picture.layer.contents as! CGImage?)?.colorSpace == screenColors() }
      if let input = view as? Input { out["submit"] = [UIReturnKeyType.next: "next", .go: "go", .search: "search"][input.returnKeyType] ?? "done" }
      #if os(tvOS)
      if let box = view as? Box {
        // How large the focus has it drawn, with the part of its background that lies beyond its edge
        let all = box.layer.shadowOpacity == 1 ? box.layer.shadowPath?.boundingBoxOfPath ?? box.bounds : box.bounds
        out["drawn"] = [all.width * box.transform.a, all.height * box.transform.d].map(Double.init)
        out["dimmed"] = box.alpha < 1
      }
      // What is left to see at the top and at the bottom of what scrolls
      if let scroll = view as? Scroll { out["edges"] = ((scroll.layer.mask as? CAGradientLayer)?.colors as? [CGColor]).map { [$0.first!, $0.last!].map { Double($0.alpha) } } ?? [1, 1] }
      #endif
      if let slider = view as? Slider { out["thick"] = Double(slider.thick) }
      return out
    case "ask":
      guard let fact = facts[c["name"] as! String] else { throw Fail("not registered: \(c["name"]!)") }
      return fact()
    case "quit":
      let scene = window.windowScene!
      (scene.delegate as? UIWindowSceneDelegate)?.sceneDidEnterBackground?(scene)
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { exit(0) }
    default: throw Fail("iOS has no \(name)")
    }
    return NSNull()
  }

  // MARK: Finding controls

  /// What the user has in front: the topmost sheet, or the screen itself with its drawer
  private var fronts: [UIView] {
    if let pane = Covers.shown.last(where: { $0 is Pane }) as? Pane { return [pane.content] }
    #if os(iOS)
    return Covers.shown.compactMap { ($0 as? Drawer)?.content } + [window.rootViewController!.view]
    #else
    return [window.rootViewController!.view]
    #endif
  }
  private func all() -> [UIView] { fronts.flatMap(all) }
  /// What is visible in it: of tabs the chosen one, of pages the last one
  private func showing(_ view: UIView) -> [UIView] {
    switch view {
    #if os(iOS)
    case let tabs as Tabs: return ([tabs.current, tabs.accessory] as [UIView?]).compactMap { $0 }
    #endif
    case let stack as Stack: return stack.kept.last.map { [$0] } ?? []
    default: return inside(view)
    }
  }
  private func all(_ view: UIView) -> [UIView] { view.isHidden || (view as? Box)?.flex.leaving == true ? [] : [view] + showing(view).flatMap(all) }
  private var stacks: [Stack] { all().compactMap { $0 as? Stack } }
  private var pages: [Page] { all().compactMap { $0 as? Page } }
  #if os(iOS)
  private func tab(_ id: String) -> (Tabs, Tab)? {
    for bar in all().compactMap({ $0 as? Tabs }) { if let tab = bar.tabs.first(where: { $0.flex.id == id }) { return (bar, tab) } }
    return nil
  }
  #endif
  private func find(_ c: [String: Any]) throws -> Control {
    let id = c["id"] as! String
    for view in fronts + [window.rootViewController!.view!] { if let found = all(view).lazy.compactMap({ $0 as? Control }).first(where: { $0.flex.id == id }) { return found } }
    throw Fail("not on screen: \(id)")
  }
  private func menuOf(_ c: [String: Any]) throws -> [UIMenuElement] {
    let id = c["id"] as! String
    if let entry = pages.lazy.compactMap({ $0.entry(id) }).first { return menuItems(entry.js.invokeMethod("menu", withArguments: [])) }
    let items = menuItems(try reachable(c).flex.openMenu())
    if items.isEmpty { throw Fail("no menu") }
    return items
  }
  /// The items in order; nil is a separator
  private func flat(_ items: [UIMenuElement]) -> [UIMenuElement?] {
    let groups = items.compactMap { $0 as? UIMenu }.filter { $0.options.contains(.displayInline) }
    return groups.isEmpty ? items : Array(groups.map { $0.children.map(Optional.some) }.joined(separator: [nil]))
  }
  private func middle(_ view: UIView, _ scroll: Scroll) -> CGFloat { view.convert(view.bounds, to: scroll).midY - scroll.contentOffset.y }
  private func visible(_ view: UIView) -> CGRect {
    sequence(first: view.superview, next: { $0?.superview }).compactMap { $0 }.filter { $0 is UIScrollView || $0 is UIWindow || $0.clipsToBounds }
      .reduce(view.convert(view.bounds, to: window)) { $0.intersection($1.convert($1.bounds, to: window)) }
  }
  /// Counts only if a finger could really get to it: not scrolled off screen, not covered by anything else.
  private func reachable(_ c: [String: Any]) throws -> Control {
    let view = try find(c), seen = visible(view)
    if let pane = Covers.shown.last as? Pane, !view.isDescendant(of: pane.controller.view) { throw Fail("\(c["id"]!) is behind a dialog") }
    #if os(tvOS)
    _ = seen
    try focus(view, c["id"] as! String)
    return view
    #else
    if !(Covers.shown.last is Pane), let drawer = Covers.shown.lazy.compactMap({ $0 as? Drawer }).first, drawer.covering, !view.isDescendant(of: drawer.controller.view) { throw Fail("\(c["id"]!) is behind the drawer") }
    if view.window == nil || seen.isEmpty { throw Fail("\(c["id"]!) is off screen") }
    // A finger goes straight through a switch that is off limits, so what lies behind it says nothing
    if let control = view as? UIControl, !control.isEnabled { throw Fail("\(c["id"]!) is disabled") }
    let hit = window.hitTest(CGPoint(x: seen.midX, y: seen.midY), with: nil)
    let within = { (hit: UIView?) in hit.map { $0 === view || $0.isDescendant(of: view) } ?? false }
    // Something the app adds itself, such as a map, may well have something over its middle: a finger then takes the part that is free
    let aside = !(view is Box || view is UIControl) && [0.25, 0.75].contains { within(window.hitTest(CGPoint(x: seen.midX, y: seen.minY + seen.height * $0), with: nil)) }
    guard within(hit) || aside else {
      let path = sequence(first: hit, next: { $0?.superview }).prefix(6).map { v in v.map { "\(type(of: $0))#\(($0 as? Control)?.flex.id ?? "")\($0.frame)" } ?? "none" }
      throw Fail("\(c["id"]!) cannot be touched; the finger would land on \(path.joined(separator: " ← "))", passing: true)
    }
    return view
    #endif
  }
  #if os(tvOS)
  private var focused: UIView? { UIFocusSystem.focusSystem(for: window)?.focusedItem as? UIView }
  private func name(_ view: UIView?) -> String { view.map { (control($0)?.flex.id).map { "\($0)" } ?? "\(type(of: $0))" } ?? "nothing" }
  private func focus(_ view: Control, _ id: String) throws {
    if focused === view { return }
    guard view.canBecomeFocused else { throw Fail("\(id) cannot have the focus") }
    if !Focus.give(to: view) { throw Fail("\(id) does not get the focus, which is on \(name(focused))", passing: true) }
  }
  private func remote(_ key: String) throws {
    guard let on = focused else { throw Fail("nothing has the focus") }
    if key == "select" {
      if let box = on as? Box { box.act?(NSNull()) } else if let button = on as? UIButton { button.sendActions(for: .primaryActionTriggered) } else { throw Fail("\(name(on)) cannot be pressed") }
      return
    }
    guard let key = Remote.Key(rawValue: key) else { throw Fail("the remote has no \(key)") }
    for case let listener as Listens in sequence(first: on, next: \.superview) where listener.hears(key) { return listener.tell(key) }
    guard key == .menu else { throw Fail("nobody listens to \(key) while \(name(on)) has the focus; whether it moves from there only a real remote can tell") }
    let pane = Covers.shown.last as? Pane
    if let stack = stacks.last(where: { $0.nav.viewControllers.count > 1 && (pane == nil || $0.isDescendant(of: pane!.content)) }) { stack.nav.popViewController(animated: UIView.areAnimationsEnabled); return }
    guard let pane else { throw Fail("Menu would leave the app") }
    if !pane.stays { pane.asked() }
  }
  /// Where it is laid out, however much larger the focus has it drawn
  private func place(_ view: UIView) -> CGRect {
    var at = CGPoint(x: 0, y: 0), up: UIView? = view
    while let v = up, v !== window { at.x += v.center.x - v.bounds.width / 2; at.y += v.center.y - v.bounds.height / 2; up = v.superview; if let over = up { at.x -= over.bounds.minX; at.y -= over.bounds.minY } }
    return CGRect(origin: at, size: view.bounds.size)
  }
  #else
  private func place(_ view: UIView) -> CGRect { view.convert(view.bounds, to: window) }
  #endif

  // MARK: Export

  private func tree() -> [String: Any] {
    let covers = Covers.shown.map { cover -> [String: Any] in
      let r = cover.controller.view.convert(cover.controller.view.bounds, to: window), frame = [r.minX, r.minY, r.width, r.height]
      if let alert = cover as? Alert {
        return ["type": "alert", "id": alert.flex.id as Any, "text": alert.title, "value": alert.detail, "frame": frame, "children": alert.buttons.map { ["type": "button", "id": $0.id, "text": $0.title, "frame": frame, "children": [Any]()] }]
      }
      #if os(iOS)
      if let drawer = cover as? Drawer {
        return ["type": "drawer", "id": drawer.flex.id as Any, "value": Double(drawer.at) ?? drawer.at, "frame": frame, "children": drawer.content.subviews.compactMap(describe)]
      }
      #endif
      let pane = cover as! Pane
      return ["type": pane.kind, "id": pane.flex.id as Any, "text": pane.title, "frame": frame, "children": pane.content.subviews.compactMap(describe)]
    }
    let root = window.rootViewController!.view!
    return ["type": "window", "text": all(root).lazy.compactMap { $0 as? Page }.last?.title ?? "", "value": "", "enabled": [Any](), "frame": [0, 0, window.bounds.width, window.bounds.height], "children": root.subviews.compactMap(describe) + covers]
  }
  private func describe(_ view: UIView) -> [String: Any]? {
    guard let control = view as? Control, !view.isHidden, !(view is Cover), !control.flex.leaving else { return nil }
    let r = place(view), flex = control.flex
    var node: [String: Any] = ["type": flex.type, "frame": [r.minX, r.minY, r.width, r.height].map { ($0 * 10).rounded() / 10 }]
    node["id"] = flex.id
    #if os(tvOS)
    if view === focused { node["focused"] = true }
    #endif
    let box = view as? Box
    if box?.gated == true { node["enabled"] = !box!.off }
    if view.alpha < 1, box?.off != true { node["opacity"] = (view.alpha * 100).rounded() / 100 }
    var extra: [[String: Any]] = []
    switch control {
    case let label as Label:
      node["text"] = label.string
      if let lit = label.lit { node["value"] = lit }
      if label.natural(label.bounds.width).height > label.bounds.height + 1 { node["cut"] = true } // its own size: the system scales sheets
    case let select as Select: node["text"] = select.chosen; node["label"] = select.accessibilityLabel ?? ""; node["enabled"] = select.isEnabled
    case let toggle as Toggle: node["value"] = toggle.isOn; node["text"] = toggle.accessibilityLabel ?? ""; if !toggle.isEnabled { node["enabled"] = false }
    case let scroll as Scroll: node["value"] = scroll.revealed
    case let button as UIButton: node["text"] = button.configuration?.title ?? button.accessibilityLabel ?? ""; node["enabled"] = button.isEnabled
    case let slider as Slider: node["value"] = slider.value; node["text"] = slider.accessibilityLabel ?? ""
    case let picture as Picture: node["value"] = picture.shown
    case let field as Input: node["text"] = field is Secret ? "" : field.text ?? ""
    #if os(iOS)
    case let tabs as Tabs: extra = tabs.tabs.map { ["type": "tab-button", "id": $0.flex.id as Any, "text": $0.title, "value": $0 === tabs.current, "frame": node["frame"]!, "children": [Any]()] }
    #endif
    case let page as Page:
      node["text"] = page.title
      extra = (page.leading + page.actions).map { ["type": "toolbar-button", "id": $0.id, "text": $0.label, "enabled": !$0.off, "frame": node["frame"]!, "children": [Any]()] }
    case is Box: break
    #if os(iOS)
    case is Tab: break
    #endif
    default: node["label"] = view.accessibilityLabel
    }
    if flex.selectable { node["value"] = box?.chosen }
    if flex.handlers["onPress"] != nil || flex.handlers["onDoublePress"] != nil { node["pressable"] = true; if let s = view.accessibilityLabel { node["label"] = s } }
    #if os(iOS)
    if view is Tab { node["type"] = "tab"; node["id"] = nil }
    #endif
    node["children"] = showing(view).compactMap(describe) + extra
    return node
  }
}
#endif

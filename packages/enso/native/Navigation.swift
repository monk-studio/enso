// Tabs, pages and what covers them, matching src/phone.ts. JS holds lists; the system's view controllers follow them,
// and tell JS when the user went back or closed something by hand.
#if !os(macOS)
import JavaScriptCore
import UIKit

/// Fills the whole screen, under the status bar and all: what is in it keeps clear of those by itself
protocol Edged: Control {}
extension Edged { var edged: Bool { true } }

/// The system's view controller around a piece of UI
class Holder: UIViewController {
  let root = Root()
  init(_ content: Control? = nil, safe: Bool = false) {
    super.init(nibName: nil, bundle: nil)
    root.safe = safe
    if let content { root.addSubview(content) }
  }
  required init?(coder: NSCoder) { fatalError() }
  /// What shows wherever the content does not
  var paper = backdrop { didSet { root.backgroundColor = paper } }
  /// Draws its own header, so the system keeps no room for one: not at the top, and not in a column at the side as on an iPhone Duo
  var bare = false { didSet { root.bare = bare } }
  override func loadView() { root.backgroundColor = paper; view = root }
  #if os(iOS)
  @available(iOS 27.1, *)
  override var preferredVerticalBarBehavior: UIVerticalBarBehavior { bare ? .disabled : .automatic }
  /// Pages that fill it have the say. Those in a card at the side have not: the column is not theirs
  @available(iOS 27.1, *)
  override var childForPreferredVerticalBarBehavior: UIViewController? { filling }
  #endif
  private var filling: UIViewController? { children.last { ($0 as? UINavigationController)?.viewControllers.isEmpty != true && $0.view.convert($0.view.bounds, to: view).size == view.bounds.size } }
  private weak var filled: UIViewController?
  /// What scrolls under the bars: those shrink and blur along with it
  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    #if os(iOS)
    if filling !== filled { filled = filling; if #available(iOS 27.1, *) { setNeedsUpdateOfVerticalBarConfiguration() } }
    #endif
    let scroll = children.isEmpty ? Holder.scroller(in: root) : nil
    if contentScrollView(for: .top) !== scroll { setContentScrollView(scroll) }
  }
  override func contentScrollView(for edge: NSDirectionalRectEdge) -> UIScrollView? { children.last?.contentScrollView(for: edge) ?? super.contentScrollView(for: edge) }
  private static func scroller(in view: UIView) -> Scroll? {
    if view.isHidden { return nil }
    if let scroll = view as? Scroll, !scroll.sideways { return scroll }
    for child in view.subviews { if let found = scroller(in: child) { return found } }
    return nil
  }
}
private extension UIView {
  var nearest: UIViewController? { sequence(first: next, next: { $0?.next }).lazy.compactMap { $0 as? UIViewController }.first { _ in true } }
  /// Puts a view controller of the system's into this view
  func hold(_ controller: UIViewController) {
    guard window != nil, let parent = nearest, controller.parent !== parent else { return }
    controller.willMove(toParent: nil)
    controller.removeFromParent()
    parent.addChild(controller)
    controller.view.frame = bounds
    controller.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    addSubview(controller.view)
    controller.didMove(toParent: parent)
  }
}

// MARK: The whole screen

final class Screen: UIView, Edged, Wrapper {
  let content = Box(.overlay)
  var flex: Flex { content.flex }
  private var scheme = UIUserInterfaceStyle.unspecified, told: Bool?, edges: UIEdgeInsets?
  init() {
    super.init(frame: .zero)
    addSubview(content)
    registerForTraitChanges([UITraitHorizontalSizeClass.self, UITraitPreferredContentSizeCategory.self]) { (view: Screen, _) in view.tell() }
  }
  required init?(coder: NSCoder) { fatalError() }
  func set(_ key: String, _ value: Any) -> Bool {
    switch key {
    case "accent": let name = value as? String ?? ""; accentColor = namedAccents[name] ?? (name.hasPrefix("#") ? platformColor(name) : .systemBlue)
    case "scheme": scheme = ["light": .light, "dark": .dark][value as? String ?? ""] ?? .unspecified; window?.overrideUserInterfaceStyle = scheme
    case "awake": UIApplication.shared.isIdleTimerDisabled = value as? Bool ?? false
    default: return content.set(key, value)
    }
    return true
  }
  override func didMoveToWindow() {
    super.didMoveToWindow()
    window?.overrideUserInterfaceStyle = scheme
    window?.tintColor = windowTint
    tell()
  }
  override func safeAreaInsetsDidChange() { super.safeAreaInsetsDidChange(); tell() }
  func tell() {
    guard let window else { return }
    if let handler = flex.handlers["onEdges"], safeAreaInsets != edges {
      edges = safeAreaInsets
      handler(["top": Double(safeAreaInsets.top), "left": Double(safeAreaInsets.left), "bottom": Double(safeAreaInsets.bottom), "right": Double(safeAreaInsets.right)])
    }
    if let handler = flex.handlers["onScale"], TextScale.follow(window.traitCollection.preferredContentSizeCategory) {
      handler(TextScale.factor)
      for case let view? in [window.rootViewController?.view] + Covers.shown.map({ $0.controller.view }) {
        view.updateTraitsIfNeeded() // what is inside hears of the new size only after the screen does, and would go back to the old one
        TextScale.redraw(view)
      }
    }
    // Whether there is room for more than an iPhone shows
    let wide = window.traitCollection.horizontalSizeClass == .regular
    if let handler = flex.handlers["onWide"], wide != told { told = wide; handler(wide) }
  }
  func natural(_ maxWidth: CGFloat) -> CGSize { content.natural(maxWidth) }
}

// MARK: Tabs

#if os(iOS)

/// One tab. It takes no part in the layout around it: the system decides when and where it shows
final class Tab: UIView, Wrapper {
  let content = Box(.overlay)
  var flex: Flex { content.flex }
  private(set) var title = "", symbol = "", group = ""
  private(set) lazy var holder = Holder(self)
  private(set) lazy var item = UITab(title: title, image: UIImage(systemName: symbol), identifier: flex.id ?? "", viewControllerProvider: group.isEmpty ? { [unowned self] _ in holder } : nil)
  init() { super.init(frame: .zero); addSubview(content) }
  required init?(coder: NSCoder) { fatalError() }
  func set(_ key: String, _ value: Any) -> Bool {
    switch key {
    case "title": title = value as? String ?? ""; if flex.keeper != nil { item.title = title }
    case "symbol": symbol = value as? String ?? ""; if flex.keeper != nil { item.image = UIImage(systemName: symbol) }
    case "group": group = value as? String ?? ""
    default: return content.set(key, value)
    }
    return true
  }
  func natural(_ maxWidth: CGFloat) -> CGSize { content.natural(maxWidth) }
  /// The pages in it, if that is what it holds
  var stack: Stack? { content.subviews.lazy.compactMap { $0 as? Stack }.first }
}

/// The tabs under one heading of the sidebar. UIKit shows only the controller of what is at the top level, so this one shows whichever of its tabs is picked
final class Heading: UIViewController {
  private(set) lazy var item = UITabGroup(title: title ?? "", image: nil, identifier: "heading \(title ?? "")", children: []) { [unowned self] _ in self }
  init(_ title: String) { super.init(nibName: nil, bundle: nil); self.title = title }
  required init?(coder: NSCoder) { fatalError() }
  func show(_ tab: Tab) {
    let old = children.first, next = tab.holder
    if old === next { return }
    old?.willMove(toParent: nil); old?.view.removeFromSuperview(); old?.removeFromParent()
    addChild(next)
    next.view.frame = view.bounds
    next.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    view.addSubview(next.view)
    next.didMove(toParent: self)
  }
  override func contentScrollView(for edge: NSDirectionalRectEdge) -> UIScrollView? { children.first?.contentScrollView(for: edge) }
}

final class Accessory: UIView, Wrapper {
  let content = Box(.overlay), root = Root()
  var flex: Flex { content.flex }
  private(set) lazy var item = UITabAccessory(contentView: root)
  init() { super.init(frame: .zero); addSubview(content); root.addSubview(self) }
  required init?(coder: NSCoder) { fatalError() }
  func set(_ key: String, _ value: Any) -> Bool { content.set(key, value) }
  func natural(_ maxWidth: CGFloat) -> CGSize { content.natural(maxWidth) }
}

final class Tabs: UIView, Edged, Keeper, UITabBarControllerDelegate {
  let flex = Flex(), bar = UITabBarController()
  var kept: [Control] = []
  private var selected = "", shape = "", headings: [String: Heading] = [:]
  init() {
    super.init(frame: .zero)
    flex.grow = 1 // they take all the room there is, such as in a tall pane
    bar.delegate = self
    bar.mode = .tabSidebar
  }
  required init?(coder: NSCoder) { fatalError() }
  func set(_ key: String, _ value: Any) -> Bool {
    if key != "selected" { return false }
    selected = value as? String ?? ""
    changed()
    return true
  }
  func natural(_ maxWidth: CGFloat) -> CGSize { .zero }
  func changed() { setNeedsLayout() }
  override func didMoveToWindow() { super.didMoveToWindow(); hold(bar); changed() }
  override func layoutSubviews() { super.layoutSubviews(); catchUp() }

  var tabs: [Tab] { kept.compactMap { $0 as? Tab } }
  var current: Tab? { tabs.first { $0.flex.id == selected } }
  var accessory: Accessory? { kept.lazy.compactMap { $0 as? Accessory }.first { $0.flex.visible } }

  /// UIKit picks the first tab whenever it is given new ones, and says so as if a finger had done it
  private var catchingUp = false

  private func catchUp() {
    guard window != nil else { return }
    catchingUp = true
    defer { catchingUp = false }
    let next = tabs.map { "\($0.group)/\($0.flex.id ?? "")" }.joined(separator: " ")
    if next != shape {
      shape = next
      let old = headings
      headings = [:]
      var items: [UITab] = []
      for tab in tabs {
        if tab.group.isEmpty { items.append(tab.item); continue }
        if headings[tab.group] != nil { continue }
        let heading = old[tab.group] ?? Heading(tab.group)
        headings[tab.group] = heading
        heading.item.children = tabs.filter { $0.group == tab.group }.map(\.item)
        items.append(heading.item)
      }
      bar.setTabs(items, animated: false)
    }
    if let current { headings[current.group]?.show(current) }
    if let current, bar.selectedTab !== current.item { bar.selectedTab = current.item }
    if bar.bottomAccessory !== accessory?.item {
      bar.setBottomAccessory(accessory?.item, animated: UIView.areAnimationsEnabled)
      bar.tabBarMinimizeBehavior = accessory == nil ? .never : .onScrollDown
    }
  }
  func tabBarController(_ controller: UITabBarController, shouldSelectTab tab: UITab) -> Bool {
    // Tapping the tab one is on already leads back: to its first page, and there to the top
    if tab === current?.item { if let stack = current?.stack, !stack.toFirst() { stack.toTop() }; return false }
    return true
  }
  func tabBarController(_ controller: UITabBarController, didSelectTab tab: UITab, previousTab: UITab?) {
    guard !catchingUp, let picked = tabs.first(where: { $0.item === tab }), picked !== current else { return }
    pick(picked)
  }
  /// JS decides what is on screen: if it changes nothing, the old one comes back
  func pick(_ tab: Tab) { flex.handlers["onSelect"]?(tab.flex.id ?? ""); changed() }
}

#endif

// MARK: Pages

final class Stack: UIView, Edged, Keeper, UINavigationControllerDelegate {
  let flex = Flex(), nav = UINavigationController()
  var kept: [Control] = []
  init() { super.init(frame: .zero); flex.grow = 1; nav.delegate = self }
  required init?(coder: NSCoder) { fatalError() }
  func set(_ key: String, _ value: Any) -> Bool { false }
  func natural(_ maxWidth: CGFloat) -> CGSize { .zero }
  func changed() { setNeedsLayout() }
  override func didMoveToWindow() { super.didMoveToWindow(); hold(nav); changed() }
  override func layoutSubviews() { super.layoutSubviews(); catchUp() }
  var pages: [Page] { kept.compactMap { $0 as? Page } }

  private var asked = false
  private func catchUp() {
    guard window != nil else { return }
    // One change at a time: what comes in while a page is still moving waits until it has arrived
    if let moving = nav.transitionCoordinator {
      if !asked { asked = true; moving.animate(alongsideTransition: nil) { [weak self] _ in self?.asked = false; self?.changed() } }
      return
    }
    let have = nav.viewControllers, want = pages.map(\.holder), same = zip(have, want).prefix { $0 === $1 }.count
    if same == have.count, same == want.count { return }
    // A page that comes in while its drawer rises comes at once: halfway through, it would still have the height from before
    #if os(iOS)
    let rising = sequence(first: superview, next: { $0?.superview }).lazy.compactMap { ($0 as? Drawer.Inside)?.drawer }.first?.rising == true
    #else
    let rising = false
    #endif
    let animated = !have.isEmpty && !rising && UIView.areAnimationsEnabled
    if have.isEmpty { top(want.last, animated: false) }
    if same == have.count, want.count == same + 1 { nav.pushViewController(want[same], animated: animated) }
    else if same == want.count, same > 0 { nav.popToViewController(want[same - 1], animated: animated) }
    else { nav.setViewControllers(want, animated: animated && want.last !== have.last) }
  }
  func navigationController(_ nav: UINavigationController, willShow controller: UIViewController, animated: Bool) {
    top(controller, animated: animated)
  }
  #if os(iOS)
  private weak var usual: UIGestureRecognizerDelegate?
  /// Allows the swipe wherever there is a page to go back to
  private final class Swipes: NSObject, UIGestureRecognizerDelegate {
    unowned let nav: UINavigationController
    init(_ nav: UINavigationController) { self.nav = nav }
    func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool { nav.viewControllers.count > 1 && nav.transitionCoordinator == nil }
  }
  private lazy var swipes = Swipes(nav)
  #endif
  /// A page without a bar hides the system's. That also turns off going back with a swipe, so it is turned on again here
  private func top(_ controller: UIViewController?, animated: Bool) {
    let bare = (controller as? Holder)?.bare == true
    if nav.isNavigationBarHidden != bare { nav.setNavigationBarHidden(bare, animated: animated) }
    #if os(iOS)
    guard let edge = nav.interactivePopGestureRecognizer, let content = nav.interactiveContentPopGestureRecognizer else { return }
    if bare, edge.delegate !== swipes { usual = edge.delegate; edge.delegate = swipes; content.delegate = swipes }
    else if !bare, edge.delegate === swipes { edge.delegate = usual; content.delegate = usual }
    #endif
  }
  /// The user went back by hand. A swipe that was called off does not get here
  func navigationController(_ nav: UINavigationController, didShow controller: UIViewController, animated: Bool) {
    let left = nav.viewControllers.count
    if left < kept.count, zip(nav.viewControllers, pages).allSatisfy({ $0 === $1.holder }) {
      #if os(tvOS)
      Focus.back(to: pages[left - 1].content)
      #endif
      flex.handlers["onBack"]?(left)
    }
    changed()
  }
  /// Goes back to the first page; false if that is where it is
  func toFirst() -> Bool {
    if nav.viewControllers.count < 2 { return false }
    nav.popToRootViewController(animated: UIView.areAnimationsEnabled)
    return true
  }
  func toTop() {
    guard let scroll = nav.topViewController?.contentScrollView(for: .top) else { return }
    scroll.setContentOffset(CGPoint(x: 0, y: -scroll.adjustedContentInset.top), animated: UIView.areAnimationsEnabled)
  }
}

final class Page: UIView, Wrapper, Lists {
  let content = Box(.overlay)
  var flex: Flex { content.flex }
  private(set) lazy var holder = Holder(self)
  private var item: UINavigationItem { holder.navigationItem }
  private(set) var title = ""
  init() {
    super.init(frame: .zero)
    addSubview(content)
    #if os(iOS)
    item.backButtonDisplayMode = .minimal
    item.largeTitleDisplayMode = .never
    #endif
  }
  required init?(coder: NSCoder) { fatalError() }
  func set(_ key: String, _ value: Any) -> Bool {
    switch key {
    case "title": title = value as? String ?? ""; name()
    #if os(tvOS)
    case "titleColor":
      // The bar pays no attention to a color, so the title is a view of our own that looks the same otherwise
      let label = item.titleView as? UILabel ?? UILabel()
      label.font = .systemFont(ofSize: 57, weight: .bold)
      label.textColor = platformColor(value as? String ?? "label")
      item.titleView = label
      name()
    #endif
    #if os(iOS)
    case "subtitle": item.subtitle = value as? String
    #endif
    case "bare": holder.bare = value as? Bool ?? false
    case "background": holder.paper = platformColor(value as? String ?? "")
    default: return content.set(key, value)
    }
    return true
  }
  func natural(_ maxWidth: CGFloat) -> CGSize { content.natural(maxWidth) }
  private func name() {
    item.title = title
    if let label = item.titleView as? UILabel { label.text = title; label.sizeToFit() }
  }

  /// A button in the bar at the top
  struct Entry { let id: String, label: String, look: String, off: Bool, js: JSValue }
  private(set) var actions: [Entry] = [], leading: [Entry] = []
  func take(_ key: String, _ value: JSValue) -> Bool {
    guard key == "actions" || key == "leading" else { return false }
    let next = (0..<Int(value.objectForKeyedSubscript("length")?.toInt32() ?? 0)).map { i -> Entry in
      let js = value.atIndex(i)!, get = { (key: String) in js.objectForKeyedSubscript(key).flatMap { $0.isUndefined ? nil : $0.toString() } ?? "" }
      return Entry(id: get("id"), label: get("label"), look: ["symbol", "picture", "control"].map(get).joined(separator: "\n") + (get("main") == "true" ? "\nmain" : "\n") + (js.hasProperty("menu") ? "\nmenu" : ""), off: get("enabled") == "false", js: js)
    }
    defer { for (button, entry) in zip(key == "actions" ? (item.rightBarButtonItems ?? []).reversed() : item.leftBarButtonItems ?? [], next) { button.isEnabled = !entry.off } }
    let before = key == "actions" ? actions : leading, same = before.map { $0.id + $0.label + $0.look } == next.map { $0.id + $0.label + $0.look }
    if key == "actions" { actions = next } else { leading = next }
    if same { return true } // only the functions are new, and those are looked up when they are needed
    if key == "actions" { item.rightBarButtonItems = next.reversed().map(button) } else { item.leftBarButtonItems = next.map(button) }
    return true
  }
  func entry(_ id: String) -> Entry? { (actions + leading).first { $0.id == id } }
  private func button(_ entry: Entry) -> UIBarButtonItem {
    let part = entry.look.components(separatedBy: "\n"), id = entry.id, button: UIBarButtonItem
    if let make = Bridge.controls[part[2]] {
      let view = make()
      _ = view.set("label", entry.label)
      let size = view.natural(200)
      NSLayoutConstraint.activate([view.widthAnchor.constraint(equalToConstant: size.width), view.heightAnchor.constraint(equalToConstant: size.height)])
      button = UIBarButtonItem(customView: view)
    } else if part.count > 4 {
      button = UIBarButtonItem(image: UIImage(systemName: part[0]), menu: lateMenu { [weak self] in self?.entry(id)?.js.invokeMethod("menu", withArguments: []) })
    } else {
      button = UIBarButtonItem(image: UIImage(systemName: part[0]), primaryAction: UIAction(image: UIImage(systemName: part[0])) { [weak self] _ in self?.entry(id)?.js.invokeMethod("onPress", withArguments: []) })
    }
    if part[3] == "main" { button.style = .prominent }
    if !part[1].isEmpty {
      let side = 28.0
      ImageStore.shared.load(part[1], Int(side * 3), "bar \(part[1])") { [weak button] image in
        guard let image else { return }
        button?.image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { _ in
          UIBezierPath(ovalIn: CGRect(x: 0, y: 0, width: side, height: side)).addClip()
          UIImage(cgImage: image).draw(in: CGRect(x: 0, y: 0, width: side, height: side))
        }.withRenderingMode(.alwaysOriginal)
      }
    }
    button.accessibilityLabel = entry.label
    button.accessibilityIdentifier = id
    return button
  }
}

// MARK: What covers the screen

/// UIKit shows and closes one thing at a time, so this catches up with what JS wants step by step
protocol Cover: Control { var controller: UIViewController { get } }
extension Cover {
  func close() { Covers.wanted.removeAll { $0 === self }; Covers.soon() }
}
enum Covers {
  fileprivate(set) static var wanted: [Cover] = []
  private(set) static var shown: [Cover] = []
  private static var busy = false
  static var settled: Bool { !busy && wanted.count == shown.count && zip(wanted, shown).allSatisfy { $0 === $1 } }
  static func open(_ cover: Cover) { if !wanted.contains(where: { $0 === cover }) { wanted.append(cover); soon() } }
  static func soon() { DispatchQueue.main.async(execute: catchUp) }
  private static func catchUp() {
    if busy { return }
    let same = zip(wanted, shown).prefix { $0 === $1 }.count
    let moves = { (cover: Cover) in
      #if os(iOS)
      if cover is Drawer { return false }
      #endif
      return UIView.areAnimationsEnabled
    } // a drawer belongs to the screen, and is there with it
    let done = { busy = false; catchUp() }
    if shown.count > same {
      #if DRIVER
      Bridge.collect() // JS may give back what it closed before it is gone from the screen, or after; tests always have the former
      #endif
      let under = shown[same].controller.presentingViewController, animated = moves(shown[same])
      shown.removeLast(shown.count - same)
      guard let under else { return catchUp() }
      busy = true
      under.dismiss(animated: animated, completion: done)
    } else if wanted.count > same {
      let next = wanted[same]
      guard let from = shown.last?.controller ?? next.window?.rootViewController else { return }
      busy = true
      shown.append(next)
      from.present(next.controller, animated: moves(next), completion: done)
    }
  }
  /// The user closed it, and with it whatever it had opened
  static func gone(_ cover: Cover) {
    if let i = shown.firstIndex(where: { $0 === cover }) { shown.removeLast(shown.count - i) }
  }
}

final class Pane: UIView, Cover, Wrapper, UIAdaptivePresentationControllerDelegate {
  let content = Box(.column)
  var flex: Flex { content.flex }
  private(set) var kind = "sheet", title = "", bare = false, stays = false
  /// The content is drawn there; this view itself stays where JS put it and shows nothing
  /// On its way out it outlives the pane: the system moves it away after JS let go of it, and lays it out again when the keyboard goes too
  private final class Inside: UIView, Wrapper {
    let content: Box
    var edged = false
    var flex: Flex { content.flex }
    init(_ content: Box) { self.content = content; super.init(frame: .zero); addSubview(content) }
    required init?(coder: NSCoder) { fatalError() }
    func set(_ key: String, _ value: Any) -> Bool { false }
    func natural(_ maxWidth: CGFloat) -> CGSize { content.natural(maxWidth) }
  }
  private lazy var inside = Inside(content)
  private lazy var holder = Holder(inside, safe: kind == "sheet")
  #if os(tvOS)
  private(set) lazy var controller: UIViewController = {
    holder.modalPresentationStyle = .overFullScreen
    // Menu closes it. The system would do that by itself, without asking JS
    holder.view.addGestureRecognizer(Presses(hears: { [unowned self] in $0 == .menu && !deeper(content) }, tell: { [unowned self] _ in if !stays { asked() } }))
    return holder
  }()
  /// There is a page in it to go back from first
  private func deeper(_ view: UIView) -> Bool { (view as? Stack).map { $0.nav.viewControllers.count > 1 } ?? false || view.subviews.contains(where: deeper) }
  #else
  private(set) lazy var controller: UIViewController = {
    let controller: UIViewController
    if bare { controller = holder } else {
      controller = UINavigationController(rootViewController: holder)
      if !stays { holder.navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .close, primaryAction: UIAction { [weak self] _ in self?.asked() }) }
    }
    holder.title = title
    controller.modalPresentationStyle = kind == "cover" ? .overFullScreen : .formSheet
    controller.isModalInPresentation = stays
    controller.presentationController?.delegate = self
    if let sheet = controller.sheetPresentationController {
      sheet.prefersGrabberVisible = bare
      if kind == "sheet" {
        sheet.detents = [.custom { [tall] _ in tall.now }]
        holder.root.fit = { [weak self, weak controller, weak sheet] in
          guard let self, let controller, let sheet else { return }
          let next = wantedHeight()
          if abs(next - height) < 0.5 { return }
          height = next
          controller.preferredContentSize = CGSize(width: flex.width ?? 400, height: next)
          DispatchQueue.main.async { sheet.animateChanges { sheet.invalidateDetents() } }
        }
        height = wantedHeight()
        controller.preferredContentSize = CGSize(width: flex.width ?? 400, height: height)
      }
    }
    return controller
  }()
  /// As tall as the content, plus the title above it
  private var height: CGFloat { get { tall.now } set { tall.now = newValue } }
  private final class Tall { var now: CGFloat = 0 }
  private let tall = Tall()
  private func wantedHeight() -> CGFloat {
    let width = holder.viewIfLoaded?.window == nil ? min(flex.width ?? 400, window?.bounds.width ?? 400) : holder.root.bounds.width
    let content = flex.height ?? ceil(content.natural(width).height)
    return content + (bare ? 0 : holder.viewIfLoaded?.window == nil ? 60 : holder.root.safeAreaInsets.top)
  }
  #endif

  init() { super.init(frame: .zero); flex.detached = true; isHidden = true }
  required init?(coder: NSCoder) { fatalError() }
  func set(_ key: String, _ value: Any) -> Bool {
    switch key {
    case "kind": kind = value as? String ?? "sheet"
    case "title": title = value as? String ?? ""; if window != nil { holder.title = title }
    case "bare": bare = value as? Bool ?? false
    case "bleeds": inside.edged = value as? Bool ?? false
    case "stays": stays = value as? Bool ?? false; if window != nil { controller.isModalInPresentation = stays }
    default: return content.set(key, value)
    }
    return true
  }
  func natural(_ maxWidth: CGFloat) -> CGSize { .zero }
  override func didMoveToWindow() { super.didMoveToWindow(); if window != nil { Covers.open(self) } }
  /// JS decides whether it closes
  func asked() { flex.handlers["onClose"]?(NSNull()) }
  func presentationControllerDidDismiss(_ presentation: UIPresentationController) {
    Covers.gone(self)
    asked()
    Covers.soon() // if JS keeps it all the same, it comes back
  }
}

#if os(iOS)
/// A sheet that is part of the screen: it rests at one of a few heights and never goes away, and what is behind it stays within reach
final class Drawer: UIView, Cover, Wrapper, UISheetPresentationControllerDelegate {
  let content = Box(.overlay)
  var flex: Flex { content.flex }
  /// The content is drawn there; this view itself stays where JS put it and shows nothing
  final class Inside: UIView, Edged, Wrapper {
    private(set) weak var drawer: Drawer?
    let content: Box
    var flex: Flex { content.flex }
    init(_ drawer: Drawer) { self.drawer = drawer; content = drawer.content; super.init(frame: .zero); addSubview(content) }
    required init?(coder: NSCoder) { fatalError() }
    func set(_ key: String, _ value: Any) -> Bool { false }
    func natural(_ maxWidth: CGFloat) -> CGSize { content.natural(maxWidth) }
  }
  private lazy var holder = Holder(Inside(self))
  /// A height is a number, "medium" or "large"; written out, it is also its name
  private(set) var heights: [Any] = []
  private(set) var at = ""
  private var behind = ""
  private typealias Name = UISheetPresentationController.Detent.Identifier
  private static func name(_ height: String) -> Name { height == "medium" ? .medium : height == "large" ? .large : Name(height) }
  private static func said(_ height: Any) -> String { height as? String ?? "\(Int(number(height)))" }
  private(set) lazy var controller: UIViewController = {
    holder.modalPresentationStyle = .pageSheet
    holder.isModalInPresentation = true
    // The system asks before the pages are in place, and what it then keeps free at the side it does not give back
    holder.bare = Drawer.pages(in: content)?.last?.holder.bare ?? false
    let sheet = holder.sheetPresentationController!
    sheet.delegate = self
    sheet.detents = heights.map { height in
      switch Drawer.said(height) {
      case "medium": return .medium()
      case "large": return .large()
      case let name: return .custom(identifier: Name(name)) { _ in number(height) }
      }
    }
    sheet.selectedDetentIdentifier = Drawer.name(at)
    sheet.largestUndimmedDetentIdentifier = behind.isEmpty ? nil : Drawer.name(behind)
    sheet.prefersGrabberVisible = true
    return holder
  }()

  private static func pages(in view: UIView) -> [Page]? { (view as? Stack)?.pages ?? view.subviews.lazy.compactMap { pages(in: $0) }.first }

  init() { super.init(frame: .zero); flex.detached = true; isHidden = true }
  required init?(coder: NSCoder) { fatalError() }
  func set(_ key: String, _ value: Any) -> Bool {
    switch key {
    case "heights": heights = value as? [Any] ?? []
    case "at": move(to: Drawer.said(value))
    case "behind": behind = Drawer.said(value)
    case "background": holder.paper = platformColor(value as? String ?? "")
    default: return content.set(key, value)
    }
    return true
  }
  func natural(_ maxWidth: CGFloat) -> CGSize { .zero }
  override func didMoveToWindow() { super.didMoveToWindow(); if window != nil { Covers.open(self) } }

  private var rose = -1.0
  /// JS has only just sent it higher
  var rising: Bool { CACurrentMediaTime() - rose < 0.1 }
  private func place(_ height: String) -> Int { heights.firstIndex { Drawer.said($0) == height } ?? 0 }
  private func move(to next: String) {
    if next == at { return }
    let up = !at.isEmpty && place(next) > place(at)
    at = next
    guard window != nil, let sheet = holder.sheetPresentationController, holder.presentingViewController != nil else { return }
    if up { rose = CACurrentMediaTime() }
    let go = { sheet.selectedDetentIdentifier = Drawer.name(next) }
    if UIView.areAnimationsEnabled { sheet.animateChanges(go) } else { go() }
  }
  /// The user let go of it at another height
  func sheetPresentationControllerDidChangeSelectedDetentIdentifier(_ sheet: UISheetPresentationController) {
    guard let height = heights.first(where: { Drawer.name(Drawer.said($0)) == sheet.selectedDetentIdentifier }) else { return }
    at = Drawer.said(height)
    flex.handlers["onMove"]?(height)
  }
  /// What dragging it there does; tests cannot drag the system's sheet
  func drag(to height: String) -> Bool {
    guard heights.contains(where: { Drawer.said($0) == height }), let sheet = holder.sheetPresentationController else { return false }
    sheet.selectedDetentIdentifier = Drawer.name(height)
    sheetPresentationControllerDidChangeSelectedDetentIdentifier(sheet)
    return true
  }
  /// Nothing behind it can be touched when it is this high
  var covering: Bool { behind.isEmpty || place(at) > place(behind) }
}

#endif

/// The system's own question
final class Alert: UIView, Cover, Lists {
  let flex = Flex()
  private(set) var title = "", detail = "", buttons: [(id: String, title: String, kind: String, js: JSValue)] = []
  private(set) lazy var controller: UIViewController = {
    let alert = UIAlertController(title: title, message: detail.isEmpty ? nil : detail, preferredStyle: .alert)
    for (i, button) in buttons.enumerated() {
      alert.addAction(UIAlertAction(title: button.title, style: ["cancel": .cancel, "destructive": .destructive][button.kind] ?? .default) { [weak self] _ in self?.picked(i) })
    }
    return alert
  }()
  init() { super.init(frame: .zero); flex.detached = true; isHidden = true }
  required init?(coder: NSCoder) { fatalError() }
  func set(_ key: String, _ value: Any) -> Bool {
    switch key {
    case "title": title = value as? String ?? ""
    case "detail": detail = value as? String ?? ""
    default: return false
    }
    return true
  }
  func take(_ key: String, _ value: JSValue) -> Bool {
    if key != "buttons" { return false }
    buttons = (0..<Int(value.objectForKeyedSubscript("length")?.toInt32() ?? 0)).map { i in
      let js = value.atIndex(i)!, get = { (key: String) in js.objectForKeyedSubscript(key).flatMap { $0.isUndefined ? nil : $0.toString() } ?? "" }
      return (get("id"), get("title"), get("kind"), js)
    }
    return true
  }
  private func picked(_ i: Int) {
    Covers.gone(self)
    buttons[i].js.invokeMethod("onPress", withArguments: [])
    Covers.soon()
  }
  /// What a tap on this button does; tests cannot tap the system's own window
  func press(_ i: Int) { controller.dismiss(animated: false) { self.picked(i) } }
  func natural(_ maxWidth: CGFloat) -> CGSize { .zero }
  override func didMoveToWindow() { super.didMoveToWindow(); if window != nil { Covers.open(self) } }
}
#endif

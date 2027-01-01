// Starts a native app: a window on the Mac, a scene on iOS, with app.js in it.
// main.swift says only what is particular to the app. One that needs more, such as a sidebar, can start a Bridge itself.

#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Gives JS the functions of an app
final class Expose {
  fileprivate(set) var all: [(name: String, block: Any)] = []
  fileprivate(set) var early: [String] = []
  /// Runs on the main thread, whenever JS calls it
  func callAsFunction(_ name: String, _ block: Any) { all.append((name, block)) }
  /// Runs right away, on whatever thread JS is on: while the app starts, that is not the main one
  func atOnce(_ name: String, _ block: Any) { early.append(name); self(name, block) }
}

struct EnsoApp {
  /// The Mac window's size the first time; after that it opens the way it was left
  var size = CGSize(width: 880, height: 600)
  var minSize = CGSize(width: 340, height: 300)
  /// On the Mac, content runs up to the window's top edge, behind its three buttons, and no title is shown. For a window with a `sidebar`: what lies under the buttons takes belowToolbar
  var edgeToEdge = false
  /// Where error reports go. Without an address they stay on the device
  var server: URL?
  /// Controls the app adds itself, for custom("name") in TypeScript: type name → how to make one
  var controls: [String: () -> Control] = [:]
  /// Functions the app adds itself for JS: `expose("name", block)`. They always run on the main thread. JS starts before there is a window, and what it asks for
  /// until then is done once there is one. So a block that JS needs an answer from that early has to be exposed with `expose.atOnce`, and be able to work on any thread
  var extend: (_ expose: Expose) -> Void = { _ in }
  /// For tests on the real app: name → reads what is really the case right now
  var facts: [String: () -> Any] = [:]

  /// UIKit makes the delegates itself, so they look here
  fileprivate static var running: EnsoApp!

  /// Does not return until the app quits
  func run() {
    Faults.start(server: server)
    EnsoApp.running = self
    #if os(macOS)
    let app = NSApplication.shared, delegate = MacDelegate()
    app.setActivationPolicy(MacDelegate.quiet ? .accessory : .regular)
    app.delegate = delegate
    app.mainMenu = EnsoApp.mainMenu()
    withExtendedLifetime(delegate) { app.run() }
    #else
    SceneDelegate.bridge.controls = controls
    SceneDelegate.bridge.startAhead(script: { script }, extend: extend)
    _ = UIApplicationMain(CommandLine.argc, CommandLine.unsafeArgv, nil, NSStringFromClass(PhoneDelegate.self))
    #endif
  }

  private var script: URL {
    guard let script = Bundle.main.url(forResource: "app", withExtension: "js") else { fatalError("app.js is not in the app: the step that bundles the TypeScript has not run") }
    return script
  }
  #if os(macOS)
  fileprivate func start(_ bridge: Bridge) {
    bridge.controls = controls
    try! bridge.start(script: script, extend: extend)
  }
  #endif
}

// Inside EnsoApp, so that none of these names is taken away from the app
extension EnsoApp {
  #if os(macOS)
  fileprivate final class MacDelegate: NSObject, NSApplicationDelegate {
    /// Test builds stay out of the way of whoever is at this Mac; HANDS_ON asks them to take over
    #if DRIVER
    static let quiet = ProcessInfo.processInfo.environment["HANDS_ON"] == nil
    private var driver: Driver?
    #else
    static let quiet = false
    #endif
    func application(_ app: NSApplication, open urls: [URL]) { urls.forEach(Links.arrive) }
    func application(_ app: NSApplication, continue activity: NSUserActivity, restorationHandler: @escaping ([any NSUserActivityRestoring]) -> Void) -> Bool {
      guard let url = activity.webpageURL else { return false }
      Links.arrive(url)
      return true
    }
    private let bridge = Bridge()
    private let window = MainWindow(
      contentRect: CGRect(origin: .zero, size: EnsoApp.running.size),
      styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)

    func applicationDidFinishLaunching(_ note: Notification) {
      window.title = EnsoApp.name
      window.edgeToEdge = EnsoApp.running.edgeToEdge
      window.contentMinSize = EnsoApp.running.minSize
      window.contentView = bridge.root
      window.center()
      Chrome.window = window
      EnsoApp.running.start(bridge)
      #if DRIVER
      window.orderFrontRegardless()
      if !MacDelegate.quiet { NSApp.activate() }
      driver = Driver(window, [bridge.root])
      driver!.facts = EnsoApp.running.facts
      driver!.start()
      #else
      window.setFrameAutosaveName("main")
      window.makeKeyAndOrderFront(nil)
      NSApp.activate()
      #endif
    }
    func applicationShouldTerminate(_ app: NSApplication) -> NSApplication.TerminateReply {
      bridge.quit { app.reply(toApplicationShouldTerminate: true) }
      return .terminateLater
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { true }
    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }
    func applicationDockMenu(_ app: NSApplication) -> NSMenu? { Chrome.current.flatMap { contextMenu($0.flex) } }
  }

  private static let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as! String

  /// The menus every Mac app has. The app's own commands come from TypeScript, through `menus` of `chrome`
  private static func mainMenu() -> NSMenu {
    let bar = NSMenu(), say = { (english: String) in Words.say(english, name) }
    typealias Item = (title: String, action: Selector, key: String, with: NSEvent.ModifierFlags)
    func add(_ name: String, _ items: [Item?]) -> NSMenu {
      let holder = bar.addItem(withTitle: say(name), action: nil, keyEquivalent: ""), menu = NSMenu(title: say(name))
      holder.identifier = .init(name)
      holder.submenu = menu
      for item in items {
        guard let item else { menu.addItem(.separator()); continue }
        menu.addItem(withTitle: say(item.title), action: item.action, keyEquivalent: item.key).keyEquivalentModifierMask = item.with
      }
      return menu
    }
    let main = add(name, [
      ("About %@", #selector(NSApplication.orderFrontStandardAboutPanel(_:)), "", []), nil, nil,
      ("Hide %@", #selector(NSApplication.hide), "h", .command), ("Hide Others", #selector(NSApplication.hideOtherApplications), "h", [.command, .option]),
      ("Show All", #selector(NSApplication.unhideAllApplications), "", []), nil, ("Quit %@", #selector(NSApplication.terminate), "q", .command),
    ])
    let services = NSMenuItem(title: say("Services"), action: nil, keyEquivalent: "")
    services.submenu = NSMenu(title: services.title)
    NSApp.servicesMenu = services.submenu
    main.insertItem(services, at: 2)
    _ = add("Edit", [
      ("Undo", Selector(("undo:")), "z", .command), ("Redo", Selector(("redo:")), "z", [.command, .shift]), nil,
      ("Cut", #selector(NSText.cut), "x", .command), ("Copy", #selector(NSText.copy(_:)), "c", .command),
      ("Paste", #selector(NSText.paste), "v", .command), ("Select All", #selector(NSText.selectAll), "a", .command),
    ])
    NSApp.windowsMenu = add("Window", [
      ("Close", #selector(NSWindow.performClose), "w", .command), ("Minimize", #selector(NSWindow.performMiniaturize), "m", .command),
      ("Zoom", #selector(NSWindow.performZoom), "", []), ("Enter Full Screen", #selector(NSWindow.toggleFullScreen), "f", [.control, .command]), nil,
      ("Bring All to Front", #selector(NSApplication.arrangeInFront), "", []),
    ])
    return bar
  }
  #else
  fileprivate final class PhoneDelegate: UIResponder, UIApplicationDelegate {
    /// iOS remembers a scene, and which class looks after it, across updates. After an update from a version that was not made with Enso it goes on asking for that class and never calls the function below: the app would run and show nothing
    func application(_ app: UIApplication, willFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
      for case let former? in app.openSessions.map(\.configuration.delegateClass) where former != SceneDelegate.self { SceneDelegate.succeed(former) }
      return true
    }
    func application(_ app: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
      let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
      configuration.delegateClass = SceneDelegate.self
      return configuration
    }
  }

  fileprivate final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    /// Belongs to the app rather than to the scene: iOS takes a scene away when it needs the memory, and what plays in the background has to go on
    static let bridge = Bridge()
    private static var started = false
    private var bridge: Bridge { SceneDelegate.bridge }
    #if DRIVER
    private static var driver: Driver?
    #endif

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
      let window = UIWindow(windowScene: scene as! UIWindowScene)
      window.rootViewController = Home(bridge.root)
      window.makeKeyAndVisible()
      window.tintColor = windowTint
      self.window = window
      follow(options.urlContexts, options.userActivities)
      if SceneDelegate.started { return }
      SceneDelegate.started = true
      Keyboard.start()
      #if os(tvOS)
      Focus.start()
      #endif
      bridge.arrive()
      #if DRIVER
      SceneDelegate.driver = Driver(window, EnsoApp.running.facts)
      SceneDelegate.driver!.start()
      #endif
    }
    /// Takes over the scenes that iOS still gives to `former`. That a scene connected is also announced, but without the address it was opened with
    static func succeed(_ former: AnyClass) {
      let connect: @convention(block) (AnyObject, UIScene, UISceneSession, UIScene.ConnectionOptions) -> Void = { _, scene, session, options in
        let delegate = SceneDelegate()
        scene.delegate = delegate
        delegate.scene(scene, willConnectTo: session, options: options)
      }
      class_replaceMethod(former, #selector(UISceneDelegate.scene(_:willConnectTo:options:)), imp_implementationWithBlock(connect), "v@:@@@")
    }
    /// Someone opened an address that belongs to the app: one of its website's, or one with a scheme of its own
    private func follow(_ contexts: Set<UIOpenURLContext>, _ activities: Set<NSUserActivity>) {
      for url in contexts.map(\.url) + activities.filter({ $0.activityType == NSUserActivityTypeBrowsingWeb }).compactMap(\.webpageURL) { Links.arrive(url) }
    }
    func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) { follow(contexts, []) }
    func scene(_ scene: UIScene, continue activity: NSUserActivity) { follow([], [activity]) }
    /// From here on the app can be ended at any moment, without a word
    func sceneDidEnterBackground(_ scene: UIScene) {
      let app = UIApplication.shared
      var task = UIBackgroundTaskIdentifier.invalid
      let done = { app.endBackgroundTask(task) }
      task = app.beginBackgroundTask(expirationHandler: done)
      bridge.rest(done)
    }
  }
  private final class Home: UIViewController {
    private let root: Root
    init(_ root: Root) { self.root = root; super.init(nibName: nil, bundle: nil) }
    required init?(coder: NSCoder) { fatalError() }
    override func loadView() {
      root.removeFromSuperview()
      root.safe = true
      root.backgroundColor = backdrop
      view = root
    }
  }
  #endif
}

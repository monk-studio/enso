import Foundation
#if os(macOS)
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
  let bridge = Bridge()
  let window = NSWindow(
    contentRect: CGRect(x: 0, y: 0, width: 440, height: 520),
    styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)

  func applicationDidFinishLaunching(_ note: Notification) {
    window.title = "Tasks"
    window.contentMinSize = CGSize(width: 340, height: 300)
    window.contentView = bridge.root
    window.center()
    try! bridge.start(script: Bundle.main.url(forResource: "app", withExtension: "js")!)
    #if SELFTEST
    window.orderFrontRegardless()
    selfTest(window)
    #else
    window.makeKeyAndOrderFront(nil)
    NSApp.activate()
    #endif
  }
  func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { true }
}

func menu() -> NSMenu {
  let bar = NSMenu()
  func add(_ title: String, _ items: [(String, Selector, String)]) {
    let sub = NSMenu(title: title)
    for (name, action, key) in items { sub.addItem(withTitle: name, action: action, keyEquivalent: key) }
    bar.addItem(withTitle: title, action: nil, keyEquivalent: "").submenu = sub
  }
  add("Tasks", [("Quit", #selector(NSApplication.terminate), "q")])
  add("Edit", [
    ("Undo", Selector(("undo:")), "z"), ("Cut", #selector(NSText.cut), "x"), ("Copy", #selector(NSText.copy(_:)), "c"),
    ("Paste", #selector(NSText.paste), "v"), ("Select All", #selector(NSText.selectAll), "a"),
  ])
  return bar
}

let delegate = AppDelegate()
NSApplication.shared.setActivationPolicy(.regular)
NSApplication.shared.delegate = delegate
NSApplication.shared.mainMenu = menu()
NSApplication.shared.run()
#else
import UIKit

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
  var window: UIWindow?
  let bridge = Bridge()

  func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
    let window = UIWindow(windowScene: scene as! UIWindowScene)
    let controller = UIViewController()
    let view = controller.view!, root = bridge.root
    view.backgroundColor = .systemBackground
    root.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(root)
    NSLayoutConstraint.activate([
      root.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
      root.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
      root.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
      root.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
    ])
    window.rootViewController = controller
    window.makeKeyAndVisible()
    self.window = window
    try! bridge.start(script: Bundle.main.url(forResource: "app", withExtension: "js")!)
  }
}

final class AppDelegate: UIResponder, UIApplicationDelegate {
  func application(_ app: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
    let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
    configuration.delegateClass = SceneDelegate.self
    return configuration
  }
}

UIApplicationMain(CommandLine.argc, CommandLine.unsafeArgv, nil, NSStringFromClass(AppDelegate.self))
#endif

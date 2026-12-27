import AppKit

/// Breaks in Swift, each its own way. Not inlined, to see that the function is named in the report
@inline(never) func breakSwift(_ how: String) {
  switch how {
  case "cast": let anything: Any = 3; print(anything as! String)
  case "memory": UnsafeMutablePointer<Int>(bitPattern: 16)!.pointee = 1
  case "stack": print(deeper(1))
  case "abort": abort()
  case "thread": Thread.detachNewThread { let none: [Int] = []; print(none[Int(getpid())]) }
  case "uncaught": Thread.detachNewThread { NSException(name: .rangeException, reason: "no one catches this", userInfo: nil).raise() }
  case "exception": perform()
  default: break
  }
}
@inline(never) func deeper(_ n: Int) -> Int { n == 0 ? 0 : deeper(n + 1) + 1 }
/// AppKit catches what is raised inside its event loop
func perform() { NSApp.perform(Selector(("nobodyKnowsThis")), with: nil, afterDelay: 0) }

final class AppDelegate: NSObject, NSApplicationDelegate {
  let bridge = Bridge()
  let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.titled], backing: .buffered, defer: true)

  func applicationDidFinishLaunching(_ note: Notification) {
    let env = ProcessInfo.processInfo.environment
    window.contentView = bridge.root // never shown
    try! bridge.start(script: Bundle.main.url(forResource: "app", withExtension: "js")!)
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
      breakSwift(env["BREAK"] ?? "")
      if env["BREAK"] == "js" { for id in ["event", "deep", "task"] { self.press(id, in: self.bridge.root) } }
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { NSApp.terminate(nil) }
  }
  private func press(_ id: String, in view: NSView) {
    if let control = view as? Control, control.flex.id == id { (view as? Button)?.performClick(nil) }
    view.subviews.forEach { press(id, in: $0) }
  }
}

Faults.start(server: ProcessInfo.processInfo.environment["SERVER"].flatMap(URL.init))
let delegate = AppDelegate()
NSApplication.shared.setActivationPolicy(.prohibited)
NSApplication.shared.delegate = delegate
NSApplication.shared.run()

// Compiled only into the self-test build: operates real controls like a user, checks the results and saves screenshots.
#if SELFTEST && os(macOS)
import AppKit

private func all<T: NSView>(_ type: T.Type, _ view: NSView) -> [T] {
  (view as? T).map { [$0] } ?? view.subviews.flatMap { all(type, $0) }
}

func selfTest(_ window: NSWindow) {
  let root = window.contentView!
  func texts() -> String { all(Label.self, root).map(\.string).joined(separator: "|") }
  func button(_ title: String) -> Button { all(Button.self, root).first { $0.title == title }! }
  func type(_ s: String) {
    let input = all(Input.self, root)[0]
    window.makeFirstResponder(input)
    (input.currentEditor() as! NSTextView).insertText(s, replacementRange: NSRange(location: NSNotFound, length: 0))
  }
  func check(_ name: String, _ ok: Bool) { print(ok ? "pass" : "FAIL", name, ok ? "" : texts()) }
  func snapshot(_ name: String) {
    let dir = ProcessInfo.processInfo.environment["SHOTS"]!
    let shot = Process()
    shot.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    shot.arguments = ["-x", "-o", "-l\(window.windowNumber)", "\(dir)/\(name).png"]
    try! shot.run()
    shot.waitUntilExit()
  }
  let long = "A very long task, to check that native text wraps properly instead of being cut off or pushing the window wider"
  var steps: [(Double, () -> Void)] = [
    (0.3, { check("empty list message", texts().contains("No tasks yet")); check("button disabled while the input is empty", !button("Add").isEnabled) }),
    (0.1, { type("Buy milk") }),
    (0.1, { check("button enabled after typing", button("Add").isEnabled); button("Add").performClick(nil) }),
    (0.1, { check("task added", texts().contains("Buy milk") && texts().contains("1 left")); check("input cleared", all(Input.self, root)[0].stringValue == "") }),
    (0.1, { type(long); (window.firstResponder as! NSTextView).doCommand(by: #selector(NSResponder.insertNewline)) }),
    (0.1, { check("Return adds a task", texts().contains(long)); type("Write report"); button("Add").performClick(nil) }),
    (0.1, { all(Toggle.self, root)[0].performClick(nil) }),
    (0.1, { check("count after completing one", texts().contains("2 left")); button("Show Open").performClick(nil) }),
    (0.1, { check("filter", !texts().contains("Buy milk")); button("Show All").performClick(nil) }),
    (0.1, { check("filter off again, order unchanged", texts().range(of: "Buy milk")!.lowerBound < texts().range(of: "Write report")!.lowerBound) }),
    (1.2, { check("saved automatically", Disk.shared.load("tasks")?.contains("Write report") == true && texts().contains("Saved")); snapshot("mac") }),
    (0.1, { let t = texts(); DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) { check("clock is running", t != texts()) } }),
    (1.6, { all(Button.self, root).last { $0.title == "Delete" }!.performClick(nil) }),
    (0.1, { check("task deleted", !texts().contains("Write report")); window.appearance = NSAppearance(named: .aqua); window.setContentSize(CGSize(width: 340, height: 360)) }),
    (0.3, { snapshot("mac-light-narrow"); exit(0) }),
  ]
  func next() {
    guard !steps.isEmpty else { return }
    let (wait, run) = steps.removeFirst()
    DispatchQueue.main.asyncAfter(deadline: .now() + wait) { run(); next() }
  }
  next()
}
#endif

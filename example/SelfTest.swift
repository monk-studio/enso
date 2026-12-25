// 只在自测构建里编译：像用户一样操作真实控件，检查结果并存一张截图。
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
  func check(_ name: String, _ ok: Bool) { print(ok ? "通过" : "失败", name, ok ? "" : texts()) }
  func snapshot(_ name: String) {
    let dir = ProcessInfo.processInfo.environment["SHOTS"]!
    let shot = Process()
    shot.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    shot.arguments = ["-x", "-o", "-l\(window.windowNumber)", "\(dir)/\(name).png"]
    try! shot.run()
    shot.waitUntilExit()
  }
  let long = "一条很长的任务，用来检查文字会不会在原生端正确换行，而不是被截断或者撑破窗口"
  var steps: [(Double, () -> Void)] = [
    (0.3, { check("空列表提示", texts().contains("没有任务")); check("空输入时按钮禁用", !button("添加").isEnabled) }),
    (0.1, { type("买牛奶") }),
    (0.1, { check("输入后按钮可用", button("添加").isEnabled); button("添加").performClick(nil) }),
    (0.1, { check("已添加", texts().contains("买牛奶") && texts().contains("剩 1 件")); check("输入框清空", all(Input.self, root)[0].stringValue == "") }),
    (0.1, { type(long); (window.firstResponder as! NSTextView).doCommand(by: #selector(NSResponder.insertNewline)) }),
    (0.1, { check("回车添加", texts().contains(long)); type("写周报"); button("添加").performClick(nil) }),
    (0.1, { all(Toggle.self, root)[0].performClick(nil) }),
    (0.1, { check("完成后计数", texts().contains("剩 2 件")); button("只看未完成").performClick(nil) }),
    (0.1, { check("过滤", !texts().contains("买牛奶")); button("显示全部").performClick(nil) }),
    (0.1, { check("过滤恢复且顺序不变", texts().range(of: "买牛奶")!.lowerBound < texts().range(of: "写周报")!.lowerBound) }),
    (1.2, { check("自动保存", Disk.shared.load("tasks")?.contains("写周报") == true && texts().contains("已保存")); snapshot("mac") }),
    (0.1, { let t = texts(); DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) { check("时钟在走", t != texts()) } }),
    (1.6, { all(Button.self, root).last { $0.title == "删除" }!.performClick(nil) }),
    (0.1, { check("删除", !texts().contains("写周报")); window.appearance = NSAppearance(named: .aqua); window.setContentSize(CGSize(width: 340, height: 360)) }),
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

import Foundation

// JS calls both while it starts. It needs the answer of the first right away, and the second belongs to the main thread
let upper: @convention(block) (String) -> String = { $0.uppercased() }
var toldOnMain: [Bool] = []
let tell: @convention(block) () -> Void = { let main = Thread.isMainThread; DispatchQueue.main.async { toldOnMain.append(main) } }
EnsoApp(size: CGSize(width: 440, height: 520), edgeToEdge: ProcessInfo.processInfo.environment["DEMO"] == "window", extend: { $0.atOnce("upper", upper); $0("tell", tell) }, facts: ["toldOnMain": { toldOnMain }]).run()

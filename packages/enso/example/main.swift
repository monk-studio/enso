import Foundation

let upper: @convention(block) (String) -> String = { $0.uppercased() }
EnsoApp(size: CGSize(width: 440, height: 520), edgeToEdge: ProcessInfo.processInfo.environment["DEMO"] == "window", extend: { $0("upper", upper) }).run()

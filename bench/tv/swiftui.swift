import SwiftUI

struct Tile: ButtonStyle {
  let song: Song
  @Environment(\.isFocused) private var focused
  func makeBody(configuration: Configuration) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(song.title).font(.system(size: 29, weight: .semibold)).lineLimit(1)
      Text(song.artist).font(.system(size: 23)).opacity(0.7).lineLimit(1)
    }
    .foregroundStyle(.white).padding(24)
    .frame(width: 410, height: 240, alignment: .bottomLeading)
    .background(Color(hex: song.color), in: .rect(cornerRadius: 20))
    .shadow(color: .black.opacity(focused ? 0.35 : 0), radius: 20, y: 16)
    .scaleEffect(focused && !configuration.isPressed ? 1.07 : 1)
    .zIndex(focused ? 1 : 0)
    .animation(.easeOut(duration: 0.2), value: focused)
  }
}

extension Color {
  init(hex: UInt32) { self.init(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255) }
}

struct GridApp: App {
  let all = songs()
  init() { Probe.start() }
  var body: some Scene {
    WindowGroup {
      ScrollView {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(410), spacing: 40), count: 4), spacing: 40) {
          ForEach(all) { song in Button {} label: { EmptyView() }.buttonStyle(Tile(song: song)) }
        }
      }
      .background(.black)
    }
  }
}

GridApp.main()

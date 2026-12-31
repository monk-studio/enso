import SwiftUI

struct Row: View {
  let song: Song
  var body: some View {
    HStack(spacing: 12) {
      Text(song.letter).font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
        .frame(width: 44, height: 44).background(Color(hex: song.color), in: .rect(cornerRadius: 8))
      VStack(alignment: .leading, spacing: 2) {
        Text(song.title).font(.system(size: 17)).lineLimit(1)
        Text(song.artist).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1)
      }
      Spacer(minLength: 0)
      Text(song.time).font(.system(size: 13)).foregroundStyle(.secondary)
    }
    .padding(.horizontal, 16).frame(height: 64)
  }
}

extension Color {
  init(hex: UInt32) { self.init(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255) }
}

struct ListApp: App {
  let all = songs()
  init() { Probe.start() }
  var body: some Scene {
    WindowGroup {
      List(all) { song in
        Row(song: song).listRowInsets(EdgeInsets()).listRowSeparator(.hidden)
      }
      .listStyle(.plain).environment(\.defaultMinListRowHeight, 64)
    }
  }
}

ListApp.main()

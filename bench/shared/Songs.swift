// The 10,000 rows. songs.ts makes the same ones

struct Song: Identifiable {
  let id: Int, title: String, artist: String, time: String, letter: String, color: UInt32
}

private let first = ["Quiet", "Golden", "Broken", "Distant", "Electric", "Hidden", "Midnight", "Paper", "Silver", "Velvet", "Winter", "Hollow", "Burning", "Gentle", "Lonely", "Crystal"]
private let second = ["River", "Garden", "Signal", "Harbor", "Mirror", "Window", "Engine", "Forest", "Letter", "Ocean", "Shadow", "Summer", "Thunder", "Valley", "Lantern", "Circle"]
private let artists = ["Nora Lind", "The Tall Pines", "Kei Morita", "Blue Hour", "Santiago Vale", "Paper Boats", "Ida & the Moon", "Low Tide", "Marcus Field", "Ghost Kitchen", "Amara Osei"]
private let colors: [UInt32] = [0xE4572E, 0x17BEBB, 0xB8860B, 0x2E282A, 0x76B041, 0x5B5F97, 0xC5283D, 0x255F85]

func songs(_ count: Int = 10_000) -> [Song] {
  (0..<count).map { i in
    let title = "\(first[i % 16]) \(second[i / 16 % 16]) \(i + 1)", seconds = 120 + i * 37 % 240, rest = seconds % 60
    return Song(id: i, title: title, artist: artists[i * 7 % 11], time: "\(seconds / 60):\(rest < 10 ? "0" : "")\(rest)", letter: String(title.first!), color: colors[i % 8])
  }
}

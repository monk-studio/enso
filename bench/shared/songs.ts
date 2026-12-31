// The 10,000 rows. Songs.swift makes the same ones

export interface Song { readonly id: number; readonly title: string; readonly artist: string; readonly time: string; readonly letter: string; readonly color: `#${string}` }

const first = ["Quiet", "Golden", "Broken", "Distant", "Electric", "Hidden", "Midnight", "Paper", "Silver", "Velvet", "Winter", "Hollow", "Burning", "Gentle", "Lonely", "Crystal"]
const second = ["River", "Garden", "Signal", "Harbor", "Mirror", "Window", "Engine", "Forest", "Letter", "Ocean", "Shadow", "Summer", "Thunder", "Valley", "Lantern", "Circle"]
const artists = ["Nora Lind", "The Tall Pines", "Kei Morita", "Blue Hour", "Santiago Vale", "Paper Boats", "Ida & the Moon", "Low Tide", "Marcus Field", "Ghost Kitchen", "Amara Osei"]
const colors = ["#E4572E", "#17BEBB", "#B8860B", "#2E282A", "#76B041", "#5B5F97", "#C5283D", "#255F85"] as const

export const songs = (count = 10_000): Song[] =>
  Array.from({ length: count }, (_, i) => {
    const title = `${first[i % 16]} ${second[Math.floor(i / 16) % 16]} ${i + 1}`, seconds = 120 + ((i * 37) % 240), rest = seconds % 60
    return { id: i, title, artist: artists[(i * 7) % 11], time: `${Math.floor(seconds / 60)}:${rest < 10 ? "0" : ""}${rest}`, letter: title[0], color: colors[i % 8] }
  })

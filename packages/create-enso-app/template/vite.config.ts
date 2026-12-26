import { defineConfig } from "vite"

// Xcode builds in the mode "native": the whole app in one file, put into the app next to what is already there
export default defineConfig(({ mode }) => ({
  build: mode === "native" ? { emptyOutDir: false, lib: { entry: "app/native.ts", formats: ["iife"], name: "app", fileName: () => "app.js" } } : {},
}))

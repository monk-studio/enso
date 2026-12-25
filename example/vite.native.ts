import { defineConfig } from "vite"
export default defineConfig({
  build: { outDir: "build/js", lib: { entry: "native.ts", formats: ["iife"], name: "app", fileName: () => "app.js" } },
})

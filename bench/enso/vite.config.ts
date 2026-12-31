import { defineConfig } from "vite"
export default defineConfig({ resolve: { dedupe: ["effect"] }, build: { outDir: "../build/js", emptyOutDir: true, lib: { entry: "app/native.ts", formats: ["iife"], name: "app", fileName: () => "app.js" } } })

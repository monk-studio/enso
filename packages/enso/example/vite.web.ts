import { defineConfig } from "vite"
export default defineConfig({
  root: import.meta.dirname,
  build: { outDir: "build/web", emptyOutDir: true, rolldownOptions: { input: ["tasks.html", "controls.html"].map((page) => `${import.meta.dirname}/${page}`) } },
})

import { crx } from "@crxjs/vite-plugin";
import { defineConfig } from "vite";
import manifest from "./aistudio-select-system-instruction-on-enter-chrome-extension-src/manifest.json" with {
  type: "json",
};

export default defineConfig({
  root: "aistudio-select-system-instruction-on-enter-chrome-extension-src",
  plugins: [crx({ manifest })],
  build: {
    outDir: "../aistudio-select-system-instruction-on-enter-chrome-extension-dist",
    emptyOutDir: true,
  },
});

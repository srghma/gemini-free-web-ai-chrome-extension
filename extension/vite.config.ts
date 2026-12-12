import { crx } from "@crxjs/vite-plugin";
import { defineConfig } from "vite";
import manifest from "./manifest.json" with { type: "json" };

const coreDir = new URL("../core", import.meta.url).pathname;

export default defineConfig({
  plugins: [
    crx({
      manifest,
      contentScripts: {
        standaloneFiles: ["src/injected.ts"],
      },
    }),
  ],
  resolve: {
    alias: {
      "@core": coreDir,
    },
  },
  server: {
    port: 5174,
    strictPort: true,
    hmr: {
      port: 5174,
    },
  },
});

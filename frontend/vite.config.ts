import tailwindcss from "@tailwindcss/vite";
import adapter from "@sveltejs/adapter-static";
import { sveltekit } from "@sveltejs/kit/vite";
import { defineConfig } from "vite";

const coreDir = new URL("../core", import.meta.url).pathname;

export default defineConfig({
  plugins: [
    tailwindcss(),
    sveltekit({
      adapter: adapter({ fallback: "index.html" }),
      compilerOptions: {
        dev: true,
      },
    }),
  ],
  resolve: {
    alias: {
      "@core": coreDir,
    },
  },
  server: {
    fs: {
      allow: [".."],
    },
  },
  build: {
    minify: false,
    sourcemap: true,
  },
});

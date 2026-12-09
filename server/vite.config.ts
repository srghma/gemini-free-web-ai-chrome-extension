import { spawn, type ChildProcess } from "node:child_process";
import tailwindcss from "@tailwindcss/vite";
import adapter from "@sveltejs/adapter-static";
import { sveltekit } from "@sveltejs/kit/vite";
import { defineConfig, type Plugin } from "vite";

function geminiBridgeDevPlugin(): Plugin {
  let backendProc: ChildProcess | null = null;

  return {
    name: "gemini-bridge-ws-dev",
    apply: "serve",
    configureServer(server) {
      if (backendProc) return;
      backendProc = spawn("bun", ["--watch", "src/cli.ts"], {
        cwd: import.meta.dirname,
        stdio: "inherit",
        env: { ...process.env, GEMINI_BRIDGE_DEV: "1" },
      });

      const cleanup = () => {
        if (backendProc && !backendProc.killed) {
          backendProc.kill("SIGTERM");
          backendProc = null;
        }
      };

      server.httpServer?.once("close", cleanup);
      process.once("SIGINT", cleanup);
      process.once("SIGTERM", cleanup);
    },
  };
}

export default defineConfig({
  plugins: [
    tailwindcss(),
    sveltekit({ adapter: adapter({ fallback: "index.html" }) }),
    geminiBridgeDevPlugin(),
  ],
  server: {
    fs: {
      allow: [".."],
    },
  },
});

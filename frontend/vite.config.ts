import { spawn, type ChildProcess } from "node:child_process";
import tailwindcss from "@tailwindcss/vite";
import adapter from "@sveltejs/adapter-static";
import { sveltekit } from "@sveltejs/kit/vite";
import { defineConfig, type Plugin } from "vite";

const coreDir = new URL("../core", import.meta.url).pathname;

const BACKEND_INTERNAL_PORT = Number.parseInt(
  process.env.GEMINI_BRIDGE_BACKEND_PORT ?? "18765",
  10,
);

function geminiBridgeDevPlugin(): Plugin {
  let backendProc: ChildProcess | null = null;

  return {
    name: "gemini-bridge-ws-dev",
    apply: "serve",
    configureServer(server) {
      for (const env of Object.values(server.environments)) {
        const envAny = env as unknown as {
          safeModulePaths?: unknown;
          config?: { safeModulePaths?: unknown };
        };
        if (!envAny.safeModulePaths && envAny.config?.safeModulePaths) {
          envAny.safeModulePaths = envAny.config.safeModulePaths;
        }
      }

      if (backendProc) return;
      backendProc = spawn("bun", ["--watch", "src/cli.ts"], {
        cwd: import.meta.dirname,
        stdio: "inherit",
        env: {
          ...process.env,
          GEMINI_BRIDGE_DEV: "1",
          GEMINI_BRIDGE_PORT: String(BACKEND_INTERNAL_PORT),
        },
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
  resolve: {
    alias: {
      "@core": coreDir,
    },
  },
  server: {
    hmr: false,
    port: 5173,
    strictPort: true,
    proxy: {
      "/ui": {
        target: `http://127.0.0.1:${BACKEND_INTERNAL_PORT}`,
        ws: true,
      },
      "/ws": {
        target: `http://127.0.0.1:${BACKEND_INTERNAL_PORT}`,
        ws: true,
      },
    },
    fs: {
      allow: [".."],
    },
  },
});

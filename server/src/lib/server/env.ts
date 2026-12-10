import * as os from "node:os";
import * as path from "node:path";

export const REPO_ROOT = path.resolve(import.meta.dirname, "../../../../");

export function getDefaultWorkDir(): string {
  return REPO_ROOT;
}

export function getExecutionEnv(): Record<string, string> {
  const env: Record<string, string> = {};
  for (const [k, v] of Object.entries(process.env)) {
    if (v !== undefined) env[k] = v;
  }

  const home = os.homedir();
  const extraPaths = [
    path.join(REPO_ROOT, ".venv", "bin"),
    `${home}/.elan/bin`,
    `${home}/.cargo/bin`,
    `${home}/.local/bin`,
    `${home}/.dotfiles/bin`,
    `${home}/.nix-profile/bin`,
    "/run/current-system/sw/bin",
  ];

  const curParts = (env.PATH ?? "").split(":").filter(Boolean);
  const missing = extraPaths.filter((p) => !curParts.includes(p));
  env.PATH = [...missing, ...curParts].join(":");

  const dotfilesPyDir = path.join(home, ".dotfiles", "python");
  const curPy = (env.PYTHONPATH ?? "").split(":").filter(Boolean);
  if (!curPy.includes(dotfilesPyDir)) {
    env.PYTHONPATH = [dotfilesPyDir, ...curPy].join(":");
  }

  env.LEAN_NUM_THREADS ??= "3";
  env.OMP_NUM_THREADS ??= "3";
  env.RAYON_NUM_THREADS ??= "3";
  env.CARGO_BUILD_JOBS ??= "3";
  env.MAKEFLAGS ??= "-j3";
  env.NIX_BUILD_CORES ??= "3";
  env.MALLOC_ARENA_MAX ??= "2";
  env.GEMINI_BRIDGE ??= "1";

  return env;
}

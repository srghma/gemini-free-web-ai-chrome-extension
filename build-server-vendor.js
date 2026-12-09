#!/usr/bin/env bun
import { spawnSync } from "node:child_process";
import * as fs from "node:fs";
import * as path from "node:path";

const REPO_ROOT = import.meta.dir;
const SERVER_DIR = path.join(REPO_ROOT, "server");

const DEFAULT_LT_DIR = path.resolve(REPO_ROOT, "..", "language-tools");
const LT_DIR = process.env.LANGUAGE_TOOLS_DIR
  ? path.resolve(process.env.LANGUAGE_TOOLS_DIR)
  : DEFAULT_LT_DIR;

const DEFAULT_KIT_DIR = path.resolve(REPO_ROOT, "..", "kit");
const KIT_DIR = process.env.KIT_DIR ? path.resolve(process.env.KIT_DIR) : DEFAULT_KIT_DIR;

function run(cmd, args, cwd) {
  const label = `${cmd} ${args.join(" ")}`;
  console.log(`\n==> [${path.relative(REPO_ROOT, cwd) || "."}] ${label}`);
  let res = spawnSync(cmd, args, { cwd, stdio: "inherit" });
  if (res.error?.code === "ENOEXEC") {
    const binPath = Bun.which(cmd) ?? cmd;
    res = spawnSync("sh", [binPath, ...args], { cwd, stdio: "inherit" });
  }
  if (res.status !== 0) {
    const reason = res.error ? `${res.error.message} ` : "";
    throw new Error(`Command failed (${reason}exit=${res.status}): ${label}`);
  }
}

function capture(cmd, args, cwd) {
  const res = spawnSync(cmd, args, { cwd, encoding: "utf-8" });
  return res.status === 0 ? res.stdout.trim() : "";
}

if (!fs.existsSync(path.join(LT_DIR, "pnpm-workspace.yaml"))) {
  throw new Error(
    `language-tools repo not found at ${LT_DIR}. Set LANGUAGE_TOOLS_DIR=/path/to/language-tools.`,
  );
}

if (!fs.existsSync(path.join(KIT_DIR, "pnpm-workspace.yaml"))) {
  throw new Error(`kit repo not found at ${KIT_DIR}. Set KIT_DIR=/path/to/kit.`);
}

if (LT_DIR !== DEFAULT_LT_DIR) {
  console.warn(
    `WARNING: server/package.json points to ../../language-tools/packages/* (${DEFAULT_LT_DIR}), not ${LT_DIR}.`,
  );
}

if (KIT_DIR !== DEFAULT_KIT_DIR) {
  console.warn(
    `WARNING: server/package.json points to ../../kit/packages/* (${DEFAULT_KIT_DIR}), not ${KIT_DIR}.`,
  );
}

const ltHead = capture("git", ["rev-parse", "--short", "HEAD"], LT_DIR);
const kitHead = capture("git", ["rev-parse", "--short", "HEAD"], KIT_DIR);
console.log(`Building language-tools (${LT_DIR} @ ${ltHead}) and kit (${KIT_DIR} @ ${kitHead})`);

// 1. Build language-tools packages in dependency order
run("pnpm", ["install", "--frozen-lockfile"], LT_DIR);
run("pnpm", ["build"], path.join(LT_DIR, "packages/load-config"));
run("pnpm", ["build"], path.join(LT_DIR, "packages/svelte2tsx"));
run("pnpm", ["build"], path.join(LT_DIR, "packages/typescript-content-mapper"));
run("pnpm", ["test"], path.join(LT_DIR, "packages/typescript-content-mapper"));
run("pnpm", ["build"], path.join(LT_DIR, "packages/language-server"));
run("pnpm", ["build"], path.join(LT_DIR, "packages/svelte-check"));

for (const relArtifact of [
  "packages/load-config/dist/src/index.js",
  "packages/svelte2tsx/index.js",
  "packages/typescript-content-mapper/dist/server.js",
  "packages/svelte-check/dist/src/index.js",
]) {
  const artifactPath = path.join(LT_DIR, relArtifact);
  if (!fs.existsSync(artifactPath)) {
    throw new Error(`Expected built artifact not found: ${artifactPath}`);
  }
}

// 2. Install & generate messages/types for SvelteKit (avoid nested pnpm prepublishOnly ENOEXEC)
run("pnpm", ["install", "--frozen-lockfile"], KIT_DIR);
run("pnpm", ["generate:messages"], path.join(KIT_DIR, "packages/kit"));
run("pnpm", ["generate:types"], path.join(KIT_DIR, "packages/kit"));

const kitTypes = path.join(KIT_DIR, "packages/kit/types/index.d.ts");
if (!fs.existsSync(kitTypes)) {
  throw new Error(`Expected generated artifact not found: ${kitTypes}`);
}

// 3. Reinstall & verify svelte-check in server/
run("bun", ["install"], SERVER_DIR);
run("bun", ["run", "check"], SERVER_DIR);

console.log("\nDone! server/ synced from local language-tools and kit packages.");

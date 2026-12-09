#!/usr/bin/env bun
import { spawnSync } from "node:child_process";
import * as fs from "node:fs";
import * as path from "node:path";

const REPO_ROOT = import.meta.dir;
const SERVER_DIR = path.join(REPO_ROOT, "server");
const VENDOR_DIR = path.join(SERVER_DIR, "vendor");
const LT_DIR = process.env.LANGUAGE_TOOLS_DIR
  ? path.resolve(process.env.LANGUAGE_TOOLS_DIR)
  : path.resolve(REPO_ROOT, "..", "language-tools");

const PACK_PACKAGES = [
  "packages/load-config",
  "packages/svelte2tsx",
  "packages/typescript-content-mapper",
  "packages/svelte-check",
];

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

function expectedTgzName(pkgDir) {
  const pkg = JSON.parse(fs.readFileSync(path.join(pkgDir, "package.json"), "utf-8"));
  const normalizedName = pkg.name.replace(/^@/, "").replace(/\//g, "-");
  return `${normalizedName}-${pkg.version}.tgz`;
}

if (!fs.existsSync(path.join(LT_DIR, "pnpm-workspace.yaml"))) {
  throw new Error(
    `language-tools repo not found at ${LT_DIR}. Set LANGUAGE_TOOLS_DIR=/path/to/language-tools.`,
  );
}

const ltHead = capture("git", ["rev-parse", "--short", "HEAD"], LT_DIR);
console.log(`Building nightly vendor packages from language-tools (${LT_DIR} @ ${ltHead})`);

// 1. Install workspace dependencies in language-tools
run("pnpm", ["install", "--frozen-lockfile"], LT_DIR);

// 2. Build in dependency order (tsc / rollup, not bun build)
run("pnpm", ["build"], path.join(LT_DIR, "packages/load-config"));
run("pnpm", ["build"], path.join(LT_DIR, "packages/svelte2tsx"));
run("pnpm", ["build"], path.join(LT_DIR, "packages/typescript-content-mapper"));
run("pnpm", ["test"], path.join(LT_DIR, "packages/typescript-content-mapper"));
run("pnpm", ["build"], path.join(LT_DIR, "packages/language-server"));
run("pnpm", ["build"], path.join(LT_DIR, "packages/svelte-check"));

// 3. Pack clean tarballs (rewrites pnpm workspace:* ranges for bun install)
fs.mkdirSync(VENDOR_DIR, { recursive: true });
for (const entry of fs.readdirSync(VENDOR_DIR)) {
  if (entry.endsWith(".tgz")) {
    fs.unlinkSync(path.join(VENDOR_DIR, entry));
  }
}

const builtTarballs = [];
for (const relPkg of PACK_PACKAGES) {
  const pkgDir = path.join(LT_DIR, relPkg);
  run("pnpm", ["pack", "--pack-destination", VENDOR_DIR], pkgDir);
  const tgz = expectedTgzName(pkgDir);
  const tgzPath = path.join(VENDOR_DIR, tgz);
  if (!fs.existsSync(tgzPath)) {
    throw new Error(`Expected tarball not found: ${tgzPath}`);
  }
  builtTarballs.push(tgz);
}

// 4. Warn if package versions changed vs server/package.json
const serverPkgRaw = fs.readFileSync(path.join(SERVER_DIR, "package.json"), "utf-8");
for (const tgz of builtTarballs) {
  if (!serverPkgRaw.includes(`file:./vendor/${tgz}`)) {
    console.warn(`WARNING: server/package.json does not yet reference file:./vendor/${tgz}`);
  }
}

// 5. Reinstall & verify svelte-check in server/
run("bun", ["install"], SERVER_DIR);
run("bun", ["run", "check"], SERVER_DIR);

console.log("\nDone! Built tarballs:");
for (const tgz of builtTarballs) {
  const sizeKb = (fs.statSync(path.join(VENDOR_DIR, tgz)).size / 1024).toFixed(1);
  console.log(`  server/vendor/${tgz} (${sizeKb} KB)`);
}

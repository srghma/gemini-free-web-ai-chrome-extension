import * as fs from "node:fs";
import * as path from "node:path";

export const DEFAULT_MAX_RSS_MB = Number.parseInt(
  process.env.GEMINI_BRIDGE_MAX_RSS_MB ?? String(12 * 1024),
  10,
);

export function getProcessTreeRssBytes(rootPid: number): number {
  const procDir = "/proc";
  if (!fs.existsSync(procDir)) return 0;

  const pageSize = 4096;
  const childrenByParent = new Map<number, number[]>();
  const rssPagesByPid = new Map<number, number>();

  let entries: string[];
  try {
    entries = fs.readdirSync(procDir);
  } catch {
    return 0;
  }

  for (const name of entries) {
    if (!/^\d+$/.test(name)) continue;
    const pid = Number.parseInt(name, 10);
    try {
      const statRaw = fs.readFileSync(path.join(procDir, name, "stat"), "utf-8");
      const rparen = statRaw.lastIndexOf(")");
      if (rparen === -1) continue;
      const fields = statRaw
        .slice(rparen + 2)
        .trim()
        .split(/\s+/);
      const ppid = Number.parseInt(fields[1] ?? "0", 10);
      const list = childrenByParent.get(ppid) ?? [];
      list.push(pid);
      childrenByParent.set(ppid, list);

      const statmRaw = fs
        .readFileSync(path.join(procDir, name, "statm"), "utf-8")
        .trim()
        .split(/\s+/);
      const rssPages = Number.parseInt(statmRaw[1] ?? "0", 10);
      rssPagesByPid.set(pid, rssPages);
    } catch {
      // Process exited mid-scan
    }
  }

  let totalPages = 0;
  const stack = [rootPid];
  const visited = new Set<number>();

  while (stack.length > 0) {
    const cur = stack.pop();
    if (cur === undefined || visited.has(cur)) continue;
    visited.add(cur);
    totalPages += rssPagesByPid.get(cur) ?? 0;
    for (const child of childrenByParent.get(cur) ?? []) {
      stack.push(child);
    }
  }

  return totalPages * pageSize;
}

export function killProcessTree(pid: number): void {
  try {
    process.kill(-pid, "SIGKILL");
  } catch {
    try {
      process.kill(pid, "SIGKILL");
    } catch {
      // Already exited
    }
  }
}

export type TyBranch = "main" | "approach2" | "wip" | "proposal";

export interface TyFileSnapshot {
  path: string;
  content: string;
}

export interface TyNode {
  hash: string;
  shortHash: string;
  parents: string[];
  ts: number;
  date: string;
  subject: string;
  branch: TyBranch;
  file: string;
  files: TyFileSnapshot[];
  code: string;
}

export interface TyEdge {
  from: string;
  to: string;
  branch: TyBranch;
}

export interface TyGraphData {
  repo: string;
  nodes: TyNode[];
  edges: TyEdge[];
}

export interface PositionedNode {
  node: TyNode;
  x: number;
  y: number;
  col: number;
  row: number;
}

export const BRANCH_COLORS: Record<
  TyBranch,
  { stroke: string; badge: string; border: string; label: string }
> = {
  main: {
    stroke: "#34d399",
    badge: "bg-emerald-500/20 text-emerald-300 border-emerald-500/40",
    border: "border-emerald-500/40",
    label: "main",
  },
  approach2: {
    stroke: "#fbbf24",
    badge: "bg-amber-500/20 text-amber-300 border-amber-500/40",
    border: "border-amber-500/40",
    label: "approach2",
  },
  wip: {
    stroke: "#a78bfa",
    badge: "bg-violet-500/20 text-violet-300 border-violet-500/40",
    border: "border-violet-500/40",
    label: "wip",
  },
  proposal: {
    stroke: "#fb7185",
    badge: "bg-rose-500/20 text-rose-300 border-rose-500/40",
    border: "border-rose-500/40",
    label: "proposal",
  },
};

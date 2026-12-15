import { type Option, Option_isSome, Option_none, Option_some } from "../core/types";

export type DetectedExecLang = "python" | "bash";

interface LangScore {
  readonly python: number;
  readonly bash: number;
}

type ScoreRule = {
  readonly lang: DetectedExecLang;
  readonly weight: number;
  readonly matches: (line: string) => boolean;
};

const ZERO_SCORE: LangScore = { python: 0, bash: 0 };

const addScore = (s: LangScore, lang: DetectedExecLang, weight: number): LangScore =>
  lang === "python"
    ? { python: s.python + weight, bash: s.bash }
    : { python: s.python, bash: s.bash + weight };

const detectShebang = (firstLine: string): Option<DetectedExecLang> => {
  if (!firstLine.startsWith("#!")) return Option_none;
  if (/python/i.test(firstLine)) return Option_some("python");
  if (/(?:^|\/|\s)(?:bash|sh|zsh)\b/i.test(firstLine)) return Option_some("bash");
  return Option_none;
};

const BASH_COMMAND_RE =
  /^(?:sudo\s+|env\s+)?(?:[A-Z_][A-Z0-9_]*=\S+\s+)*(?:echo|cd|ls|pwd|mkdir|rmdir|rm|cp|mv|cat|head|tail|less|more|grep|egrep|fgrep|rg|fd|find|sed|awk|cut|sort|uniq|wc|tr|tee|xargs|chmod|chown|ln|touch|which|whereis|type|export|unset|source|alias|exit|true|false|test|printf|read|set|shopt|curl|wget|git|bun|npm|pnpm|yarn|pip|pip3|uv|cargo|rustc|lake|lean|python|python3|node|deno|docker|podman|just|make|cmake|tar|gzip|gunzip|unzip|zip|ps|kill|pkill|killall|top|htop|df|du|free|uname|whoami|id|date|sleep|watch|ssh|scp|rsync|systemctl|journalctl|nix|nix-shell|nix-build|nix-develop|gh|jq|yq|sd|bat|eza|zoxide)(?:\s|$)/;

const BASH_PATH_EXEC_RE = /^(?:\.\.?\/|~\/|\/(?:usr|bin|sbin|etc|tmp|var|home|opt)\/)\S+/;
const BASH_BRACKET_OR_DOT_RE = /^(?:\[\[?\s|\.\s+\S)/;
const BASH_ASSIGN_RE = /^[A-Za-z_][A-Za-z0-9_]*=(?:\S+|"[^"]*"|'[^']*')(?:\s|$)/;
const BASH_CONTROL_RE = /^\s*(?:then|fi|esac|done)\s*(?:;.*)?$|;\s*(?:then|do)\s*$/;
const BASH_OP_RE =
  /(?:&&|\|\||2>&1|2>\/dev\/null|>>|<<|\|\s*(?:grep|rg|head|tail|wc|sort|uniq|awk|sed|cut|tr|tee|xargs|jq|less|cat)\b)/;
const BASH_VAR_RE = /\$\{[A-Za-z_]\w*\}|\$\([^)]+\)|\$[?#@*0-9]|\$[A-Z_][A-Z0-9_]{1,}/;

const PY_IMPORT_RE = /^(?:import\s+[A-Za-z_][\w.]*|from\s+[A-Za-z_.][\w.]*\s+import\b)/;
const PY_DEF_CLASS_RE = /^(?:async\s+)?def\s+[A-Za-z_]\w*\s*\(|^class\s+[A-Za-z_]\w*\s*[:(]/;
const PY_MAIN_RE = /^if\s+__name__\s*==\s*["']__main__["']\s*:/;
const PY_BLOCK_RE =
  /^(?:if(?!\s*\[)|elif\b|else\s*:|while\b|for\s+.+\s+in\b|try\s*:|except\b|finally\s*:|with\s+.+\s+as\s+\w+).*:\s*$/;
const PY_PRINT_RE = /\bprint\s*\(/;
const PY_AILIB_RE = /\bailib\b/;
const PY_ASSIGN_RE =
  /^[A-Za-z_]\w*\s*=\s*(?:\[|\{|f?["']|\d|True\b|False\b|None\b|[A-Za-z_]\w*\s*\()/;
const PY_TRIPLE_QUOTE_RE = /"""|'''/;

const RULES: readonly ScoreRule[] = [
  { lang: "bash", weight: 4, matches: (l) => BASH_COMMAND_RE.test(l) },
  { lang: "bash", weight: 4, matches: (l) => BASH_PATH_EXEC_RE.test(l) },
  { lang: "bash", weight: 4, matches: (l) => BASH_BRACKET_OR_DOT_RE.test(l) },
  { lang: "bash", weight: 4, matches: (l) => BASH_CONTROL_RE.test(l) },
  { lang: "bash", weight: 3, matches: (l) => BASH_OP_RE.test(l) },
  { lang: "bash", weight: 3, matches: (l) => BASH_VAR_RE.test(l) },
  { lang: "bash", weight: 2, matches: (l) => BASH_ASSIGN_RE.test(l) && !PY_ASSIGN_RE.test(l) },
  { lang: "python", weight: 5, matches: (l) => PY_MAIN_RE.test(l) },
  { lang: "python", weight: 4, matches: (l) => PY_IMPORT_RE.test(l) },
  { lang: "python", weight: 4, matches: (l) => PY_DEF_CLASS_RE.test(l) },
  { lang: "python", weight: 4, matches: (l) => PY_AILIB_RE.test(l) },
  { lang: "python", weight: 3, matches: (l) => PY_BLOCK_RE.test(l) },
  { lang: "python", weight: 3, matches: (l) => PY_PRINT_RE.test(l) && !BASH_COMMAND_RE.test(l) },
  { lang: "python", weight: 2, matches: (l) => PY_ASSIGN_RE.test(l) },
  { lang: "python", weight: 2, matches: (l) => PY_TRIPLE_QUOTE_RE.test(l) },
];

const scoreLine = (acc: LangScore, rawLine: string): LangScore => {
  const line = rawLine.trim();
  if (!line || line.startsWith("#")) return acc;
  return RULES.reduce(
    (s, rule) => (rule.matches(line) ? addScore(s, rule.lang, rule.weight) : s),
    acc,
  );
};

/**
 * Pure heuristic detector for fenceless `<EXECUTE>...</EXECUTE>` payloads.
 * Defaults to `"python"` when signals tie or are absent.
 */
export function detectExecLang(code: string): DetectedExecLang {
  const lines = code.replace(/\r\n/g, "\n").split("\n");
  const firstNonEmpty = lines.find((l) => l.trim().length > 0)?.trim() ?? "";
  const shebang = detectShebang(firstNonEmpty);
  if (Option_isSome(shebang)) return shebang.v;

  const total = lines.reduce(scoreLine, ZERO_SCORE);
  return total.bash > total.python ? "bash" : "python";
}

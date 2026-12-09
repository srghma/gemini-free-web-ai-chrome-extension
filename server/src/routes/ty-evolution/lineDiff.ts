export interface DiffRow {
  leftNum: number | null;
  leftText: string;
  rightNum: number | null;
  rightText: string;
  kind: "same" | "add" | "del";
}

export function computeSideBySideDiff(leftRaw: string, rightRaw: string): DiffRow[] {
  const a = leftRaw.replace(/\r\n/g, "\n").split("\n");
  const b = rightRaw.replace(/\r\n/g, "\n").split("\n");
  const m = a.length;
  const n = b.length;

  // Trim common prefix & suffix so LCS table stays small on large Lean files
  let prefix = 0;
  while (prefix < m && prefix < n && a[prefix] === b[prefix]) {
    prefix += 1;
  }

  let suffix = 0;
  while (suffix < m - prefix && suffix < n - prefix && a[m - 1 - suffix] === b[n - 1 - suffix]) {
    suffix += 1;
  }

  const rows: DiffRow[] = [];
  for (let i = 0; i < prefix; i += 1) {
    rows.push({
      leftNum: i + 1,
      leftText: a[i] ?? "",
      rightNum: i + 1,
      rightText: b[i] ?? "",
      kind: "same",
    });
  }

  const aMid = a.slice(prefix, m - suffix);
  const bMid = b.slice(prefix, n - suffix);
  const ma = aMid.length;
  const nb = bMid.length;

  const dp: Int32Array[] = Array.from({ length: ma + 1 }, () => new Int32Array(nb + 1));
  for (let i = ma - 1; i >= 0; i -= 1) {
    const row = dp[i]!;
    const nextRow = dp[i + 1]!;
    for (let j = nb - 1; j >= 0; j -= 1) {
      row[j] = aMid[i] === bMid[j] ? nextRow[j + 1]! + 1 : Math.max(nextRow[j]!, row[j + 1]!);
    }
  }

  let i = 0;
  let j = 0;
  while (i < ma && j < nb) {
    if (aMid[i] === bMid[j]) {
      rows.push({
        leftNum: prefix + i + 1,
        leftText: aMid[i] ?? "",
        rightNum: prefix + j + 1,
        rightText: bMid[j] ?? "",
        kind: "same",
      });
      i += 1;
      j += 1;
    } else if (dp[i + 1]![j]! >= dp[i]![j + 1]!) {
      rows.push({
        leftNum: prefix + i + 1,
        leftText: aMid[i] ?? "",
        rightNum: null,
        rightText: "",
        kind: "del",
      });
      i += 1;
    } else {
      rows.push({
        leftNum: null,
        leftText: "",
        rightNum: prefix + j + 1,
        rightText: bMid[j] ?? "",
        kind: "add",
      });
      j += 1;
    }
  }

  while (i < ma) {
    rows.push({
      leftNum: prefix + i + 1,
      leftText: aMid[i] ?? "",
      rightNum: null,
      rightText: "",
      kind: "del",
    });
    i += 1;
  }

  while (j < nb) {
    rows.push({
      leftNum: null,
      leftText: "",
      rightNum: prefix + j + 1,
      rightText: bMid[j] ?? "",
      kind: "add",
    });
    j += 1;
  }

  for (let k = 0; k < suffix; k += 1) {
    const li = m - suffix + k;
    const ri = n - suffix + k;
    rows.push({
      leftNum: li + 1,
      leftText: a[li] ?? "",
      rightNum: ri + 1,
      rightText: b[ri] ?? "",
      kind: "same",
    });
  }

  return rows;
}

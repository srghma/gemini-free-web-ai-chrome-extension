<script lang="ts">
  import TyDiffPanel from "./TyDiffPanel.svelte";
  import TyGraphCanvas from "./TyGraphCanvas.svelte";
  import {
    BRANCH_COLORS,
    type PositionedNode,
    type TyBranch,
    type TyGraphData,
  } from "./tyEvolutionTypes";
  import rawGraphData from "./ty-evolution.json";

  const graphData = rawGraphData as TyGraphData;

  const CARD_W = 420;
  const CARD_H = 310;
  const COL_GAP = 72;
  const ROW_GAP = 48;
  const PAD_X = 40;
  const PAD_Y = 36;

  const initialLast = graphData.nodes[graphData.nodes.length - 1];
  let currentHash = $state<string | null>(initialLast?.hash ?? null);
  let prevHash = $state<string | null>(
    initialLast
      ? (graphData.edges.find((e) => e.to === initialLast.hash)?.from ?? null)
      : null,
  );
  let zoom = $state(1);
  let enabledBranches = $state<Record<string, boolean>>({
    main: true,
    approach2: true,
    wip: true,
    proposal: true,
  });

  function findConnectedParent(hash: string): string | null {
    const edge = graphData.edges.find((e) => e.to === hash);
    return edge?.from ?? null;
  }

  const visibleNodes = $derived.by(() =>
    [...graphData.nodes]
      .filter((n) => enabledBranches[n.branch] ?? true)
      .sort((a, b) => a.ts - b.ts),
  );

  const activeBranches = $derived.by(() => {
    const order: TyBranch[] = ["main", "approach2", "wip", "proposal"];
    const present = new Set(visibleNodes.map((n) => n.branch));
    return order.filter((b) => present.has(b));
  });

  const positioned = $derived.by(() => {
    const branchRow = new Map<string, number>();
    activeBranches.forEach((b, idx) => branchRow.set(b, idx));

    const map = new Map<string, PositionedNode>();
    visibleNodes.forEach((node, col) => {
      const row = branchRow.get(node.branch) ?? 0;
      map.set(node.hash, {
        node,
        x: PAD_X + col * (CARD_W + COL_GAP),
        y: PAD_Y + row * (CARD_H + ROW_GAP),
        col,
        row,
      });
    });
    return map;
  });

  const visibleEdges = $derived.by(() =>
    graphData.edges.filter((e) => positioned.has(e.from) && positioned.has(e.to)),
  );

  const canvasWidth = $derived(
    Math.max(900, PAD_X * 2 + visibleNodes.length * (CARD_W + COL_GAP)),
  );
  const canvasHeight = $derived(
    Math.max(420, PAD_Y * 2 + Math.max(1, activeBranches.length) * (CARD_H + ROW_GAP)),
  );

  const currentNode = $derived(
    currentHash ? (positioned.get(currentHash)?.node ?? null) : null,
  );
  const prevNode = $derived(
    prevHash ? (positioned.get(prevHash)?.node ?? null) : null,
  );

  function handleSelectNode(hash: string, shiftKey: boolean): void {
    if (shiftKey) {
      prevHash = hash;
      return;
    }
    const connectedParent = findConnectedParent(hash);
    if (connectedParent && connectedParent !== hash) {
      prevHash = connectedParent;
    } else if (currentHash && currentHash !== hash) {
      prevHash = currentHash;
    }
    currentHash = hash;
  }

  function handleSwap(): void {
    const tmp = currentHash;
    currentHash = prevHash;
    prevHash = tmp;
  }

  function toggleBranch(b: string): void {
    enabledBranches = { ...enabledBranches, [b]: !enabledBranches[b] };
  }
</script>

<svelte:head>
  <title>Ty Evolution Graph — Gemini Bridge</title>
</svelte:head>

<div class="flex h-screen flex-col bg-zinc-950 text-zinc-100">
  <header class="flex flex-wrap items-center justify-between gap-3 border-b border-zinc-800 px-4 py-2.5">
    <div class="flex items-center gap-3">
      <a
        href="/"
        class="rounded border border-zinc-700 bg-zinc-900 px-2.5 py-1 text-xs text-zinc-300 hover:bg-zinc-800"
      >
        ← Bridge
      </a>
      <h1 class="text-sm font-semibold tracking-tight text-zinc-100">
        LeanScript <code class="text-emerald-400">Ty</code> Evolution Graph
      </h1>
      <span class="text-xs text-zinc-500">
        {visibleNodes.length} snapshots · {visibleEdges.length} edges · Click = Right, Shift+Click = Left
      </span>
    </div>

    <div class="flex flex-wrap items-center gap-2">
      {#each Object.entries(BRANCH_COLORS) as [key, cfg] (key)}
        <button
          type="button"
          onclick={() => toggleBranch(key)}
          class="cursor-pointer rounded border px-2 py-0.5 text-xs font-medium transition {enabledBranches[
            key
          ]
            ? cfg.badge
            : 'border-zinc-800 bg-zinc-900/50 text-zinc-600'}"
        >
          {cfg.label}
        </button>
      {/each}

      <div class="ml-2 flex items-center gap-1 rounded border border-zinc-800 bg-zinc-900 px-2 py-0.5 text-xs">
        <button
          type="button"
          onclick={() => (zoom = Math.max(0.5, Number((zoom - 0.1).toFixed(1))))}
          class="cursor-pointer px-1 text-zinc-300 hover:text-white"
        >
          −
        </button>
        <span class="w-10 text-center font-mono text-zinc-400">{Math.round(zoom * 100)}%</span>
        <button
          type="button"
          onclick={() => (zoom = Math.min(1.4, Number((zoom + 0.1).toFixed(1))))}
          class="cursor-pointer px-1 text-zinc-300 hover:text-white"
        >
          +
        </button>
      </div>
    </div>
  </header>

  <TyGraphCanvas
    nodes={visibleNodes}
    edges={visibleEdges}
    {positioned}
    {canvasWidth}
    {canvasHeight}
    cardWidth={CARD_W}
    cardHeight={CARD_H}
    {zoom}
    {currentHash}
    {prevHash}
    onSelectNode={handleSelectNode}
    onSetPrev={(hash) => (prevHash = hash)}
  />

  {#if currentNode}
    <TyDiffPanel
      {prevNode}
      {currentNode}
      onSwap={handleSwap}
      onClose={() => (currentHash = null)}
    />
  {/if}
</div>

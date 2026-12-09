<script lang="ts">
  import { highlightHaskell } from "./highlight";
  import {
    BRANCH_COLORS,
    type PositionedNode,
    type TyEdge,
    type TyNode,
  } from "./tyEvolutionTypes";

  interface Props {
    nodes: TyNode[];
    edges: TyEdge[];
    positioned: Map<string, PositionedNode>;
    canvasWidth: number;
    canvasHeight: number;
    cardWidth: number;
    cardHeight: number;
    zoom: number;
    currentHash: string | null;
    prevHash: string | null;
    onSelectNode: (hash: string, shiftKey: boolean) => void;
    onSetPrev: (hash: string) => void;
  }

  let {
    nodes,
    edges,
    positioned,
    canvasWidth,
    canvasHeight,
    cardWidth,
    cardHeight,
    zoom,
    currentHash,
    prevHash,
    onSelectNode,
    onSetPrev,
  }: Props = $props();

  const renderedEdges = $derived.by(() =>
    edges
      .map((e) => {
        const from = positioned.get(e.from);
        const to = positioned.get(e.to);
        if (!from || !to) return null;
        const x1 = from.x + cardWidth;
        const y1 = from.y + cardHeight / 2;
        const x2 = to.x;
        const y2 = to.y + cardHeight / 2;
        const dx = Math.max(40, (x2 - x1) * 0.5);
        const d = `M ${x1} ${y1} C ${x1 + dx} ${y1}, ${x2 - dx} ${y2}, ${x2} ${y2}`;
        const color = BRANCH_COLORS[e.branch]?.stroke ?? "#94a3b8";
        return { ...e, d, color };
      })
      .filter((e): e is NonNullable<typeof e> => e !== null),
  );
</script>

<div class="flex-1 overflow-auto bg-zinc-950">
  <div
    class="relative origin-top-left"
    style="width: {canvasWidth * zoom}px; height: {canvasHeight * zoom}px;"
  >
    <div
      class="relative origin-top-left"
      style="width: {canvasWidth}px; height: {canvasHeight}px; transform: scale({zoom});"
    >
      <svg
        class="pointer-events-none absolute inset-0"
        width={canvasWidth}
        height={canvasHeight}
      >
        <defs>
          {#each Object.entries(BRANCH_COLORS) as [key, cfg] (key)}
            <marker
              id="arrow-{key}"
              viewBox="0 0 10 10"
              refX="8"
              refY="5"
              markerWidth="6"
              markerHeight="6"
              orient="auto-start-reverse"
            >
              <path d="M 0 1 L 10 5 L 0 9 z" fill={cfg.stroke} />
            </marker>
          {/each}
        </defs>

        {#each renderedEdges as edge (`${edge.from}->${edge.to}`)}
          <path
            d={edge.d}
            fill="none"
            stroke={edge.color}
            stroke-width="2"
            stroke-opacity="0.75"
            marker-end="url(#arrow-{edge.branch})"
          />
        {/each}
      </svg>

      {#each nodes as node (node.hash)}
        {@const pos = positioned.get(node.hash)}
        {@const cfg = BRANCH_COLORS[node.branch] ?? BRANCH_COLORS.main}
        {@const isCurrent = currentHash === node.hash}
        {@const isPrev = prevHash === node.hash}
        {#if pos}
          <div
            role="button"
            tabindex="0"
            onclick={(e) => onSelectNode(node.hash, e.shiftKey)}
            onkeydown={(e) => {
              if (e.key === "Enter" || e.key === " ") onSelectNode(node.hash, e.shiftKey);
            }}
            style="left: {pos.x}px; top: {pos.y}px; width: {cardWidth}px; height: {cardHeight}px;"
            class="absolute flex cursor-pointer flex-col overflow-hidden rounded-lg border bg-zinc-900/95 shadow-lg transition {isCurrent
              ? 'border-emerald-400 ring-2 ring-emerald-400/30'
              : isPrev
                ? 'border-sky-400 ring-2 ring-sky-400/30'
                : cfg.border}"
          >
            <div class="flex items-center justify-between gap-2 border-b border-zinc-800 bg-zinc-950/70 px-3 py-1.5">
              <div class="flex items-center gap-1.5">
                <span class="rounded border px-1.5 py-0.5 font-mono text-[10px] {cfg.badge}">
                  {node.branch}
                </span>
                <span class="font-mono text-xs font-semibold text-zinc-200">{node.shortHash}</span>
                {#if isCurrent}
                  <span class="rounded bg-emerald-500/20 px-1 py-0.5 font-mono text-[10px] text-emerald-300">
                    RIGHT
                  </span>
                {/if}
                {#if isPrev}
                  <span class="rounded bg-sky-500/20 px-1 py-0.5 font-mono text-[10px] text-sky-300">
                    LEFT
                  </span>
                {/if}
              </div>

              <div class="flex items-center gap-1.5">
                <button
                  type="button"
                  onclick={(e) => {
                    e.stopPropagation();
                    onSetPrev(node.hash);
                  }}
                  title="Pin as Left (Prev) for diff"
                  class="cursor-pointer rounded border border-zinc-700 px-1.5 py-0.5 font-mono text-[10px] text-zinc-400 hover:border-sky-500/50 hover:text-sky-300"
                >
                  Set Left
                </button>
                <span class="font-mono text-[11px] text-zinc-500">{node.date}</span>
              </div>
            </div>

            <div class="border-b border-zinc-800/70 px-3 py-1.5">
              <div class="flex items-center justify-between gap-2">
                <span class="truncate font-mono text-[11px] text-sky-400">{node.file}</span>
                {#if node.files.length > 1}
                  <span class="shrink-0 font-mono text-[10px] text-zinc-500">
                    +{node.files.length - 1} file
                  </span>
                {/if}
              </div>
              <div class="truncate text-xs text-zinc-300" title={node.subject}>
                {node.subject}
              </div>
            </div>

            <pre class="flex-1 overflow-auto p-2.5 font-mono text-[11px] leading-relaxed"><code use:highlightHaskell={node.code}></code></pre>
          </div>
        {/if}
      {/each}
    </div>
  </div>
</div>

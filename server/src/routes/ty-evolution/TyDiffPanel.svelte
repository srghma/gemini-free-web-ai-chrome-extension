<script lang="ts">
  import { highlightHaskell } from "./highlight";
  import { computeSideBySideDiff } from "./lineDiff";
  import type { TyFileSnapshot, TyNode } from "./tyEvolutionTypes";

  interface Props {
    prevNode: TyNode | null;
    currentNode: TyNode;
    onSwap: () => void;
    onClose: () => void;
  }

  let { prevNode, currentNode, onSwap, onClose }: Props = $props();

  let onlyChanges = $state(false);
  let selectedFileIdx = $state(0);

  const filePairs = $derived.by(() => {
    const rightFiles: TyFileSnapshot[] = currentNode.files.length
      ? currentNode.files
      : [{ path: currentNode.file, content: currentNode.code }];
    const leftFiles: TyFileSnapshot[] = prevNode
      ? prevNode.files.length
        ? prevNode.files
        : [{ path: prevNode.file, content: prevNode.code }]
      : [];

    return rightFiles.map((rf, idx) => {
      const exact = leftFiles.find((lf) => lf.path === rf.path);
      const lf = exact ?? leftFiles[idx] ?? leftFiles[0] ?? null;
      return {
        label: lf && lf.path !== rf.path ? `${lf.path} → ${rf.path}` : rf.path,
        leftContent: lf?.content ?? "",
        rightContent: rf.content,
      };
    });
  });

  const activePair = $derived(filePairs[selectedFileIdx] ?? filePairs[0]);

  const diffRows = $derived.by(() => {
    if (!activePair) return [];
    const all = computeSideBySideDiff(activePair.leftContent, activePair.rightContent);
    if (!onlyChanges) return all;
    return all.filter((r) => r.kind !== "same");
  });

  const stats = $derived.by(() => {
    if (!activePair) return { added: 0, deleted: 0 };
    const all = computeSideBySideDiff(activePair.leftContent, activePair.rightContent);
    return {
      added: all.filter((r) => r.kind === "add").length,
      deleted: all.filter((r) => r.kind === "del").length,
    };
  });
</script>

<section class="flex max-h-[45vh] flex-col border-t border-zinc-800 bg-zinc-900/95">
  <div class="flex flex-wrap items-center justify-between gap-2 border-b border-zinc-800 px-4 py-2">
    <div class="flex flex-wrap items-center gap-2 text-xs">
      <span class="rounded bg-sky-500/20 px-1.5 py-0.5 font-mono text-[11px] text-sky-300">
        LEFT (Prev): {prevNode ? `${prevNode.shortHash} (${prevNode.date})` : "None"}
      </span>
      <span class="text-zinc-500">→</span>
      <span class="rounded bg-emerald-500/20 px-1.5 py-0.5 font-mono text-[11px] text-emerald-300">
        RIGHT (Current): {currentNode.shortHash} ({currentNode.date})
      </span>
      <span class="font-mono text-[11px] text-emerald-400">+{stats.added}</span>
      <span class="font-mono text-[11px] text-rose-400">-{stats.deleted}</span>
    </div>

    <div class="flex items-center gap-2">
      {#if filePairs.length > 1}
        <div class="flex items-center gap-1">
          {#each filePairs as pair, idx (pair.label)}
            <button
              type="button"
              onclick={() => (selectedFileIdx = idx)}
              class="cursor-pointer rounded border px-2 py-0.5 font-mono text-[11px] {selectedFileIdx ===
              idx
                ? 'border-sky-500/60 bg-sky-500/15 text-sky-300'
                : 'border-zinc-700 bg-zinc-900 text-zinc-400'}"
            >
              {pair.label}
            </button>
          {/each}
        </div>
      {:else if activePair}
        <span class="font-mono text-[11px] text-sky-400">{activePair.label}</span>
      {/if}

      <button
        type="button"
        onclick={() => (onlyChanges = !onlyChanges)}
        class="cursor-pointer rounded border px-2 py-0.5 text-xs {onlyChanges
          ? 'border-amber-500/50 bg-amber-500/15 text-amber-300'
          : 'border-zinc-700 text-zinc-400 hover:text-zinc-200'}"
      >
        {onlyChanges ? "Only Changes" : "Whole File"}
      </button>

      {#if prevNode}
        <button
          type="button"
          onclick={onSwap}
          class="cursor-pointer rounded border border-zinc-700 px-2 py-0.5 text-xs text-zinc-300 hover:bg-zinc-800"
        >
          ⇄ Swap
        </button>
      {/if}

      <button
        type="button"
        onclick={onClose}
        class="cursor-pointer rounded border border-zinc-700 px-2 py-0.5 text-xs text-zinc-400 hover:text-zinc-200"
      >
        Close
      </button>
    </div>
  </div>

  <div class="flex-1 overflow-auto bg-zinc-950 font-mono text-[11px] leading-5">
    <table class="w-full table-fixed border-collapse">
      <tbody>
        {#each diffRows as row, idx (`${idx}-${row.leftNum}-${row.rightNum}`)}
          <tr class="border-b border-zinc-900/60">
            <td class="w-10 select-none border-r border-zinc-800/80 px-1.5 text-right text-zinc-600">
              {row.leftNum ?? ""}
            </td>
            <td
              class="w-1/2 whitespace-pre-wrap break-all border-r border-zinc-800 px-2 {row.kind ===
              'del'
                ? 'bg-rose-950/60'
                : ''}"
            >
              <code use:highlightHaskell={row.leftText}></code>
            </td>
            <td class="w-10 select-none border-r border-zinc-800/80 px-1.5 text-right text-zinc-600">
              {row.rightNum ?? ""}
            </td>
            <td
              class="w-1/2 whitespace-pre-wrap break-all px-2 {row.kind === 'add'
                ? 'bg-emerald-950/60'
                : ''}"
            >
              <code use:highlightHaskell={row.rightText}></code>
            </td>
          </tr>
        {/each}
      </tbody>
    </table>
  </div>
</section>

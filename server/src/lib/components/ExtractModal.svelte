<script lang="ts">
	import { Check, FilePlus2, FileWarning, Loader2, X } from '@lucide/svelte';
	import type { ExtractModalState } from '../ui/bridge.svelte';

	interface Props {
		modal: ExtractModalState;
		onClose: () => void;
		onToggleItem: (relPath: string) => void;
		onSetAllUpdates: (checked: boolean) => void;
		onApply: () => void;
	}

	let { modal, onClose, onToggleItem, onSetAllUpdates, onApply }: Props = $props();

	let expandedPath = $state<string | null>(null);

	const updateCount = $derived(modal.planned.filter((p) => p.action === 'UPDATE').length);
	const createCount = $derived(modal.planned.filter((p) => p.action === 'CREATE').length);
	const unchangedCount = $derived(modal.planned.filter((p) => p.action === 'UNCHANGED').length);
	const selectedCount = $derived(
		modal.planned.filter((p) => modal.selected[p.relativePath]).length
	);

	function formatBytes(bytes: number): string {
		if (bytes < 1024) return `${bytes} B`;
		if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(1)} KB`;
		return `${(bytes / (1024 * 1024)).toFixed(1)} MB`;
	}
</script>

{#if modal.open}
	<div class="fixed inset-0 z-50 flex items-center justify-center bg-black/75 p-4 backdrop-blur-sm">
		<div
			class="flex max-h-[88vh] w-full max-w-3xl flex-col overflow-hidden rounded-2xl border border-zinc-800 bg-zinc-950 shadow-2xl"
		>
			<header class="flex items-center justify-between border-b border-zinc-800 px-5 py-3.5">
				<div>
					<h2 class="flex items-center gap-2 text-sm font-semibold text-zinc-100">
						<FilePlus2 class="h-4 w-4 text-amber-400" />
						Extract &amp; Write Files (ai-md-extract-and-create-files)
					</h2>
					<p class="mt-0.5 font-mono text-[11px] text-zinc-400">Target cwd: {modal.cwd}</p>
				</div>
				<button
					type="button"
					onclick={onClose}
					class="rounded-lg p-1 text-zinc-400 hover:bg-zinc-800 hover:text-zinc-100"
				>
					<X class="h-4 w-4" />
				</button>
			</header>

			<div class="flex-1 overflow-y-auto p-5">
				{#if modal.loading}
					<div class="flex items-center gap-2 py-8 text-sm text-zinc-400">
						<Loader2 class="h-4 w-4 animate-spin" /> Computing execution plan...
					</div>
				{:else if modal.results}
					<div class="space-y-2">
						<h3 class="text-xs font-semibold tracking-wider text-zinc-400 uppercase">
							Applied Results
						</h3>
						{#each modal.results as res (res.relativePath)}
							<div
								class="flex items-center justify-between rounded-lg border px-3 py-2 font-mono text-xs {res.ok
									? 'border-emerald-800/50 bg-emerald-950/20 text-emerald-200'
									: 'border-rose-800/50 bg-rose-950/20 text-rose-200'}"
							>
								<span>{res.output}</span>
							</div>
						{/each}
					</div>
				{:else if modal.planned.length === 0}
					<p class="py-6 text-sm text-zinc-400">No file code blocks detected in this message.</p>
				{:else}
					<div
						class="mb-4 flex flex-wrap items-center justify-between gap-2 rounded-lg border border-zinc-800 bg-zinc-900/70 px-3 py-2 text-xs"
					>
						<div class="flex items-center gap-3">
							<span class="text-emerald-400">+{createCount} create</span>
							<span class="text-amber-400">~{updateCount} update</span>
							<span class="text-zinc-500">={unchangedCount} unchanged</span>
						</div>

						{#if updateCount > 0}
							<div class="flex items-center gap-2">
								<span class="inline-flex items-center gap-1 text-amber-300">
									<FileWarning class="h-3.5 w-3.5" /> Overwrite existing?
								</span>
								<button
									type="button"
									onclick={() => onSetAllUpdates(true)}
									class="rounded border border-amber-500/40 bg-amber-500/10 px-2 py-0.5 text-[11px] text-amber-200 hover:bg-amber-500/20"
								>
									Overwrite all
								</button>
								<button
									type="button"
									onclick={() => onSetAllUpdates(false)}
									class="rounded border border-zinc-700 bg-zinc-800 px-2 py-0.5 text-[11px] text-zinc-300 hover:bg-zinc-700"
								>
									Skip updates
								</button>
							</div>
						{/if}
					</div>

					<div class="space-y-2">
						{#each modal.planned as item (item.relativePath)}
							<div class="rounded-lg border border-zinc-800 bg-zinc-900/40">
								<div class="flex items-center justify-between gap-3 px-3 py-2">
									<label class="flex flex-1 cursor-pointer items-center gap-2.5">
										<input
											type="checkbox"
											checked={Boolean(modal.selected[item.relativePath])}
											disabled={item.action === 'UNCHANGED' || item.action === 'ERROR'}
											onchange={() => onToggleItem(item.relativePath)}
											class="rounded border-zinc-600 bg-zinc-900 text-indigo-500"
										/>
										<span
											class="rounded px-1.5 py-0.5 font-mono text-[10px] font-bold {item.action ===
											'CREATE'
												? 'bg-emerald-500/20 text-emerald-300'
												: item.action === 'UPDATE'
													? 'bg-amber-500/20 text-amber-300'
													: 'bg-zinc-800 text-zinc-500'}"
										>
											{item.action}
										</span>
										<span class="font-mono text-xs text-zinc-200">{item.relativePath}</span>
										<span class="text-[11px] text-zinc-500">({formatBytes(item.sizeBytes)})</span>
									</label>

									<button
										type="button"
										onclick={() =>
											(expandedPath =
												expandedPath === item.relativePath ? null : item.relativePath)}
										class="text-xs text-indigo-400 hover:underline"
									>
										{expandedPath === item.relativePath ? 'Hide' : 'Preview'}
									</button>
								</div>

								{#if expandedPath === item.relativePath}
									<pre
										class="max-h-60 overflow-auto border-t border-zinc-800 bg-zinc-950 p-3 font-mono text-[11px] text-zinc-300">{item.normalizedNewContent}</pre>
								{/if}
							</div>
						{/each}
					</div>
				{/if}
			</div>

			<footer class="flex items-center justify-end gap-2 border-t border-zinc-800 px-5 py-3">
				<button
					type="button"
					onclick={onClose}
					class="rounded-lg border border-zinc-700 bg-zinc-900 px-3 py-1.5 text-xs text-zinc-300 hover:bg-zinc-800"
				>
					{modal.results ? 'Close' : 'Cancel'}
				</button>
				{#if !modal.results}
					<button
						type="button"
						disabled={modal.applying || selectedCount === 0}
						onclick={onApply}
						class="inline-flex items-center gap-1.5 rounded-lg bg-indigo-600 px-3.5 py-1.5 text-xs font-medium text-white transition hover:bg-indigo-500 disabled:opacity-50"
					>
						{#if modal.applying}
							<Loader2 class="h-3.5 w-3.5 animate-spin" /> Writing...
						{:else}
							<Check class="h-3.5 w-3.5" /> Apply Selected ({selectedCount})
						{/if}
					</button>
				{/if}
			</footer>
		</div>
	</div>
{/if}

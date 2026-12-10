<script lang="ts">
	import { FolderOpen, CornerDownLeft, Check } from '@lucide/svelte';

	interface Props {
		tabId: string;
		cwd: string;
		homeDir?: string;
		suggestions: string[];
		error: string;
		onRequestDirs: (tabId: string, partial: string) => void;
		onApplyCwd: (tabId: string, cwd: string) => void;
	}

	let { tabId, cwd, homeDir = '', suggestions, error, onRequestDirs, onApplyCwd }: Props = $props();

	function formatTilde(p: string): string {
		if (!homeDir) return p;
		if (p === homeDir) return '~';
		if (p.startsWith(`${homeDir}/`)) return `~/${p.slice(homeDir.length + 1)}`;
		return p;
	}

	let draft = $state('');
	let focused = $state(false);
	let activeIdx = $state(-1);
	let cwdFlash = $state(false);
	let prevCwd: string | undefined;
	let flashTimer: ReturnType<typeof setTimeout> | null = null;

	$effect(() => {
		draft = formatTilde(cwd);
		activeIdx = -1;
		if (cwd !== prevCwd) {
			const isFirst = prevCwd === undefined;
			prevCwd = cwd;
			if (!isFirst && !error) {
				cwdFlash = true;
				if (flashTimer) clearTimeout(flashTimer);
				flashTimer = setTimeout(() => {
					cwdFlash = false;
				}, 2000);
			}
		}
	});

	function handleInput(e: Event) {
		const target = e.currentTarget as HTMLInputElement;
		draft = target.value;
		activeIdx = -1;
		onRequestDirs(tabId, draft);
	}

	function pickSuggestion(item: string) {
		draft = formatTilde(item);
		activeIdx = -1;
		onRequestDirs(tabId, item);
	}

	function handleKeyDown(e: KeyboardEvent) {
		if (e.key === 'ArrowDown' && suggestions.length > 0) {
			e.preventDefault();
			activeIdx = (activeIdx + 1) % suggestions.length;
			return;
		}
		if (e.key === 'ArrowUp' && suggestions.length > 0) {
			e.preventDefault();
			activeIdx = (activeIdx - 1 + suggestions.length) % suggestions.length;
			return;
		}
		if (e.key === 'Tab' && suggestions.length > 0) {
			e.preventDefault();
			const pick = suggestions[activeIdx >= 0 ? activeIdx : 0];
			if (pick) pickSuggestion(pick);
			return;
		}
		if (e.key === 'Escape') {
			focused = false;
			return;
		}
		if (e.key === 'Enter') {
			e.preventDefault();
			if (activeIdx >= 0 && suggestions[activeIdx]) {
				pickSuggestion(suggestions[activeIdx]);
			} else {
				focused = false;
				onApplyCwd(tabId, draft);
			}
		}
	}
</script>

<div class="relative border-b border-zinc-800/80 bg-zinc-900/50 px-3 py-1">
	<div class="flex items-center gap-2">
		<span class="inline-flex items-center gap-1.5 text-xs font-medium text-zinc-400">
			<FolderOpen class="h-3.5 w-3.5 text-amber-400" />
			pwd
			{#if cwdFlash}
				<Check class="h-3.5 w-3.5 text-emerald-400 transition-opacity" />
			{/if}
		</span>

		<div class="relative flex-1">
			<input
				type="text"
				value={draft}
				oninput={handleInput}
				onfocus={() => {
					focused = true;
					onRequestDirs(tabId, draft);
				}}
				onblur={() => {
					setTimeout(() => {
						focused = false;
					}, 150);
				}}
				onkeydown={handleKeyDown}
				placeholder="Working directory..."
				class="w-full rounded-md border border-zinc-800 bg-zinc-950 px-3 py-1 font-mono text-xs text-zinc-100 placeholder-zinc-600 focus:border-indigo-500 focus:outline-none"
			/>

			{#if focused && suggestions.length > 0}
				<div
					class="absolute top-full right-0 left-0 z-40 mt-1 max-h-56 overflow-y-auto rounded-lg border border-zinc-700 bg-zinc-950 p-1 shadow-2xl"
				>
					{#each suggestions as item, idx (item)}
						<button
							type="button"
							onmousedown={(e) => {
								e.preventDefault();
								pickSuggestion(item);
							}}
							class="flex w-full items-center justify-between rounded px-2.5 py-1 text-left font-mono text-xs transition {idx ===
							activeIdx
								? 'bg-indigo-600/30 text-indigo-100'
								: 'text-zinc-300 hover:bg-zinc-800/80'}"
						>
							<span class="truncate">{formatTilde(item)}</span>
							<span class="text-[10px] text-zinc-500">Tab</span>
						</button>
					{/each}
				</div>
			{/if}
		</div>

		<button
			type="button"
			onclick={() => onApplyCwd(tabId, draft)}
			class="inline-flex items-center gap-1 rounded-md border border-zinc-700 bg-zinc-800 px-2.5 py-1 text-xs font-medium text-zinc-200 transition hover:bg-zinc-700"
		>
			<CornerDownLeft class="h-3 w-3" /> cd
		</button>
	</div>

	{#if error}
		<p class="mt-1 font-mono text-[11px] text-rose-400">{error}</p>
	{/if}
</div>

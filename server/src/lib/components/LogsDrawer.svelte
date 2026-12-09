<script lang="ts">
	import { Terminal, X } from '@lucide/svelte';
	import type { ActiveTaskDto, LogEntryDto } from '../../../../shared/types';

	interface Props {
		logs: LogEntryDto[];
		currentTask: ActiveTaskDto | null;
		onClose: () => void;
	}

	let { logs, currentTask, onClose }: Props = $props();
</script>

<aside class="flex w-full shrink-0 flex-col border-l border-zinc-800 bg-zinc-950 lg:w-96">
	<div class="flex items-center justify-between border-b border-zinc-800 px-4 py-2.5">
		<span class="flex items-center gap-2 text-xs font-semibold text-zinc-200">
			<Terminal class="h-3.5 w-3.5 text-indigo-400" /> Execution Queue &amp; Logs
		</span>
		<button
			type="button"
			onclick={onClose}
			class="rounded p-1 text-zinc-400 hover:bg-zinc-800 hover:text-zinc-200"
		>
			<X class="h-3.5 w-3.5" />
		</button>
	</div>

	{#if currentTask}
		<div class="border-b border-zinc-800 bg-amber-950/20 p-3">
			<div class="mb-1.5 text-xs font-semibold text-amber-300">
				Running {currentTask.lang.toUpperCase()} ({currentTask.idx}/{currentTask.total})
			</div>
			<pre
				class="max-h-40 overflow-auto font-mono text-[11px] whitespace-pre-wrap text-zinc-300">{currentTask.tail.join(
					'\n'
				) || 'Running...'}</pre>
		</div>
	{/if}

	<div class="flex-1 space-y-1.5 overflow-y-auto p-3 font-mono text-[11px]">
		{#each logs.slice().reverse() as entry, i (`${entry.ts}_${i}`)}
			<div class="flex gap-2 leading-snug">
				<span class="shrink-0 text-zinc-600">{entry.ts}</span>
				<span
					class={entry.level === 'error'
						? 'text-rose-400'
						: entry.level === 'warn'
							? 'text-amber-300'
							: entry.level === 'success'
								? 'text-emerald-400'
								: 'text-zinc-300'}
				>
					{entry.message}
				</span>
			</div>
		{/each}
	</div>
</aside>

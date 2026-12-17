<script lang="ts">
	import {
		CheckCircle2,
		Clock,
		Loader2,
		Maximize2,
		Minimize2,
		Square,
		Terminal,
		X,
		XCircle
	} from '@lucide/svelte';
	import type {
		ActiveTaskDto,
		CodeBlockResultDto,
		LogEntryDto
	} from '../../../../shared/frontend/get_state/out';

	interface Props {
		queueOpen: boolean;
		logsOpen: boolean;
		queueDepth: number;
		currentTask: ActiveTaskDto | null;
		finishedResults: CodeBlockResultDto[];
		logs: LogEntryDto[];
		onCancelTask: (taskId?: number) => void;
		onCloseQueue: () => void;
		onCloseLogs: () => void;
	}

	let {
		queueOpen,
		logsOpen,
		queueDepth,
		currentTask,
		finishedResults,
		logs,
		onCancelTask,
		onCloseQueue,
		onCloseLogs
	}: Props = $props();

	let fullscreenTask = $state(false);
</script>

<aside class="flex w-full shrink-0 flex-col border-l border-zinc-800 bg-zinc-950 lg:w-96">
	{#if queueOpen}
		<section class="flex min-h-0 flex-col {logsOpen ? 'max-h-[55%] border-b border-zinc-800' : 'flex-1'}">
			<div class="flex items-center justify-between border-b border-zinc-800 px-4 py-2">
				<span class="flex items-center gap-2 text-xs font-semibold text-zinc-200">
					<Clock class="h-3.5 w-3.5 text-amber-400" /> Execution Queue
				</span>
				<button
					type="button"
					onclick={onCloseQueue}
					class="rounded p-1 text-zinc-400 hover:bg-zinc-800 hover:text-zinc-200"
					title="Close Execution Queue"
				>
					<X class="h-3.5 w-3.5" />
				</button>
			</div>

			<div class="flex-1 space-y-3 overflow-y-auto p-3 text-xs">
				<!-- 1. Will be executed -->
				<div class="rounded-lg border border-zinc-800 bg-zinc-900/50 p-2.5">
					<div class="mb-1 flex items-center justify-between text-[11px] font-semibold tracking-wider text-zinc-400 uppercase">
						<span>Will be executed</span>
						<span class="rounded bg-zinc-800 px-1.5 py-0.5 font-mono text-[10px] text-zinc-300">
							{queueDepth}
						</span>
					</div>
					{#if queueDepth === 0}
						<p class="text-[11px] text-zinc-500">No pending commands in queue.</p>
					{:else}
						<p class="text-[11px] text-zinc-300">
							{queueDepth} command{queueDepth === 1 ? '' : 's'} queued after current task.
						</p>
					{/if}
				</div>

				<!-- 2. Currently executing -->
				<div class="rounded-lg border {currentTask ? 'border-amber-700/60 bg-amber-950/20' : 'border-zinc-800 bg-zinc-900/50'} p-2.5">
					<div class="mb-1.5 flex items-center justify-between gap-2">
						<span class="text-[11px] font-semibold tracking-wider text-amber-300 uppercase">
							Currently executing
						</span>
						{#if currentTask}
							<div class="flex items-center gap-1">
								<button
									type="button"
									onclick={() => (fullscreenTask = true)}
									class="rounded border border-zinc-700 bg-zinc-900 p-1 text-zinc-300 hover:bg-zinc-800"
									title="Fullscreen output"
								>
									<Maximize2 class="h-3 w-3" />
								</button>
								<button
									type="button"
									onclick={() => onCancelTask(currentTask.taskId)}
									class="inline-flex items-center gap-1 rounded border border-rose-500/40 bg-rose-500/15 px-2 py-0.5 text-[11px] font-medium text-rose-200 hover:bg-rose-500/25"
									title="Stop running command"
								>
									<Square class="h-2.5 w-2.5 fill-current" /> Stop
								</button>
							</div>
						{/if}
					</div>

					{#if currentTask}
						<div class="flex items-center gap-1.5 font-mono text-[11px] text-amber-200">
							<Loader2 class="h-3 w-3 animate-spin" />
							<span>
								{currentTask.lang.toUpperCase()} ({currentTask.idx}/{currentTask.total}) · {currentTask.tabId}
							</span>
						</div>
						{#if currentTask.tail.length > 0}
							<pre
								class="mt-1.5 max-h-28 overflow-auto rounded bg-zinc-950/80 p-2 font-mono text-[11px] whitespace-pre-wrap text-zinc-300">{currentTask.tail.join('\n')}</pre>
						{/if}
					{:else}
						<p class="text-[11px] text-zinc-500">Idle.</p>
					{/if}
				</div>

				<!-- 3. Finished -->
				<div class="rounded-lg border border-zinc-800 bg-zinc-900/50 p-2.5">
					<div class="mb-1.5 flex items-center justify-between text-[11px] font-semibold tracking-wider text-zinc-400 uppercase">
						<span>Finished</span>
						<span class="rounded bg-zinc-800 px-1.5 py-0.5 font-mono text-[10px] text-zinc-300">
							{finishedResults.length}
						</span>
					</div>
					{#if finishedResults.length === 0}
						<p class="text-[11px] text-zinc-500">No completed commands yet.</p>
					{:else}
						<div class="max-h-48 space-y-1.5 overflow-y-auto">
							{#each finishedResults.slice().reverse() as res (res.blockId)}
								<div class="flex items-center justify-between gap-2 rounded border border-zinc-800/80 bg-zinc-950/70 px-2 py-1 text-[11px]">
									<div class="flex min-w-0 items-center gap-1.5">
										{#if res.ok}
											<CheckCircle2 class="h-3 w-3 shrink-0 text-emerald-400" />
										{:else}
											<XCircle class="h-3 w-3 shrink-0 text-rose-400" />
										{/if}
										<span class="truncate font-mono text-zinc-200">{res.lang || res.action}</span>
										{#if res.path}
											<span class="truncate font-mono text-[10px] text-zinc-500">{res.path}</span>
										{/if}
									</div>
									<span class="shrink-0 font-mono text-[10px] text-zinc-400">
										{res.cancelled ? 'cancelled' : res.timedOut ? 'timeout' : `exit ${res.exitCode}`}
									</span>
								</div>
							{/each}
						</div>
					{/if}
				</div>
			</div>
		</section>
	{/if}

	{#if logsOpen}
		<section class="flex min-h-0 flex-1 flex-col">
			<div class="flex items-center justify-between border-b border-zinc-800 px-4 py-2">
				<span class="flex items-center gap-2 text-xs font-semibold text-zinc-200">
					<Terminal class="h-3.5 w-3.5 text-indigo-400" /> Logs
				</span>
				<button
					type="button"
					onclick={onCloseLogs}
					class="rounded p-1 text-zinc-400 hover:bg-zinc-800 hover:text-zinc-200"
					title="Close Logs"
				>
					<X class="h-3.5 w-3.5" />
				</button>
			</div>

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
		</section>
	{/if}
</aside>

{#if fullscreenTask && currentTask}
	<div class="fixed inset-0 z-50 flex items-center justify-center bg-black/80 p-6 backdrop-blur-sm">
		<div class="flex h-[85vh] w-full max-w-5xl flex-col rounded-xl border border-amber-700/60 bg-zinc-950 shadow-2xl">
			<div class="flex items-center justify-between border-b border-zinc-800 px-4 py-3">
				<div class="flex items-center gap-2 text-sm font-semibold text-amber-300">
					<Loader2 class="h-4 w-4 animate-spin" />
					<span>
						Running {currentTask.lang.toUpperCase()} ({currentTask.idx}/{currentTask.total}) · {currentTask.tabId}
					</span>
				</div>
				<div class="flex items-center gap-2">
					<button
						type="button"
						onclick={() => onCancelTask(currentTask.taskId)}
						class="inline-flex items-center gap-1 rounded-md border border-rose-500/40 bg-rose-500/15 px-2.5 py-1 text-xs font-medium text-rose-200 hover:bg-rose-500/25"
					>
						<Square class="h-3 w-3 fill-current" /> Stop
					</button>
					<button
						type="button"
						onclick={() => (fullscreenTask = false)}
						class="rounded-md border border-zinc-700 bg-zinc-900 p-1.5 text-zinc-300 hover:bg-zinc-800"
						title="Exit fullscreen"
					>
						<Minimize2 class="h-4 w-4" />
					</button>
				</div>
			</div>
			<pre class="flex-1 overflow-auto p-4 font-mono text-xs whitespace-pre-wrap text-zinc-200">{currentTask.tail.join('\n') || '(no output yet)'}</pre>
		</div>
	</div>
{/if}

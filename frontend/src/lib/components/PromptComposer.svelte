<script lang="ts">
	import {
		ArrowDown,
		ArrowUp,
		Check,
		ListPlus,
		Pencil,
		Send,
		Trash2,
		X
	} from '@lucide/svelte';
	import type { PromptQueueConfig } from '../../../../shared/frontend/settings/global';
	import type { QueuedPromptItem } from '../../../../shared/frontend/settings/chat';

	interface Props {
		tabId: string;
		isPrinting: boolean;
		tabHasActiveTask: boolean;
		showJumpToBottom: boolean;
		promptQueueDelayMs?: number;
		promptQueue: QueuedPromptItem[];
		promptQueueConfig: PromptQueueConfig;
		onJumpToBottom: () => void;
		onSubmit: (tabId: string, text: string) => void;
		onEnqueue: (tabId: string, text: string) => void;
		onRemoveQueued: (tabId: string, id: string) => void;
		onUpdateQueued: (tabId: string, id: string, text: string) => void;
		onClearQueue: (tabId: string) => void;
		onMoveQueued: (tabId: string, id: string, direction: 'up' | 'down') => void;
		onSendQueuedNow: (tabId: string, id?: string) => void;
		onUpdateQueueConfig: (patch: Partial<PromptQueueConfig>) => void;
	}

	let {
		tabId,
		isPrinting,
		tabHasActiveTask,
		showJumpToBottom,
		promptQueueDelayMs,
		promptQueue,
		promptQueueConfig,
		onJumpToBottom,
		onSubmit,
		onEnqueue,
		onRemoveQueued,
		onUpdateQueued,
		onClearQueue,
		onMoveQueued,
		onSendQueuedNow,
		onUpdateQueueConfig
	}: Props = $props();

	let drafts = $state<Record<string, string>>({});
	let sentUndoStacks = $state<Record<string, string[]>>({});
	let textareaEl = $state<HTMLTextAreaElement | null>(null);
	let editingId = $state<string | null>(null);
	let editingText = $state('');
	let delayRemainingMs = $state(0);

	$effect(() => {
		const delayMs = promptQueueDelayMs;
		if (delayMs == null || delayMs <= 0) {
			delayRemainingMs = 0;
			return;
		}
		const deadline = Date.now() + delayMs;
		delayRemainingMs = delayMs;
		const timer = setInterval(() => {
			delayRemainingMs = Math.max(0, deadline - Date.now());
		}, 50);
		return () => clearInterval(timer);
	});

	const text = $derived(drafts[tabId] ?? '');
	const isBusy = $derived(isPrinting || tabHasActiveTask);

	function setDraft(value: string) {
		drafts = { ...drafts, [tabId]: value };
	}

	function clearTextareaWithUndo() {
		const el = textareaEl;
		if (el) {
			el.focus();
			el.select();
			const deleted = document.execCommand('delete', false);
			if (!deleted || el.value !== '') {
				el.value = '';
			}
		}
		setDraft('');
	}

	function handlePrimaryAction() {
		const trimmed = text.trim();
		if (!trimmed) return;
		const prevStack = sentUndoStacks[tabId] ?? [];
		sentUndoStacks = {
			...sentUndoStacks,
			[tabId]: [...prevStack.slice(-19), text]
		};
		if (isBusy) {
			onEnqueue(tabId, trimmed);
		} else {
			onSubmit(tabId, trimmed);
		}
		clearTextareaWithUndo();
	}

	function startEdit(item: QueuedPromptItem) {
		editingId = item.id;
		editingText = item.text;
	}

	function cancelEdit() {
		editingId = null;
		editingText = '';
	}

	function saveEdit(id: string) {
		const trimmed = editingText.trim();
		if (!trimmed) return;
		onUpdateQueued(tabId, id, trimmed);
		cancelEdit();
	}
</script>

<div class="border-t border-zinc-800 bg-zinc-950 px-3 py-2">
	<div class="mx-auto max-w-5xl space-y-2">
		{#if promptQueue.length > 0}
			<div class="rounded-lg border border-zinc-800 bg-zinc-900/70 p-2 text-xs">
				<div class="mb-1.5 flex flex-wrap items-center justify-between gap-2">
					<div class="flex flex-wrap items-center gap-3">
						<span class="font-semibold text-indigo-300">
							Queued Prompts ({promptQueue.length})
						</span>
						{#if promptQueueDelayMs != null && promptQueueDelayMs > 0}
							<svg class="h-4 w-4 -rotate-90" viewBox="0 0 20 20" role="img" aria-label="Waiting before auto-send">
								<circle cx="10" cy="10" r="8" fill="none" stroke="currentColor" stroke-width="2" class="text-zinc-700" />
								<circle cx="10" cy="10" r="8" fill="none" stroke="currentColor" stroke-width="2"
									class="text-indigo-400 transition-[stroke-dashoffset] duration-75"
									stroke-dasharray="50.27" stroke-dashoffset={50.27 * (1 - Math.max(0, delayRemainingMs) / promptQueueDelayMs)} />
							</svg>
						{/if}
						<label class="inline-flex items-center gap-1.5 text-[11px] text-zinc-300">
							<input
								type="checkbox"
								checked={promptQueueConfig.autoSend}
								onchange={(e) =>
									onUpdateQueueConfig({ autoSend: (e.currentTarget as HTMLInputElement).checked })}
								class="h-3.5 w-3.5 accent-indigo-500"
							/>
							Auto-send
						</label>
						<label class="inline-flex items-center gap-1.5 text-[11px] text-zinc-300">
							<input
								type="checkbox"
								checked={promptQueueConfig.onlyIfNoCommands}
								onchange={(e) =>
									onUpdateQueueConfig({
										onlyIfNoCommands: (e.currentTarget as HTMLInputElement).checked
									})}
								class="h-3.5 w-3.5 accent-indigo-500"
							/>
							Send from queue only if didn't find command to execute
						</label>
						<label class="inline-flex items-center gap-1.5 text-[11px] text-zinc-300">
							<input
								type="checkbox"
								checked={promptQueueConfig.combineAll}
								onchange={(e) =>
									onUpdateQueueConfig({
										combineAll: (e.currentTarget as HTMLInputElement).checked
									})}
								class="h-3.5 w-3.5 accent-indigo-500"
							/>
							Combine all
						</label>
					</div>
					<button
						type="button"
						onclick={() => onClearQueue(tabId)}
						class="inline-flex items-center gap-1 rounded border border-zinc-700 bg-zinc-800 px-2 py-0.5 text-[11px] text-zinc-300 hover:border-rose-500/50 hover:text-rose-300"
					>
						<Trash2 class="h-3 w-3" /> Clear
					</button>
				</div>

				<div class="max-h-40 space-y-1 overflow-y-auto">
					{#each promptQueue as item, idx (item.id)}
						<div class="flex items-start gap-2 rounded border border-zinc-800 bg-zinc-950/70 px-2 py-1.5">
							<span class="mt-0.5 font-mono text-[10px] text-zinc-500">#{idx + 1}</span>
							{#if editingId === item.id}
								<textarea
									bind:value={editingText}
									rows={2}
									onkeydown={(e) => {
										if (e.key === 'Enter' && (e.ctrlKey || e.metaKey)) {
											e.preventDefault();
											saveEdit(item.id);
										} else if (e.key === 'Escape') {
											cancelEdit();
										}
									}}
									class="flex-1 resize-y rounded border border-indigo-500/60 bg-zinc-900 px-2 py-1 text-xs text-zinc-100 focus:outline-none"
								></textarea>
								<button
									type="button"
									onclick={() => saveEdit(item.id)}
									class="rounded p-1 text-emerald-400 hover:bg-zinc-800"
									title="Save"
								>
									<Check class="h-3.5 w-3.5" />
								</button>
								<button
									type="button"
									onclick={cancelEdit}
									class="rounded p-1 text-zinc-400 hover:bg-zinc-800"
									title="Cancel"
								>
									<X class="h-3.5 w-3.5" />
								</button>
							{:else}
								<p class="line-clamp-2 flex-1 whitespace-pre-wrap text-zinc-200">{item.text}</p>
								<div class="flex shrink-0 items-center gap-0.5">
									<button
										type="button"
										disabled={idx === 0}
										onclick={() => onMoveQueued(tabId, item.id, 'up')}
										class="rounded p-1 text-zinc-400 hover:bg-zinc-800 hover:text-zinc-200 disabled:opacity-30"
										title="Move up"
									>
										<ArrowUp class="h-3 w-3" />
									</button>
									<button
										type="button"
										disabled={idx === promptQueue.length - 1}
										onclick={() => onMoveQueued(tabId, item.id, 'down')}
										class="rounded p-1 text-zinc-400 hover:bg-zinc-800 hover:text-zinc-200 disabled:opacity-30"
										title="Move down"
									>
										<ArrowDown class="h-3 w-3" />
									</button>
									<button
										type="button"
										onclick={() => startEdit(item)}
										class="rounded p-1 text-zinc-400 hover:bg-zinc-800 hover:text-zinc-200"
										title="Edit"
									>
										<Pencil class="h-3 w-3" />
									</button>
									<button
										type="button"
										disabled={isPrinting}
										onclick={() => onSendQueuedNow(tabId, item.id)}
										class="rounded px-1.5 py-0.5 text-[10px] font-medium text-indigo-300 hover:bg-indigo-500/20 disabled:opacity-40"
										title="Send immediately"
									>
										Send now
									</button>
									<button
										type="button"
										onclick={() => onRemoveQueued(tabId, item.id)}
										class="rounded p-1 text-zinc-400 hover:bg-zinc-800 hover:text-rose-300"
										title="Remove"
									>
										<X class="h-3 w-3" />
									</button>
								</div>
							{/if}
						</div>
					{/each}
				</div>
			</div>
		{/if}

		<div class="flex items-end gap-2">
			<textarea
				bind:this={textareaEl}
				value={text}
				oninput={(e) => setDraft((e.currentTarget as HTMLTextAreaElement).value)}
				rows={6}
				placeholder={isBusy
					? `Queue prompt for tab [${tabId}] (Ctrl+Enter to queue)...`
					: `Send prompt to tab [${tabId}] (Ctrl+Enter to submit)...`}
				onkeydown={(e) => {
					if (e.key === 'Enter' && (e.ctrlKey || e.metaKey)) {
						e.preventDefault();
						handlePrimaryAction();
						return;
					}
					if ((e.ctrlKey || e.metaKey) && !e.shiftKey && !e.altKey && e.key.toLowerCase() === 'z') {
						const el = e.currentTarget as HTMLTextAreaElement;
						if (el.value === '') {
							const stack = sentUndoStacks[tabId];
							if (stack && stack.length > 0) {
								e.preventDefault();
								const restored = stack[stack.length - 1] ?? '';
								sentUndoStacks = { ...sentUndoStacks, [tabId]: stack.slice(0, -1) };
								el.value = restored;
								setDraft(restored);
								el.setSelectionRange(restored.length, restored.length);
							}
						}
					}
				}}
				class="flex-1 resize-y rounded-lg border border-zinc-800 bg-zinc-900 px-2.5 py-1.5 text-xs text-zinc-100 placeholder-zinc-500 focus:border-indigo-500 focus:outline-none"
			></textarea>
			<div class="flex shrink-0 flex-col items-stretch gap-1.5">
				{#if showJumpToBottom}
					<button
						type="button"
						onclick={onJumpToBottom}
						class="inline-flex h-7 items-center justify-center gap-1 rounded-lg border border-indigo-500/50 bg-zinc-900 px-2.5 text-[11px] font-medium text-indigo-200 transition hover:bg-zinc-800"
						title="Jump to bottom"
					>
						<ArrowDown class="h-3.5 w-3.5" /> Bottom
					</button>
				{/if}
				<button
					type="button"
					disabled={!text.trim()}
					onclick={handlePrimaryAction}
					class="inline-flex h-8 items-center justify-center gap-1.5 rounded-lg px-3 text-xs font-semibold text-white transition disabled:opacity-40 {isBusy
						? 'bg-amber-600 hover:bg-amber-500'
						: 'bg-indigo-600 hover:bg-indigo-500'}"
				>
					{#if isBusy}
						<ListPlus class="h-3.5 w-3.5" /> Queue
					{:else}
						<Send class="h-3.5 w-3.5" /> Send
					{/if}
				</button>
			</div>
		</div>
	</div>
</div>

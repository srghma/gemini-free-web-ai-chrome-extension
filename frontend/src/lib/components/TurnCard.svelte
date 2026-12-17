<script lang="ts">
	import {
		Bot,
		Brain,
		Check,
		ChevronDown,
		ChevronRight,
		Code2,
		Copy,
		FolderUp,
		Play,
		Send,
		User
	} from '@lucide/svelte';
	import { Except_getD } from '@core/types';
	import {
		extractBlockCommands,
		getCommandParseOptions,
		summarizeTurnCommandsFromTokens
	} from '../shared/commandParser';
	import { parseMarkdownFilesFromTokens } from '../shared/mdExtractor';
	import {
		scanResponseTokens,
		tokensToResponseSegments
	} from '../shared/responseBlocks';
	import type { CodeBlockResultDto, ExtractedTurn } from '../shared/types';
	import { uiConfig } from '../ui/uiConfig.svelte';
	import CodeBlockCard from './CodeBlockCard.svelte';
	import ProseMarkdown from './ProseMarkdown.svelte';

	interface Props {
		tabId: string;
		provider?: string;
		turn: ExtractedTurn;
		autoExecute: boolean;
		runningBlocks: Record<string, boolean>;
		codeResults: Record<string, CodeBlockResultDto>;
		onExecuteBlock: (blockId: string, lang: string, code: string) => void;
		onWriteBlock: (blockId: string, path: string, code: string) => void;
		onExtractMessage: (tabId: string, rawMarkdown: string) => void;
		onRunTurnCommands: (
			tabId: string,
			turnId: string,
			selectedBlocks?: Array<{ blockId: string; lang: string; code: string }>
		) => void;
		onSendResult: (tabId: string, result: CodeBlockResultDto) => void;
		onSendBatchResults: (tabId: string, results: CodeBlockResultDto[]) => void;
		onCancelBlock?: (blockId: string) => void;
		onEditTurn?: (tabId: string, turnId: string, chatContent: string) => void;
	}

	let {
		tabId,
		provider = 'aistudio',
		turn,
		autoExecute,
		runningBlocks,
		codeResults,
		onExecuteBlock,
		onWriteBlock,
		onExtractMessage,
		onRunTurnCommands,
		onSendResult,
		onSendBatchResults,
		onCancelBlock,
		onEditTurn
	}: Props = $props();

	let rawMode = $state(false);
	let editDraft = $state('');
	let showThinking = $state(false);
	let userExpandedOverride = $state<boolean | null>(null);
	let turnCopied = $state(false);
	let batchCopied = $state(false);
	let selectedBlockIds = $state<Record<string, boolean>>({});

	const providerLabel = $derived(
		provider === 'chatgpt'
			? 'CHATGPT'
			: provider === 'deepseek'
				? 'DEEPSEEK'
				: provider === 'qwen'
					? 'QWEN'
					: 'GEMINI'
	);

	const userIsFoldable = $derived.by(() => {
		const content = turn.userContent ?? '';
		return content.split('\n').length > 2 || content.length > 160;
	});

	const isUserExpanded = $derived(userExpandedOverride ?? !uiConfig.value.foldUserMessages);

	const fullAiMarkdown = $derived.by(() => {
		let base = turn.chatContent ?? '';
		if (base && !base.includes('```') && turn.codeBlocks.length > 0) {
			const missing = turn.codeBlocks.filter((cb) => !base.includes(cb.code.trim()));
			if (missing.length > 0) {
				base += missing.map((cb) => `\n\n\`\`\`${cb.language}\n${cb.code}\n\`\`\``).join('');
			}
		}
		return base;
	});

	const commandParseOptions = $derived({
		...getCommandParseOptions(provider),
		allowEmptyLangExecute: uiConfig.value.allowEmptyLangExecute
	});

	const allowEmptyLangExecute = $derived(Boolean(commandParseOptions.allowEmptyLangExecute));
	const tokens = $derived(scanResponseTokens(fullAiMarkdown, turn.id));
	const segments = $derived(tokensToResponseSegments(tokens));
	const fileCount = $derived(parseMarkdownFilesFromTokens(tokens).length);
	const turnSummary = $derived(
		turn.type === 'user'
			? null
			: summarizeTurnCommandsFromTokens(turn, tokens, commandParseOptions)
	);
	const autoExecCommands = $derived(
		turnSummary ? Except_getD(turnSummary.autoExecResult, []) : []
	);
	const runnableSegments = $derived(
		segments
			.filter((seg): seg is Extract<typeof seg, { kind: 'code' }> => seg.kind === 'code')
			.map((seg) => ({
				seg,
				commands: extractBlockCommands(seg.language, seg.code, commandParseOptions)
			}))
			.filter((item) => item.commands.length > 0)
	);
	const selectedSegments = $derived(
		runnableSegments.filter((item) => Boolean(selectedBlockIds[item.seg.id]))
	);
	const hasSelection = $derived(selectedSegments.length > 0);
	const detectedCommands = $derived(turnSummary ? turnSummary.manualCommands : []);
	const runButtonCount = $derived(
		hasSelection
			? selectedSegments.reduce((sum, item) => sum + item.commands.length, 0)
			: detectedCommands.length
	);

	const executedBlockResults = $derived.by(() => {
		const list: CodeBlockResultDto[] = [];
		for (const seg of segments) {
			if (seg.kind !== 'code') continue;
			const res = codeResults[seg.id];
			if (res && res.action === 'execute' && res.formattedReply) {
				list.push(res);
			}
		}
		return list;
	});

	const batchReplyText = $derived(
		executedBlockResults
			.map((res) => (res.formattedReply ?? '').trim())
			.filter(Boolean)
			.join('\n\n')
	);

	async function copyText(text: string, which: 'turn' | 'batch') {
		if (!text) return;
		try {
			await navigator.clipboard.writeText(text);
			if (which === 'turn') {
				turnCopied = true;
				setTimeout(() => {
					turnCopied = false;
				}, 1500);
			} else {
				batchCopied = true;
				setTimeout(() => {
					batchCopied = false;
				}, 1500);
			}
		} catch {
			// Ignore clipboard failures
		}
	}
</script>

{#if turn.type === 'user' && turn.userContent}
	<article
		class="rounded-xl border border-cyan-900/50 bg-cyan-950/20 {uiConfig.value.compactMode
			? 'p-2.5'
			: 'p-4'}"
	>
		<header class="mb-1.5 flex items-center justify-between gap-2 text-xs font-semibold text-cyan-300">
			<div class="flex items-center gap-2">
				<User class="h-3.5 w-3.5" />
				<span>USER</span>
				<span class="font-mono text-[10px] text-zinc-500">{turn.id}</span>
			</div>
			<div class="flex items-center gap-1.5">
				<button
					type="button"
					onclick={() => void copyText(turn.userContent ?? '', 'turn')}
					class="inline-flex items-center gap-1 rounded border border-cyan-800/60 bg-cyan-950/50 px-2 py-0.5 text-[11px] font-medium text-cyan-200 hover:bg-cyan-900/50"
					title="Copy user message"
				>
					{#if turnCopied}
						<Check class="h-3 w-3 text-emerald-400" /> Copied
					{:else}
						<Copy class="h-3 w-3" /> Copy
					{/if}
				</button>
				{#if userIsFoldable}
					<button
						type="button"
						onclick={() => (userExpandedOverride = !isUserExpanded)}
						class="inline-flex items-center gap-1 rounded border border-cyan-800/60 bg-cyan-950/50 px-2 py-0.5 text-[11px] font-medium text-cyan-200 hover:bg-cyan-900/50"
					>
						{#if isUserExpanded}
							<ChevronDown class="h-3 w-3" /> Fold
						{:else}
							<ChevronRight class="h-3 w-3" /> Unfold
						{/if}
					</button>
				{/if}
			</div>
		</header>
		<pre
			class="font-sans text-sm leading-relaxed whitespace-pre-wrap text-zinc-100 {isUserExpanded ||
			!userIsFoldable
				? ''
				: 'line-clamp-2'}">{turn.userContent}</pre>
	</article>
{:else}
	<article
		class="rounded-xl border border-zinc-800 bg-zinc-900/40 {uiConfig.value.compactMode
			? 'p-2.5'
			: 'p-4'}"
	>
		<header
			class="{uiConfig.value.compactMode
				? 'mb-2'
				: 'mb-3'} flex flex-wrap items-center justify-between gap-2"
		>
			<div class="flex items-center gap-2 text-xs font-semibold text-emerald-300">
				<Bot class="h-4 w-4" />
				<span>{providerLabel}</span>
				<span class="rounded bg-zinc-800 px-1.5 py-0.5 font-mono text-[10px] text-zinc-400">
					{turn.status}
				</span>
				{#if detectedCommands.length > 0}
					<span
						class="rounded bg-emerald-500/15 px-1.5 py-0.5 font-mono text-[10px] text-emerald-300"
					>
						{detectedCommands.length} cmd{detectedCommands.length === 1 ? '' : 's'}
					</span>
				{/if}
			</div>

			<div class="flex flex-wrap items-center gap-1.5">
				{#if executedBlockResults.length > 0}
					<button
						type="button"
						onclick={() => void copyText(batchReplyText, 'batch')}
						class="inline-flex items-center gap-1 rounded-md border border-zinc-700 bg-zinc-800/80 px-2 py-1 text-xs font-medium text-zinc-200 hover:bg-zinc-700"
						title="Copy all executed command responses in this turn"
					>
						{#if batchCopied}
							<Check class="h-3 w-3 text-emerald-400" /> Copied
						{:else}
							<Copy class="h-3 w-3" /> Copy {executedBlockResults.length}
						{/if}
					</button>

					<button
						type="button"
						onclick={() => onSendBatchResults(tabId, executedBlockResults)}
						class="inline-flex items-center gap-1 rounded-md border border-indigo-500/40 bg-indigo-500/15 px-2.5 py-1 text-xs font-medium text-indigo-200 hover:bg-indigo-500/25"
						title="Send all executed command responses in this turn as a batch"
					>
						<Send class="h-3 w-3" /> Send {executedBlockResults.length} Cmd{executedBlockResults.length ===
						1
							? ''
							: 's'}
					</button>
				{/if}

				{#if runButtonCount > 0 && (!autoExecute || autoExecCommands.length === 0 || hasSelection)}
					<button
						type="button"
						onclick={() =>
							onRunTurnCommands(
								tabId,
								turn.id,
								hasSelection
									? selectedSegments.map((item) => ({
											blockId: item.seg.id,
											lang: item.seg.language,
											code: item.seg.code
										}))
									: undefined
							)}
						class="inline-flex items-center gap-1 rounded-md border border-emerald-500/40 bg-emerald-500/15 px-2.5 py-1 text-xs font-medium text-emerald-300 hover:bg-emerald-500/25"
					>
						<Play class="h-3 w-3" />
						{#if hasSelection}
							Run {runButtonCount} Selected Cmd(s)
						{:else}
							Run {runButtonCount} Cmd(s)
						{/if}
					</button>
				{/if}

				{#if fileCount > 0}
					<button
						type="button"
						onclick={() => onExtractMessage(tabId, fullAiMarkdown)}
						class="inline-flex items-center gap-1 rounded-md border border-amber-500/40 bg-amber-500/10 px-2.5 py-1 text-xs font-medium text-amber-300 hover:bg-amber-500/20"
						title="Run ai-md-extract-and-create-files on this message"
					>
						<FolderUp class="h-3.5 w-3.5" /> Extract Files ({fileCount})
					</button>
				{/if}

				<button
					type="button"
					onclick={() => void copyText(fullAiMarkdown || turn.thinkingContent || '', 'turn')}
					class="inline-flex items-center gap-1 rounded-md border border-zinc-700 bg-zinc-800/80 px-2 py-1 text-xs text-zinc-300 transition hover:bg-zinc-800"
					title="Copy AI message markdown"
				>
					{#if turnCopied}
						<Check class="h-3.5 w-3.5 text-emerald-400" /> Copied
					{:else}
						<Copy class="h-3.5 w-3.5" /> Copy
					{/if}
				</button>

				<button
					type="button"
					onclick={() => {
						if (!rawMode) editDraft = fullAiMarkdown;
						rawMode = !rawMode;
					}}
					class="inline-flex items-center gap-1 rounded-md border px-2 py-1 text-xs transition {rawMode
						? 'border-indigo-500/50 bg-indigo-500/15 text-indigo-200'
						: 'border-zinc-700 bg-zinc-800/80 text-zinc-300 hover:bg-zinc-800'}"
				>
					<Code2 class="h-3.5 w-3.5" />
					{rawMode ? 'Rendered' : 'Raw'}
				</button>
			</div>
		</header>

		{#if turn.thinkingContent}
			<div class="mb-2 rounded-lg border border-purple-900/40 bg-purple-950/15">
				<button
					type="button"
					onclick={() => (showThinking = !showThinking)}
					class="flex w-full items-center gap-1.5 px-3 py-1.5 text-left text-xs font-medium text-purple-300"
				>
					{#if showThinking}
						<ChevronDown class="h-3.5 w-3.5" />
					{:else}
						<ChevronRight class="h-3.5 w-3.5" />
					{/if}
					<Brain class="h-3.5 w-3.5" />
					<span>Thinking ({turn.thinkingContent.length} chars)</span>
				</button>
				{#if showThinking}
					<pre
						class="border-t border-purple-900/40 p-2.5 font-mono text-xs whitespace-pre-wrap text-purple-200/80">{turn.thinkingContent}</pre>
				{/if}
			</div>
		{/if}

		{#if rawMode}
			<div class="space-y-2">
				<textarea
					bind:value={editDraft}
					rows={Math.min(28, Math.max(6, editDraft.split('\n').length + 1))}
					onkeydown={(e) => {
						if ((e.ctrlKey || e.metaKey) && e.key === 'Enter') {
							e.preventDefault();
							onEditTurn?.(tabId, turn.id, editDraft);
							rawMode = false;
						}
					}}
					class="w-full rounded-lg border border-zinc-700 bg-zinc-950 p-2.5 font-mono text-xs text-zinc-200 focus:border-indigo-500 focus:outline-none"
				></textarea>
				<div class="flex items-center justify-between gap-2">
					<span class="text-[11px] text-zinc-400">
						{editDraft !== fullAiMarkdown ? 'Unsaved changes · Ctrl+Enter to save' : 'Raw markdown (editable)'}
					</span>
					<div class="flex items-center gap-1.5">
						<button
							type="button"
							onclick={() => {
								editDraft = fullAiMarkdown;
								rawMode = false;
							}}
							class="rounded-md border border-zinc-700 bg-zinc-800/80 px-2.5 py-1 text-xs text-zinc-300 hover:bg-zinc-800"
						>
							Cancel
						</button>
						<button
							type="button"
							onclick={() => {
								onEditTurn?.(tabId, turn.id, editDraft);
								rawMode = false;
							}}
							class="rounded-md border border-indigo-500/50 bg-indigo-500/20 px-2.5 py-1 text-xs font-medium text-indigo-200 hover:bg-indigo-500/30"
						>
							Save
						</button>
					</div>
				</div>
			</div>
		{:else}
			<div class={uiConfig.value.compactMode ? 'space-y-1.5' : 'space-y-2'}>
				{#each segments as seg (seg.id)}
					{#if seg.kind === 'prose'}
						<ProseMarkdown text={seg.text} />
					{:else}
						<CodeBlockCard
							blockId={seg.id}
							language={seg.language}
							code={seg.code}
							detectedPath={seg.detectedPath}
							{allowEmptyLangExecute}
							selected={Boolean(selectedBlockIds[seg.id])}
							onToggleSelect={(bId) => {
								selectedBlockIds = { ...selectedBlockIds, [bId]: !selectedBlockIds[bId] };
							}}
							running={Boolean(runningBlocks[seg.id])}
							result={codeResults[seg.id]}
							onExecute={onExecuteBlock}
							onWrite={onWriteBlock}
							onCancel={onCancelBlock}
							onSendResult={(res) => onSendResult(tabId, res)}
						/>
					{/if}
				{/each}
			</div>
		{/if}
	</article>
{/if}

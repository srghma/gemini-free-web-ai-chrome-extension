<script lang="ts">
	import {
		Bot,
		Brain,
		ChevronDown,
		ChevronRight,
		Code2,
		FolderUp,
		Play,
		User
	} from '@lucide/svelte';
	import { extractCommandsFromTurn } from '../../../../shared/commandParser';
	import { parseMarkdownFiles } from '../../../../shared/mdExtractor';
	import type { CodeBlockResultDto, ExtractedTurn } from '../../../../shared/types';
	import { splitMarkdownSegments } from '../ui/markdown';
	import CodeBlockCard from './CodeBlockCard.svelte';
	import ProseMarkdown from './ProseMarkdown.svelte';

	interface Props {
		tabId: string;
		turn: ExtractedTurn;
		autoExecute: boolean;
		runningBlocks: Record<string, boolean>;
		codeResults: Record<string, CodeBlockResultDto>;
		onExecuteBlock: (blockId: string, lang: string, code: string) => void;
		onWriteBlock: (blockId: string, path: string, code: string) => void;
		onExtractMessage: (tabId: string, rawMarkdown: string) => void;
		onRunTurnCommands: (tabId: string, turnId: string) => void;
	}

	let {
		tabId,
		turn,
		autoExecute,
		runningBlocks,
		codeResults,
		onExecuteBlock,
		onWriteBlock,
		onExtractMessage,
		onRunTurnCommands
	}: Props = $props();

	let rawMode = $state(false);
	let showThinking = $state(false);

	const fullAiMarkdown = $derived.by(() => {
		let base = turn.chatContent ?? '';
		if (base && !base.includes('```') && turn.codeBlocks.length > 0) {
			base += turn.codeBlocks.map((cb) => `\n\n\`\`\`${cb.language}\n${cb.code}\n\`\`\``).join('');
		}
		return base;
	});

	const segments = $derived(splitMarkdownSegments(fullAiMarkdown, turn.id));
	const fileCount = $derived(parseMarkdownFiles(fullAiMarkdown).length);
	const detectedCommands = $derived(turn.type === 'user' ? [] : extractCommandsFromTurn(turn));
</script>

{#if turn.type === 'user' && turn.userContent}
	<article class="rounded-xl border border-cyan-900/50 bg-cyan-950/20 p-4">
		<header class="mb-2 flex items-center gap-2 text-xs font-semibold text-cyan-300">
			<User class="h-3.5 w-3.5" />
			<span>USER</span>
			<span class="font-mono text-[10px] text-zinc-500">{turn.id}</span>
		</header>
		<pre
			class="font-sans text-sm leading-relaxed whitespace-pre-wrap text-zinc-100">{turn.userContent}</pre>
	</article>
{:else}
	<article class="rounded-xl border border-zinc-800 bg-zinc-900/40 p-4">
		<header class="mb-3 flex flex-wrap items-center justify-between gap-2">
			<div class="flex items-center gap-2 text-xs font-semibold text-emerald-300">
				<Bot class="h-4 w-4" />
				<span>GEMINI</span>
				<span class="rounded bg-zinc-800 px-1.5 py-0.5 font-mono text-[10px] text-zinc-400">
					{turn.status}
				</span>
			</div>

			<div class="flex flex-wrap items-center gap-1.5">
				{#if detectedCommands.length > 0 && !autoExecute}
					<button
						type="button"
						onclick={() => onRunTurnCommands(tabId, turn.id)}
						class="inline-flex items-center gap-1 rounded-md border border-emerald-500/40 bg-emerald-500/15 px-2.5 py-1 text-xs font-medium text-emerald-300 hover:bg-emerald-500/25"
					>
						<Play class="h-3 w-3" /> Run {detectedCommands.length} Cmd(s)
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
					onclick={() => (rawMode = !rawMode)}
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
			<div class="mb-3 rounded-lg border border-purple-900/40 bg-purple-950/15">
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
						class="border-t border-purple-900/40 p-3 font-mono text-xs whitespace-pre-wrap text-purple-200/80">{turn.thinkingContent}</pre>
				{/if}
			</div>
		{/if}

		{#if rawMode}
			<pre
				class="overflow-x-auto rounded-lg border border-zinc-800 bg-zinc-950 p-3 font-mono text-xs whitespace-pre-wrap text-zinc-200">{fullAiMarkdown}</pre>
		{:else}
			<div class="space-y-2">
				{#each segments as seg (seg.id)}
					{#if seg.kind === 'prose'}
						<ProseMarkdown text={seg.text} />
					{:else}
						<CodeBlockCard
							blockId={seg.id}
							language={seg.language}
							code={seg.code}
							detectedPath={seg.detectedPath}
							running={Boolean(runningBlocks[seg.id])}
							result={codeResults[seg.id]}
							onExecute={onExecuteBlock}
							onWrite={onWriteBlock}
						/>
					{/if}
				{/each}
			</div>
		{/if}
	</article>
{/if}

<script lang="ts">
	import hljs from 'highlight.js';
	import {
		Check,
		ChevronDown,
		ChevronRight,
		Copy,
		FilePenLine,
		Loader2,
		Play,
		Send,
		Square,
		Terminal
	} from '@lucide/svelte';
	import { Option_isSome } from '@core/types';
	import {
		DEFAULT_EMPTY_LANG_EXECUTE,
		normalizeSupportedLanguage
	} from '../shared/commandParser';
	import { toolCallsToCommands } from '../shared/toolCallMapper';
	import { parseToolCalls } from '../shared/toolCalls';
	import type { CodeBlockResultDto } from '../shared/types';
	import { uiConfig } from '../ui/uiConfig.svelte';

	interface Props {
		blockId: string;
		language: string;
		code: string;
		detectedPath: string | null;
		allowEmptyLangExecute?: boolean;
		selected?: boolean;
		onToggleSelect?: (blockId: string) => void;
		running: boolean;
		result: CodeBlockResultDto | undefined;
		onExecute: (blockId: string, lang: string, code: string) => void;
		onWrite: (blockId: string, path: string, code: string) => void;
		onCancel?: (blockId: string) => void;
		onSendResult?: (result: CodeBlockResultDto) => void;
	}

	let {
		blockId,
		language,
		code,
		detectedPath,
		allowEmptyLangExecute = false,
		selected = false,
		onToggleSelect,
		running,
		result,
		onExecute,
		onWrite,
		onCancel,
		onSendResult
	}: Props = $props();

	let copied = $state(false);
	let resultCopied = $state(false);
	let resultSent = $state(false);
	let editingPath = $state(false);
	let pathInput = $state('');
	let expandedOverride = $state<boolean | null>(null);

	const execLang = $derived(
		normalizeSupportedLanguage(language) ??
			(language === 'ts' || language === 'bun'
				? 'bun'
				: !language.trim() && allowEmptyLangExecute
					? DEFAULT_EMPTY_LANG_EXECUTE
					: null)
	);

	const toolCallCommands = $derived.by(() => {
		const norm = language.trim().toLowerCase();
		if (norm !== 'tool_calls' && norm !== 'tool_call' && norm !== 'toolcalls' && norm !== 'json' && norm !== '') return [];
		const parsed = parseToolCalls(code);
		if (!Option_isSome(parsed.toolCalls)) return [];
		return toolCallsToCommands(parsed.toolCalls.v);
	});

	const isSelectable = $derived(Boolean(onToggleSelect) && (Boolean(execLang) || toolCallCommands.length > 0));

	const codeLines = $derived(code.split('\n'));
	const isFoldable = $derived(codeLines.length > uiConfig.value.maxCodeLines);
	const isExpanded = $derived(expandedOverride ?? !uiConfig.value.foldCodeBlocks);
	const displayedCode = $derived(
		isFoldable && !isExpanded ? codeLines.slice(0, uiConfig.value.maxCodeLines).join('\n') : code
	);
	const highlightLang = $derived(
		language.trim().toLowerCase() === 'tool_calls' ? 'json' : language || execLang || ''
	);

	function highlightAction(node: HTMLElement, params: { code: string; language: string }) {
		const apply = (p: { code: string; language: string }) => {
			node.textContent = p.code;
			delete node.dataset.highlighted;
			const lang = p.language.toLowerCase();
			node.className = lang && hljs.getLanguage(lang) ? `hljs language-${lang}` : 'hljs';
			hljs.highlightElement(node);
		};
		apply(params);
		return {
			update: apply
		};
	}

	async function copyCode() {
		try {
			await navigator.clipboard.writeText(code);
			copied = true;
			setTimeout(() => {
				copied = false;
			}, 1500);
		} catch {
			// Ignore clipboard failures
		}
	}

	async function copyResult() {
		const text = result?.formattedReply || result?.output;
		if (!text) return;
		try {
			await navigator.clipboard.writeText(text);
			resultCopied = true;
			setTimeout(() => {
				resultCopied = false;
			}, 1500);
		} catch {
			// Ignore clipboard failures
		}
	}

	function triggerWrite(shiftKey = false) {
		if (detectedPath && !shiftKey) {
			onWrite(blockId, detectedPath, code);
			return;
		}
		pathInput = detectedPath ?? '';
		editingPath = true;
	}

	function submitWritePath() {
		const trimmed = pathInput.trim();
		if (!trimmed) return;
		editingPath = false;
		onWrite(blockId, trimmed, code);
	}
</script>

<div class="my-1.5 overflow-hidden rounded-xl border border-zinc-800 bg-zinc-950/90 shadow-sm">
	<div
		class="flex flex-wrap items-center justify-between gap-2 border-b border-zinc-800 bg-zinc-900/90 px-2.5 py-1"
	>
		<div class="flex items-center gap-2">
			{#if isSelectable}
				<input
					type="checkbox"
					checked={selected}
					onchange={() => onToggleSelect?.(blockId)}
					class="h-3.5 w-3.5 cursor-pointer rounded border-zinc-600 bg-zinc-800 accent-emerald-500"
					title="Select script for batch run"
				/>
			{/if}
			<span class="font-mono text-[11px] font-semibold tracking-wider text-zinc-400 uppercase">
				{language || 'text'}
			</span>
			{#if detectedPath}
				<span class="rounded bg-zinc-800 px-1.5 py-0.5 font-mono text-[11px] text-amber-300">
					{detectedPath}
				</span>
			{/if}
		</div>

		<div class="flex items-center gap-1">
			{#if running && onCancel}
				<button
					type="button"
					onclick={() => onCancel(blockId)}
					class="inline-flex items-center gap-1 rounded-md border border-rose-500/40 bg-rose-500/15 px-2 py-0.5 text-[11px] font-medium text-rose-200 transition hover:bg-rose-500/25"
					title="Stop running command without sending reply to AI"
				>
					<Square class="h-3 w-3 fill-current" /> Stop
				</button>
			{/if}

			{#if execLang}
				<button
					type="button"
					disabled={running}
					onclick={() => onExecute(blockId, execLang, code)}
					class="inline-flex items-center gap-1 rounded-md border border-emerald-500/30 bg-emerald-500/10 px-2 py-0.5 text-[11px] font-medium text-emerald-300 transition hover:bg-emerald-500/20 disabled:opacity-50"
					title="Execute {execLang} in current pwd"
				>
					{#if running}
						<Loader2 class="h-3 w-3 animate-spin" />
					{:else}
						<Play class="h-3 w-3" />
					{/if}
					Run {execLang}
				</button>
			{:else if toolCallCommands.length > 0}
				<button
					type="button"
					disabled={running}
					onclick={() => onExecute(blockId, 'tool_calls', code)}
					class="inline-flex items-center gap-1 rounded-md border border-emerald-500/30 bg-emerald-500/10 px-2 py-0.5 text-[11px] font-medium text-emerald-300 transition hover:bg-emerald-500/20 disabled:opacity-50"
					title="Execute {toolCallCommands.length} tool call(s) in current pwd"
				>
					{#if running}
						<Loader2 class="h-3 w-3 animate-spin" />
					{:else}
						<Play class="h-3 w-3" />
					{/if}
					Execute{toolCallCommands.length > 1 ? ` (${toolCallCommands.length})` : ''}
				</button>
			{/if}

			<button
				type="button"
				disabled={running}
				onclick={(e) => triggerWrite(e.shiftKey)}
				class="inline-flex items-center gap-1 rounded-md border border-sky-500/30 bg-sky-500/10 px-2 py-0.5 text-[11px] font-medium text-sky-300 transition hover:bg-sky-500/20 disabled:opacity-50"
				title={detectedPath
					? `Write to ${detectedPath} (Shift+Click to edit path)`
					: 'Write to file'}
			>
				<FilePenLine class="h-3 w-3" />
				Write
			</button>

			{#if isFoldable}
				<button
					type="button"
					onclick={() => (expandedOverride = !isExpanded)}
					class="inline-flex items-center gap-1 rounded-md border border-zinc-700/80 bg-zinc-800/80 px-2 py-0.5 text-[11px] text-zinc-300 transition hover:bg-zinc-700"
					title={isExpanded ? 'Fold code block' : 'Unfold full code block'}
				>
					{#if isExpanded}
						<ChevronDown class="h-3 w-3" /> Fold ({codeLines.length}L)
					{:else}
						<ChevronRight class="h-3 w-3" /> Unfold ({codeLines.length}L)
					{/if}
				</button>
			{/if}

			<button
				type="button"
				onclick={() => void copyCode()}
				class="inline-flex items-center gap-1 rounded-md border border-zinc-700/80 bg-zinc-800/80 px-2 py-0.5 text-[11px] text-zinc-300 transition hover:bg-zinc-700"
			>
				{#if copied}
					<Check class="h-3 w-3 text-emerald-400" /> Copied
				{:else}
					<Copy class="h-3 w-3" /> Copy
				{/if}
			</button>
		</div>
	</div>

	{#if editingPath}
		<div class="flex items-center gap-2 border-b border-zinc-800 bg-zinc-900/60 px-2.5 py-1.5">
			<input
				type="text"
				bind:value={pathInput}
				onkeydown={(e) => {
					if (e.key === 'Enter') submitWritePath();
					if (e.key === 'Escape') editingPath = false;
				}}
				placeholder="relative/or/abs/path.ext"
				class="flex-1 rounded border border-zinc-700 bg-zinc-950 px-2 py-1 font-mono text-xs text-zinc-100 focus:border-sky-500 focus:outline-none"
			/>
			<button
				type="button"
				onclick={submitWritePath}
				class="rounded bg-sky-600 px-2.5 py-1 text-xs font-medium text-white hover:bg-sky-500"
			>
				Save
			</button>
			<button
				type="button"
				onclick={() => (editingPath = false)}
				class="rounded border border-zinc-700 px-2 py-1 text-xs text-zinc-400 hover:text-zinc-200"
			>
				Cancel
			</button>
		</div>
	{/if}

	<pre class="overflow-x-auto p-2.5 text-xs leading-relaxed"><code
			use:highlightAction={{ code: displayedCode, language: highlightLang }}>{displayedCode}</code
		></pre>

	{#if isFoldable && !isExpanded}
		<button
			type="button"
			onclick={() => (expandedOverride = true)}
			class="flex w-full items-center justify-center gap-1 border-t border-zinc-800/80 bg-zinc-900/50 py-1 text-[11px] text-zinc-400 transition hover:bg-zinc-900 hover:text-zinc-200"
		>
			<ChevronRight class="h-3 w-3" /> Show all {codeLines.length} lines ({codeLines.length -
				uiConfig.value.maxCodeLines} hidden)
		</button>
	{/if}

	{#if result}
		<div
			class="border-t px-2.5 py-1.5 font-mono text-xs {result.ok
				? 'border-emerald-900/60 bg-emerald-950/25 text-emerald-200'
				: 'border-rose-900/60 bg-rose-950/25 text-rose-200'}"
		>
			<div class="mb-1 flex items-center gap-1.5 text-[11px] font-semibold">
				<Terminal class="h-3 w-3" />
				<span>
					{result.action === 'write'
						? result.ok
							? `Written ${result.path}`
							: `Write failed`
						: result.cancelled
							? `Cancelled (${result.lang})`
							: result.timedOut
								? `Timed out (${result.lang})`
								: `Exit ${result.exitCode} (${result.lang})`}
				</span>
				<div class="ml-auto flex items-center gap-1.5">
					{#if result.formattedReply || result.output}
						<button
							type="button"
							onclick={() => void copyResult()}
							class="inline-flex items-center gap-1 rounded border border-zinc-700/80 bg-zinc-800/80 px-2 py-0.5 text-[11px] font-medium text-zinc-200 transition hover:bg-zinc-700"
							title="Copy command output"
						>
							{#if resultCopied}
								<Check class="h-3 w-3 text-emerald-400" /> Copied
							{:else}
								<Copy class="h-3 w-3" /> Copy
							{/if}
						</button>
					{/if}
					{#if result.formattedReply && onSendResult}
						<button
							type="button"
							onclick={() => {
								onSendResult(result);
								resultSent = true;
								setTimeout(() => {
									resultSent = false;
								}, 1500);
							}}
							class="inline-flex items-center gap-1 rounded border border-indigo-500/40 bg-indigo-500/15 px-2 py-0.5 text-[11px] font-medium text-indigo-200 transition hover:bg-indigo-500/25"
							title="Send formatted command output to chat"
						>
							{#if resultSent}
								<Check class="h-3 w-3 text-emerald-400" /> Sent
							{:else}
								<Send class="h-3 w-3" /> Send Response
							{/if}
						</button>
					{/if}
				</div>
			</div>
			{#if result.output}
				<pre
					class="max-h-60 overflow-auto text-[11px] whitespace-pre-wrap text-zinc-300">{result.output}</pre>
			{/if}
		</div>
	{/if}
</div>

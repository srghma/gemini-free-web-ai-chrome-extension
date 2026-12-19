<script lang="ts">
	import {
		Activity,
		CheckCircle2,
		Download,
		ListOrdered,
		Play,
		Pause,
		ScrollText,
		Settings,
		Wifi,
		WifiOff,
		XCircle,
		Zap
	} from '@lucide/svelte';
	import { assertNever } from '../../../../core/asserts';
	import type { ActiveTaskDto } from '../../../../shared/frontend/get_state/out';
	import type { TabSessionDto } from '../../../../shared/frontend/settings/chat';

	type Provider = 'aistudio' | 'qwen' | 'deepseek' | 'chatgpt';

	function normalizeProvider(raw?: string): Provider {
		switch (raw) {
			case 'qwen':
			case 'deepseek':
			case 'chatgpt':
			case 'aistudio':
				return raw;
			default:
				return 'aistudio';
		}
	}

	interface Props {
		connected: boolean;
		tabs: TabSessionDto[];
		selectedTab: TabSessionDto | null;
		homeDir?: string;
		tasksCompleted: number;
		tasksFailed: number;
		queueDepth: number;
		currentTask: ActiveTaskDto | null;
		queueOpen: boolean;
		logsOpen: boolean;
		onSelectTab: (tabId: string) => void;
		onToggleAutoExec: (tabId: string, enabled: boolean) => void;
		onExportTab: (tabId: string) => void;
		onToggleQueue: () => void;
		onToggleLogs: () => void;
		onOpenSettings: () => void;
		onOpenTabSettings?: (tabId: string) => void;
	}

	let {
		connected,
		tabs,
		selectedTab,
		homeDir = '',
		tasksCompleted,
		tasksFailed,
		queueDepth,
		currentTask,
		queueOpen,
		logsOpen,
		onSelectTab,
		onToggleAutoExec,
		onExportTab,
		onToggleQueue,
		onToggleLogs,
		onOpenSettings,
		onOpenTabSettings
	}: Props = $props();

	function providerColor(provider: Provider, active: boolean): string {
		switch (provider) {
			case 'qwen':
				return active
					? 'border-purple-500/60 bg-purple-500/15 text-purple-200'
					: 'border-purple-900/50 bg-purple-950/20 text-purple-300/80 hover:border-purple-700/60 hover:text-purple-200';
			case 'deepseek':
				return active
					? 'border-blue-500/60 bg-blue-500/15 text-blue-200'
					: 'border-blue-900/50 bg-blue-950/20 text-blue-300/80 hover:border-blue-700/60 hover:text-blue-200';
			case 'chatgpt':
				return active
					? 'border-yellow-500/60 bg-yellow-500/15 text-yellow-200'
					: 'border-yellow-900/50 bg-yellow-950/20 text-yellow-300/80 hover:border-yellow-700/60 hover:text-yellow-200';
			case 'aistudio':
				return active
					? 'border-emerald-500/60 bg-emerald-500/15 text-emerald-200'
					: 'border-emerald-900/50 bg-emerald-950/20 text-emerald-300/80 hover:border-emerald-700/60 hover:text-emerald-200';
			default:
				return assertNever(provider);
		}
	}

	function providerFullName(provider: Provider): string {
		switch (provider) {
			case 'aistudio':
				return 'Google AI Studio';
			case 'qwen':
				return 'Qwen';
			case 'deepseek':
				return 'DeepSeek';
			case 'chatgpt':
				return 'ChatGPT';
			default:
				return assertNever(provider);
		}
	}

	const displayCompleted = $derived(selectedTab ? selectedTab.tasksCompleted : tasksCompleted);
	const displayFailed = $derived(selectedTab ? selectedTab.tasksFailed : tasksFailed);
	const displayQueueDepth = $derived(selectedTab ? selectedTab.queueDepth : queueDepth);
	const promptQueueCount = $derived(selectedTab?.promptQueue.length ?? 0);
</script>

<header
	class="flex flex-wrap items-center justify-between gap-2 border-b border-zinc-800 bg-zinc-950/95 px-3 py-1.5"
>
	<nav class="flex flex-wrap items-center gap-1.5">
		{#if connected}
			<span
				class="inline-flex items-center gap-1 rounded-full border border-emerald-500/30 bg-emerald-500/10 px-2 py-0.5 text-[11px] font-medium text-emerald-300"
			>
				<Wifi class="h-3 w-3" /> Live
			</span>
		{:else}
			<span
				class="inline-flex items-center gap-1 rounded-full border border-red-500/30 bg-red-500/10 px-2 py-0.5 text-[11px] font-medium text-red-300"
			>
				<WifiOff class="h-3 w-3" /> Reconnecting
			</span>
		{/if}

		{#each tabs as tab (tab.tabId)}
			{@const active = selectedTab?.tabId === tab.tabId}
			{@const provider = normalizeProvider(tab.provider)}
			<button
				type="button"
				title={`${providerFullName(provider)} — ${tab.title}`}
				onclick={() => onSelectTab(tab.tabId)}
				class="flex items-center gap-1.5 rounded-lg border px-2.5 py-1 text-xs font-medium transition {providerColor(provider, active)}"
			>
				<span
					class="h-1.5 w-1.5 rounded-full {tab.isPrinting
						? 'animate-pulse bg-amber-400'
						: tab.pendingVariantChoice
							? 'bg-purple-400'
							: 'bg-emerald-400'}"
				></span>
				<span class="max-w-32 truncate">{tab.title}</span>
				<span class="font-mono text-[10px] text-zinc-400">{tab.turns.length}t</span>
				{#if tab.promptQueue.length > 0}
					<span class="rounded bg-indigo-500/20 px-1 font-mono text-[9px] text-indigo-300">
						PQ:{tab.promptQueue.length}
					</span>
				{/if}
				<span class="hidden max-w-36 truncate font-mono text-[10px] text-zinc-500 xl:inline">
					{homeDir && tab.cwd.startsWith(homeDir)
						? `~${tab.cwd.slice(homeDir.length) || ''}`
						: tab.cwd}
				</span>
				{#if onOpenTabSettings}
					<span
						role="button"
						tabindex="0"
						title="Chat settings"
						onclick={(e) => {
							e.stopPropagation();
							onOpenTabSettings(tab.tabId);
						}}
						onkeydown={(e) => {
							if (e.key === 'Enter' || e.key === ' ') {
								e.preventDefault();
								e.stopPropagation();
								onOpenTabSettings(tab.tabId);
							}
						}}
						class="ml-0.5 rounded p-0.5 text-zinc-400 hover:bg-zinc-800 hover:text-zinc-100"
					>
						<Settings class="h-3 w-3" />
					</span>
				{/if}
			</button>
		{/each}
		{#if tabs.length === 0}
			<span class="text-xs text-zinc-500 italic">
				Waiting for Chrome tab on ws://localhost:5173/ws
			</span>
		{/if}

				{#if currentTask}
			<span
				class="inline-flex items-center gap-1.5 rounded-md border border-amber-500/40 bg-amber-500/10 px-2.5 py-1 font-mono text-amber-300"
			>
				<Activity class="h-3.5 w-3.5 animate-pulse" />
				{currentTask.lang.toUpperCase()} ({currentTask.idx}/{currentTask.total})
			</span>
		{/if}

		<div
			class="flex items-center gap-1.5 rounded-md border border-zinc-800 bg-zinc-900/80 px-2 py-0.5 text-[11px] text-zinc-400"
		>
			<span class="inline-flex items-center gap-1 text-emerald-400">
				<CheckCircle2 class="h-3 w-3" />
				{displayCompleted}
			</span>
			<span class="text-zinc-700">|</span>
			<span class="inline-flex items-center gap-1 text-rose-400">
				<XCircle class="h-3 w-3" />
				{displayFailed}
			</span>
			<span class="text-zinc-700">|</span>
			<span class="font-mono">Q:{displayQueueDepth}</span>
			{#if promptQueueCount > 0}
				<span class="text-zinc-700">|</span>
				<span
					class="font-mono text-indigo-300"
					title="{promptQueueCount} queued prompt(s) for active tab"
				>
					PQ:{promptQueueCount}
				</span>
			{/if}
		</div>

		{#if selectedTab}
			<button
				type="button"
				onclick={() => onToggleAutoExec(selectedTab.tabId, !selectedTab.autoExecute)}
				class="inline-flex items-center gap-1 rounded-md border px-2 py-0.5 text-[11px] font-medium transition {selectedTab.autoExecute
					? 'border-emerald-500/40 bg-emerald-500/15 text-emerald-300 hover:bg-emerald-500/25'
					: 'border-amber-500/40 bg-amber-500/15 text-amber-300 hover:bg-amber-500/25'}"
				title="Toggle automatic execution of AI triggers for this tab"
			>
				{#if selectedTab.autoExecute}
					<Play class="h-3 w-3" /> Auto-Exec: ON
				{:else}
					<Pause class="h-3 w-3" /> Auto-Exec: OFF
				{/if}
			</button>

			<button
				type="button"
				onclick={() => onExportTab(selectedTab.tabId)}
				class="inline-flex items-center gap-1 rounded-md border border-zinc-800 bg-zinc-900 px-2 py-0.5 text-[11px] text-zinc-300 transition hover:border-zinc-700 hover:bg-zinc-800"
				title="Export chat JSON"
			>
				<Download class="h-3 w-3" /> Export
			</button>
		{/if}

		<div class="inline-flex overflow-hidden rounded-md border border-zinc-800 text-[11px]">
			<button
				type="button"
				onclick={onToggleQueue}
				class="inline-flex items-center gap-1 border-r border-zinc-800 px-2 py-0.5 transition {queueOpen
					? 'bg-indigo-500/20 text-indigo-200'
					: 'bg-zinc-900 text-zinc-300 hover:bg-zinc-800'}"
			>
				<ListOrdered class="h-3 w-3" /> Queue
			</button>
			<button
				type="button"
				onclick={onToggleLogs}
				class="inline-flex items-center gap-1 px-2 py-0.5 transition {logsOpen
					? 'bg-indigo-500/20 text-indigo-200'
					: 'bg-zinc-900 text-zinc-300 hover:bg-zinc-800'}"
			>
				<ScrollText class="h-3 w-3" /> Logs
			</button>
		</div>

		<button
			type="button"
			onclick={onOpenSettings}
			class="inline-flex items-center gap-1 rounded-md border border-zinc-800 bg-zinc-900 px-2 py-0.5 text-[11px] text-zinc-300 transition hover:border-zinc-700 hover:bg-zinc-800"
			title="Configure Bridge settings"
		>
			<Settings class="h-3 w-3" /> Settings
		</button>
	</nav>
</header>

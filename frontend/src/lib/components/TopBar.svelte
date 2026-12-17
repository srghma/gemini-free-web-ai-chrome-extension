<script lang="ts">
	import {
		Activity,
		CheckCircle2,
		Download,
		Play,
		Pause,
		ScrollText,
		Settings,
		Wifi,
		WifiOff,
		XCircle,
		Zap
	} from '@lucide/svelte';
	import type { ActiveTaskDto, TabSessionDto } from '../../../../shared/frontend/get_state/out';

	interface Props {
		connected: boolean;
		tabs: TabSessionDto[];
		selectedTab: TabSessionDto | null;
		homeDir?: string;
		tasksCompleted: number;
		tasksFailed: number;
		queueDepth: number;
		currentTask: ActiveTaskDto | null;
		logsOpen: boolean;
		onSelectTab: (tabId: string) => void;
		onToggleAutoExec: (tabId: string, enabled: boolean) => void;
		onExportTab: (tabId: string) => void;
		onToggleLogs: () => void;
		onOpenSettings: () => void;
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
		logsOpen,
		onSelectTab,
		onToggleAutoExec,
		onExportTab,
		onToggleLogs,
		onOpenSettings
	}: Props = $props();

	const displayCompleted = $derived(selectedTab ? selectedTab.tasksCompleted : tasksCompleted);
	const displayFailed = $derived(selectedTab ? selectedTab.tasksFailed : tasksFailed);
	const displayQueueDepth = $derived(selectedTab ? selectedTab.queueDepth : queueDepth);
	const promptQueueCount = $derived(selectedTab?.promptQueue.length ?? 0);
</script>

<header
	class="flex flex-wrap items-center justify-between gap-2 border-b border-zinc-800 bg-zinc-950/95 px-3 py-1.5"
>
	<div class="flex flex-wrap items-center gap-3">
		<div class="flex items-center gap-2">
			<Zap class="h-4 w-4 text-emerald-400" />
			<span class="text-sm font-semibold tracking-tight text-zinc-100">Gemini Bridge</span>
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
		</div>

		<nav class="flex flex-wrap items-center gap-1.5">
			{#each tabs as tab (tab.tabId)}
				{@const active = selectedTab?.tabId === tab.tabId}
				<button
					type="button"
					onclick={() => onSelectTab(tab.tabId)}
					class="flex items-center gap-1.5 rounded-lg border px-2.5 py-1 text-xs font-medium transition {active
						? 'border-indigo-500/60 bg-indigo-500/15 text-indigo-200'
						: 'border-zinc-800 bg-zinc-900/70 text-zinc-400 hover:border-zinc-700 hover:text-zinc-200'}"
				>
					<span
						class="h-1.5 w-1.5 rounded-full {tab.isPrinting
							? 'animate-pulse bg-amber-400'
							: tab.pendingVariantChoice
								? 'bg-purple-400'
								: 'bg-emerald-400'}"
					></span>
					<span class="rounded bg-zinc-800 px-1 font-mono text-[9px] text-zinc-300 uppercase">
						{tab.provider === 'deepseek' ? 'DS' : tab.provider === 'chatgpt' ? 'CG' : 'AI'}
					</span>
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
				</button>
			{/each}
			{#if tabs.length === 0}
				<span class="text-xs text-zinc-500 italic">
					Waiting for Chrome tab on ws://localhost:5173/ws
				</span>
			{/if}
		</nav>
	</div>

	<div class="flex flex-wrap items-center gap-2 text-xs">
		{#if currentTask}
			<span
				class="inline-flex items-center gap-1.5 rounded-md border border-amber-500/40 bg-amber-500/10 px-2.5 py-1 font-mono text-amber-300"
			>
				<Activity class="h-3.5 w-3.5 animate-pulse" />
				{currentTask.lang.toUpperCase()} ({currentTask.idx}/{currentTask.total})
			</span>
		{/if}

		<div
			class="flex items-center gap-2 rounded-md border border-zinc-800 bg-zinc-900/80 px-2.5 py-1 text-zinc-400"
		>
			<span class="inline-flex items-center gap-1 text-emerald-400">
				<CheckCircle2 class="h-3.5 w-3.5" />
				{displayCompleted}
			</span>
			<span class="text-zinc-700">|</span>
			<span class="inline-flex items-center gap-1 text-rose-400">
				<XCircle class="h-3.5 w-3.5" />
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
				class="inline-flex items-center gap-1.5 rounded-md border px-2.5 py-1 font-medium transition {selectedTab.autoExecute
					? 'border-emerald-500/40 bg-emerald-500/15 text-emerald-300 hover:bg-emerald-500/25'
					: 'border-amber-500/40 bg-amber-500/15 text-amber-300 hover:bg-amber-500/25'}"
				title="Toggle automatic execution of AI triggers for this tab"
			>
				{#if selectedTab.autoExecute}
					<Play class="h-3.5 w-3.5" /> Auto-Exec: ON
				{:else}
					<Pause class="h-3.5 w-3.5" /> Auto-Exec: OFF
				{/if}
			</button>

			<button
				type="button"
				onclick={() => onExportTab(selectedTab.tabId)}
				class="inline-flex items-center gap-1 rounded-md border border-zinc-800 bg-zinc-900 px-2.5 py-1 text-zinc-300 transition hover:border-zinc-700 hover:bg-zinc-800"
				title="Export chat JSON"
			>
				<Download class="h-3.5 w-3.5" /> Export
			</button>
		{/if}

		<button
			type="button"
			onclick={onToggleLogs}
			class="inline-flex items-center gap-1.5 rounded-md border px-2.5 py-1 transition {logsOpen
				? 'border-indigo-500/50 bg-indigo-500/15 text-indigo-200'
				: 'border-zinc-800 bg-zinc-900 text-zinc-300 hover:border-zinc-700'}"
		>
			<ScrollText class="h-3.5 w-3.5" /> Logs
		</button>

		<button
			type="button"
			onclick={onOpenSettings}
			class="inline-flex items-center gap-1.5 rounded-md border border-zinc-800 bg-zinc-900 px-2.5 py-1 text-zinc-300 transition hover:border-zinc-700 hover:bg-zinc-800"
			title="Configure Bridge settings"
		>
			<Settings class="h-3.5 w-3.5" /> Settings
		</button>
	</div>
</header>

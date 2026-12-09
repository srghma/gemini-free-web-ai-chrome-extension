<script lang="ts">
	import { ArrowDown } from '@lucide/svelte';
	import { onMount } from 'svelte';
	import ExtractModal from '../lib/components/ExtractModal.svelte';
	import LogsDrawer from '../lib/components/LogsDrawer.svelte';
	import PreferenceVoteCard from '../lib/components/PreferenceVoteCard.svelte';
	import PromptComposer from '../lib/components/PromptComposer.svelte';
	import PwdBar from '../lib/components/PwdBar.svelte';
	import TopBar from '../lib/components/TopBar.svelte';
	import TurnCard from '../lib/components/TurnCard.svelte';
	import { bridge } from '../lib/ui/bridge.svelte';

	let logsOpen = $state(false);
	let followBottom = $state(true);
	let chatContainer = $state<HTMLElement | null>(null);

	onMount(() => {
		bridge.connect();
		return () => bridge.disconnect();
	});

	$effect(() => {
		const tab = bridge.selectedTab;
		const turnCount = tab?.turns.length ?? 0;
		const lastLen = tab?.turns[turnCount - 1]?.chatContent?.length ?? 0;
		void turnCount;
		void lastLen;
		if (followBottom && chatContainer) {
			chatContainer.scrollTop = chatContainer.scrollHeight;
		}
	});

	function handleScroll() {
		if (!chatContainer) return;
		const distFromBottom =
			chatContainer.scrollHeight - chatContainer.scrollTop - chatContainer.clientHeight;
		followBottom = distFromBottom < 48;
	}

	function jumpToBottom() {
		followBottom = true;
		if (chatContainer) {
			chatContainer.scrollTop = chatContainer.scrollHeight;
		}
	}
</script>

<div class="flex h-screen flex-col overflow-hidden bg-zinc-950 text-zinc-100">
	<TopBar
		connected={bridge.connected}
		tabs={bridge.tabs}
		selectedTab={bridge.selectedTab}
		tasksCompleted={bridge.tasksCompleted}
		tasksFailed={bridge.tasksFailed}
		queueDepth={bridge.queueDepth}
		currentTask={bridge.currentTask}
		{logsOpen}
		onSelectTab={(id) => bridge.selectTab(id)}
		onToggleAutoExec={(id, enabled) => bridge.setAutoExecute(id, enabled)}
		onExportTab={(id) => bridge.exportTab(id)}
		onToggleLogs={() => (logsOpen = !logsOpen)}
	/>

	{#if bridge.selectedTab}
		<PwdBar
			tabId={bridge.selectedTab.tabId}
			cwd={bridge.selectedTab.cwd}
			suggestions={bridge.dirSuggestions}
			error={bridge.cwdError}
			onRequestDirs={(id, partial) => bridge.listDirs(id, partial)}
			onApplyCwd={(id, cwd) => bridge.setCwd(id, cwd)}
		/>
	{/if}

	<div class="flex min-h-0 flex-1 overflow-hidden">
		<div class="relative flex min-w-0 flex-1 flex-col">
			<main
				bind:this={chatContainer}
				onscroll={handleScroll}
				class="flex-1 overflow-y-auto px-4 py-5"
			>
				{#if !bridge.selectedTab}
					<div
						class="mx-auto mt-20 max-w-md rounded-2xl border border-zinc-800 bg-zinc-900/40 p-6 text-center"
					>
						<p class="text-sm font-medium text-zinc-200">No Chrome AI Studio tab connected</p>
						<p class="mt-1 text-xs text-zinc-500">
							Open aistudio.google.com with the extension loaded to start streaming turns.
						</p>
					</div>
				{:else}
					<div class="mx-auto max-w-4xl space-y-4">
						{#each bridge.selectedTab.turns as turn (turn.id)}
							<TurnCard
								tabId={bridge.selectedTab.tabId}
								{turn}
								autoExecute={bridge.selectedTab.autoExecute}
								runningBlocks={bridge.runningBlocks}
								codeResults={bridge.codeResults}
								onExecuteBlock={(bId, lang, code) =>
									bridge.executeBlock(bridge.selectedTab!.tabId, bId, lang, code)}
								onWriteBlock={(bId, path, code) =>
									bridge.writeBlock(bridge.selectedTab!.tabId, bId, path, code)}
								onExtractMessage={(tId, raw) => bridge.openExtractModal(tId, raw)}
								onRunTurnCommands={(tId, turnId) => bridge.runTurnCommands(tId, turnId)}
							/>
						{/each}

						{#if bridge.selectedTab.pendingVariantChoice}
							<PreferenceVoteCard
								tabId={bridge.selectedTab.tabId}
								vote={bridge.selectedTab.pendingVariantChoice}
								onSelectVariant={(tId, idx) => bridge.selectVariant(tId, idx)}
							/>
						{/if}
					</div>
				{/if}
			</main>

			{#if !followBottom}
				<button
					type="button"
					onclick={jumpToBottom}
					class="absolute right-6 bottom-20 inline-flex items-center gap-1.5 rounded-full border border-indigo-500/50 bg-zinc-900/95 px-3 py-1.5 text-xs font-medium text-indigo-200 shadow-xl hover:bg-zinc-800"
				>
					<ArrowDown class="h-3.5 w-3.5" /> Jump to bottom
				</button>
			{/if}

			{#if bridge.selectedTab}
				<PromptComposer
					tabId={bridge.selectedTab.tabId}
					isPrinting={bridge.selectedTab.isPrinting}
					onSubmit={(id, text) => bridge.submitPrompt(id, text)}
				/>
			{/if}
		</div>

		{#if logsOpen}
			<LogsDrawer
				logs={bridge.logs}
				currentTask={bridge.currentTask}
				onClose={() => (logsOpen = false)}
			/>
		{/if}
	</div>

	<ExtractModal
		modal={bridge.extractModal}
		onClose={() => bridge.closeExtractModal()}
		onToggleItem={(p) => bridge.toggleExtractItem(p)}
		onSetAllUpdates={(checked) => bridge.setExtractAllUpdates(checked)}
		onApply={() => bridge.applySelectedExtract()}
	/>
</div>

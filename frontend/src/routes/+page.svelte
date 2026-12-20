<script lang="ts">
	import { Loader2, Square } from '@lucide/svelte';
	import { onMount } from 'svelte';
	import ExtractModal from '../lib/components/ExtractModal.svelte';
	import PreferenceVoteCard from '../lib/components/PreferenceVoteCard.svelte';
	import PromptComposer from '../lib/components/PromptComposer.svelte';
	import PwdBar from '../lib/components/PwdBar.svelte';
	import RightSidebar from '../lib/components/RightSidebar.svelte';
	import SettingsModal from '../lib/components/SettingsModal.svelte';

	import TopBar from '../lib/components/TopBar.svelte';
	import TurnCard from '../lib/components/TurnCard.svelte';
	import { bridge } from '../lib/ui/bridge.svelte';

	let queueOpen = $state(false);
	let logsOpen = $state(false);
	let settingsOpen = $state(false);
	let settingsTabId = $state<string | null>(null);

	let followBottom = $state(true);
	let chatContainer = $state<HTMLElement | null>(null);

	onMount(() => {
		bridge.connect();
		return () => bridge.disconnect();
	});

	function inspectDuplicateTurnKeys<T extends { id: string }>(turns: readonly T[]) {
		const firstIndexById = new Map<string, number>();

		for (let i = 0; i < turns.length; i++) {
			const turn = turns[i]!;
			const firstIndex = firstIndexById.get(turn.id);

			if (firstIndex !== undefined) {
				const firstTurn = turns[firstIndex]!;

				console.error('[DUPLICATE TURN ID]', {
					id: turn.id,
					firstIndex,
					duplicateIndex: i,
					sameObject: firstTurn === turn,
					firstTurn,
					duplicateTurn: turn,
				});

				debugger;
			} else {
				firstIndexById.set(turn.id, i);
			}
		}

		return turns;
	}

	function debugDuplicateKeys<T>(
  	label: string,
  	items: readonly T[],
  	getKey: (item: T) => unknown
	) {
  	const firstIndex = new Map<unknown, number>();

  	items.forEach((item, index) => {
    	const key = getKey(item);
    	const previousIndex = firstIndex.get(key);

    	if (previousIndex !== undefined) {
      	console.error(`[DUPLICATE KEY] ${label}`, {
        	key,
        	firstIndex: previousIndex,
        	duplicateIndex: index,
        	firstItem: items[previousIndex],
        	duplicateItem: item,
        	allItems: items
      	});
    	} else {
      	firstIndex.set(key, index);
    	}
  	});
	}

	$effect(() => {
  	const tab = bridge.selectedTab;
  	const turns = tab?.turns ?? [];

  	debugDuplicateKeys(
    	'+page.svelte: bridge.selectedTab.turns (turn.id)',
    	turns,
    	turn => turn.id
  	);

  	const turnCount = turns.length;
  	const lastLen = turns[turnCount - 1]?.chatContent?.length ?? 0;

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
		homeDir={bridge.homeDir}
		tasksCompleted={bridge.tasksCompleted}
		tasksFailed={bridge.tasksFailed}
		queueDepth={bridge.queueDepth}
		currentTask={bridge.currentTask}
		{queueOpen}
		{logsOpen}
		onSelectTab={(id) => bridge.selectTab(id)}
		onToggleAutoExec={(id, enabled) => bridge.setAutoExecute(id, enabled)}
		onExportTab={(id) => bridge.exportTab(id)}
		onToggleQueue={() => (queueOpen = !queueOpen)}
		onToggleLogs={() => (logsOpen = !logsOpen)}
		onOpenSettings={() => {
			settingsTabId = null;
			settingsOpen = true;
		}}
		onOpenTabSettings={(id) => {
			settingsTabId = id;
			settingsOpen = true;
		}}

	/>

	<div class="flex min-h-0 flex-1 overflow-hidden">
		<div class="relative flex min-w-0 flex-1 flex-col">
			<main
				bind:this={chatContainer}
				onscroll={handleScroll}
				class="flex-1 overflow-y-auto px-3 pt-0 pb-2"
			>
				{#if !bridge.selectedTab}
					<div
						class="mx-auto mt-20 max-w-md rounded-2xl border border-zinc-800 bg-zinc-900/40 p-6 text-center"
					>
						<p class="text-sm font-medium text-zinc-200">No Chrome AI chat tab connected</p>
						<p class="mt-1 text-xs text-zinc-500">
							Open aistudio.google.com, chatgpt.com, or chat.deepseek.com with the extension loaded.
						</p>
					</div>
				{:else}
					<div class="mx-auto max-w-5xl space-y-2">
						{#each inspectDuplicateTurnKeys(bridge.selectedTab.turns) as turn (turn.id)}
							<TurnCard
								tabId={bridge.selectedTab.tabId}
								provider={bridge.selectedTab.provider}
								{turn}
								parsedTurn={bridge.selectedTab.parsedTurns.find((p) => p.turnId === turn.id)}
								autoExecute={bridge.selectedTab.autoExecute}
								runningBlocks={bridge.runningBlocks}
								codeResults={bridge.codeResults}
								onExecuteBlock={(turnId, bId) =>
									bridge.executeBlock(bridge.selectedTab!.tabId, turnId, bId, false)}
								onWriteBlock={(bId, path, code) =>
									bridge.writeBlock(bridge.selectedTab!.tabId, bId, path, code)}
								onExtractMessage={(tId, turnId) => bridge.openExtractModal(tId, turnId)}
								onRunTurnCommands={(tId, turnId, selectedBlocks) =>
									bridge.runTurnCommands(tId, turnId, selectedBlocks)}
								onCancelBlock={(bId) => bridge.cancelTask(undefined, bId)}
								onSendResult={(tId, res) => bridge.sendExecutionResults(tId, [res])}
								onSendBatchResults={(tId, results) => bridge.sendExecutionResults(tId, results)}
								onEditTurn={(tId, turnId, chatContent) => bridge.editTurn(tId, turnId, chatContent)}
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

			{#if bridge.currentTask}
				<div class="border-t border-amber-800/60 bg-amber-950/25 px-4 py-2">
					<div class="mx-auto flex max-w-5xl items-start justify-between gap-3">
						<div class="min-w-0 flex-1">
							<div class="flex items-center gap-2 text-xs font-semibold text-amber-300">
								<Loader2 class="h-3.5 w-3.5 animate-spin" />
								<span>
									Running {bridge.currentTask.lang.toUpperCase()} ({bridge.currentTask.idx}/{bridge.currentTask.total})
								</span>
							</div>
							{#if bridge.currentTask.tail.length > 0}
								<pre
									class="mt-1 max-h-24 overflow-auto font-mono text-[11px] whitespace-pre-wrap text-zinc-300">{bridge.currentTask.tail.join('\n')}</pre>
							{/if}
						</div>
						<button
							type="button"
							onclick={() => bridge.cancelTask(bridge.currentTask?.taskId)}
							class="inline-flex shrink-0 items-center gap-1 rounded-md border border-rose-500/40 bg-rose-500/15 px-2.5 py-1 text-xs font-medium text-rose-200 transition hover:bg-rose-500/25"
							title="Stop running command without sending reply to AI"
						>
							<Square class="h-3 w-3 fill-current" /> Stop
						</button>
					</div>
				</div>
			{/if}

			{#if bridge.selectedTab}
				<PromptComposer
					tabId={bridge.selectedTab.tabId}
					isPrinting={bridge.selectedTab.isPrinting}
					tabHasActiveTask={bridge.hasActiveTask(bridge.selectedTab.tabId)}
					showJumpToBottom={!followBottom}
					promptQueueDelayMs={bridge.selectedTab.promptQueueDelayMs}
					promptQueue={bridge.selectedTab.promptQueue}
					promptQueueConfig={bridge.serverConfig.promptQueue}
					onJumpToBottom={jumpToBottom}
					onSubmit={(id, text) => bridge.submitPrompt(id, text)}
					onEnqueue={(id, text) => bridge.enqueuePrompt(id, text)}
					onRemoveQueued={(id, itemId) => bridge.removeQueuedPrompt(id, itemId)}
					onUpdateQueued={(id, itemId, text) => bridge.updateQueuedPrompt(id, itemId, text)}
					onClearQueue={(id) => bridge.clearPromptQueue(id)}
					onMoveQueued={(id, itemId, dir) => bridge.moveQueuedPrompt(id, itemId, dir)}
					onSendQueuedNow={(id, itemId) => bridge.sendQueuedPromptNow(id, itemId)}
					onUpdateQueueConfig={(patch) => bridge.setServerConfig({ promptQueue: patch })}
				/>
				<PwdBar
					tabId={bridge.selectedTab.tabId}
					cwd={bridge.selectedTab.cwd}
					homeDir={bridge.homeDir}
					suggestions={bridge.dirSuggestions}
					error={bridge.cwdError}
					onRequestDirs={(id, partial) => bridge.listDirs(id, partial)}
					onApplyCwd={(id, cwd) => bridge.setCwd(id, cwd)}
				/>
			{/if}
		</div>

		{#if queueOpen || logsOpen}
			<RightSidebar
				{queueOpen}
				{logsOpen}
				queueDepth={bridge.queueDepth}
				currentTask={bridge.currentTask}
				finishedResults={Object.values(bridge.codeResults).filter(
					(r) => !bridge.hiddenFinishedBlockIds[r.blockId]
				)}
				logs={bridge.logs}
				onCancelTask={(taskId) => bridge.cancelTask(taskId)}
				onCloseQueue={() => (queueOpen = false)}
				onCloseLogs={() => (logsOpen = false)}
			/>
		{/if}
	</div>

	<SettingsModal
		open={settingsOpen}
		selectedTab={bridge.tabs.find((tab) => tab.tabId === settingsTabId) ?? null}
		serverConfig={bridge.serverConfig}
		onClose={() => (settingsOpen = false)}
		onToggleAutoExec={(id, enabled) => bridge.setAutoExecute(id, enabled)}
		onUpdateServerConfig={(patch) => bridge.setServerConfig(patch)}
		onSetChatTimeout={(tabId, timeout, inheritServerDefault) =>
			bridge.setChatTimeout({ tabId, timeout, inheritServerDefault })}
	/>

	<ExtractModal
		modal={bridge.extractModal}
		onClose={() => bridge.closeExtractModal()}
		onToggleItem={(p) => bridge.toggleExtractItem(p)}
		onSetAllUpdates={(checked) => bridge.setExtractAllUpdates(checked)}
		onApply={() => bridge.applySelectedExtract()}
	/>

	{#if bridge.exportNotice}
		<div
			class="fixed top-12 right-3 z-50 max-w-md rounded-lg border px-3 py-2 text-xs shadow-lg {bridge.exportNotice.ok
				? 'border-emerald-500/40 bg-emerald-950/90 text-emerald-200'
				: 'border-rose-500/40 bg-rose-950/90 text-rose-200'}"
			role="status"
		>
			{bridge.exportNotice.message}
		</div>
	{/if}
</div>

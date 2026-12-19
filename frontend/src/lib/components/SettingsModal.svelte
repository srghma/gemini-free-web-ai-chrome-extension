<script lang="ts">
	import { RotateCcw, Settings, X } from '@lucide/svelte';
	import type { SetServerConfigIn } from '../../../../shared/frontend/set_server_config/in';
	import type { ServerConfigDto } from '../../../../shared/frontend/settings/global';
	import type { TabSessionDto } from '../../../../shared/frontend/settings/chat';
	import type { ValidMinutesDuration } from '../../../../shared/common/valid_minutes_duration';
	import { uiConfig } from '../ui/uiConfig.svelte';

	interface Props {
		open: boolean;
		selectedTab: TabSessionDto | null;
		serverConfig: ServerConfigDto;
		onClose: () => void;
		onToggleAutoExec: (tabId: string, enabled: boolean) => void;
		onUpdateServerConfig: (patch: SetServerConfigIn) => void;
		onSetChatTimeout: (tabId: string, timeout: ValidMinutesDuration, inheritServerDefault: boolean) => void;
	}

	let {
		open,
		selectedTab,
		serverConfig,
		onClose,
		onToggleAutoExec,
		onUpdateServerConfig,
		onSetChatTimeout
	}: Props = $props();

	function formatDuration(minutes: ValidMinutesDuration): string {
		const hours = Math.floor(minutes / 60);
		const rest = minutes % 60;
		return `${hours ? `${hours}h` : ''}${rest ? `${rest}m` : ''}`;
	}

	function parseDuration(value: string): ValidMinutesDuration | null {
		const match = /^(?:(\d+)h)?(?:(\d+)m)?$/.exec(value.trim());
		if (!match || (!match[1] && !match[2])) return null;
		const hours = Number(match[1] ?? 0);
		const minutes = Number(match[2] ?? 0);
		const totalMinutes = hours * 60 + minutes;
		if (minutes >= 60 || totalMinutes < 1 || totalMinutes > 1440) return null;
		return totalMinutes as ValidMinutesDuration;
	}
</script>

{#if open}
	<div
		class="fixed inset-0 z-50 flex items-center justify-center bg-black/70 p-4 backdrop-blur-sm"
		role="dialog"
		aria-modal="true"
	>
		<div class="w-full max-w-md rounded-xl border border-zinc-800 bg-zinc-950 shadow-2xl">
			<header class="flex items-center justify-between border-b border-zinc-800 px-4 py-2.5">
				<div class="flex items-center gap-2 text-sm font-semibold text-zinc-100">
					<Settings class="h-4 w-4 text-indigo-400" />
					<span>Configure Bridge</span>
				</div>
				<button
					type="button"
					onclick={onClose}
					class="rounded-md p-1 text-zinc-400 hover:bg-zinc-800 hover:text-zinc-200"
				>
					<X class="h-4 w-4" />
				</button>
			</header>

			<div class="max-h-[75vh] space-y-4 overflow-y-auto p-4 text-xs">
				{#if !selectedTab}
				<section class="space-y-2">
					<h3 class="text-[11px] font-semibold tracking-wider text-zinc-400 uppercase">
						UI Display
					</h3>

					<label class="flex items-center justify-between gap-2 rounded-lg border border-zinc-800/80 bg-zinc-900/50 px-3 py-2">
						<span class="text-zinc-200">Fold code blocks by default</span>
						<input
							type="checkbox"
							checked={uiConfig.value.foldCodeBlocks}
							onchange={(e) =>
								uiConfig.update({ foldCodeBlocks: (e.currentTarget as HTMLInputElement).checked })}
							class="h-4 w-4 accent-indigo-500"
						/>
					</label>

					<label class="flex items-center justify-between gap-2 rounded-lg border border-zinc-800/80 bg-zinc-900/50 px-3 py-2">
						<span class="text-zinc-200">Max folded code lines</span>
						<input
							type="number"
							min={3}
							max={200}
							value={uiConfig.value.maxCodeLines}
							onchange={(e) => {
								const val = Number((e.currentTarget as HTMLInputElement).value);
								if (Number.isFinite(val) && val >= 3) {
									uiConfig.update({ maxCodeLines: Math.floor(val) });
								}
							}}
							class="w-20 rounded border border-zinc-700 bg-zinc-950 px-2 py-1 text-right font-mono text-zinc-100 focus:border-indigo-500 focus:outline-none"
						/>
					</label>

					<label class="flex items-center justify-between gap-2 rounded-lg border border-zinc-800/80 bg-zinc-900/50 px-3 py-2">
						<span class="text-zinc-200">Fold user messages by default</span>
						<input
							type="checkbox"
							checked={uiConfig.value.foldUserMessages}
							onchange={(e) =>
								uiConfig.update({
									foldUserMessages: (e.currentTarget as HTMLInputElement).checked
								})}
							class="h-4 w-4 accent-indigo-500"
						/>
					</label>
				</section>
				{/if}

				<section class="space-y-2">
					<h3 class="text-[11px] font-semibold tracking-wider text-zinc-400 uppercase">
						Execution &amp; Settings
					</h3>

					{#if selectedTab}
						<label class="flex items-center justify-between gap-2 rounded-lg border px-3 py-2 {selectedTab.autoExecute !== serverConfig.autoExecute ? 'border-amber-700/70 bg-amber-950/30' : 'border-zinc-800/80 bg-zinc-900/50'}">
							<span class="text-zinc-200">Auto-Execute for this chat</span>
							<input
								type="checkbox"
								checked={selectedTab.autoExecute}
								onchange={(e) =>
									onToggleAutoExec(
										selectedTab.tabId,
										(e.currentTarget as HTMLInputElement).checked
									)}
								class="h-4 w-4 accent-emerald-500"
							/>
						</label>
					{/if}

					{#if !selectedTab}
					<label class="flex items-center justify-between gap-2 rounded-lg border border-zinc-800/80 bg-zinc-900/50 px-3 py-2">
						<div>
							<div class="text-zinc-200">Auto-execute by default for new chats</div>
							<div class="text-[10px] text-zinc-500">Existing chats keep their own setting</div>
						</div>
						<input type="checkbox" checked={serverConfig.autoExecute}
							onchange={(e) => onUpdateServerConfig({ autoExecute: (e.currentTarget as HTMLInputElement).checked })}
							class="h-4 w-4 accent-emerald-500" />
					</label>
					<label class="flex items-center justify-between gap-2 rounded-lg border border-zinc-800/80 bg-zinc-900/50 px-3 py-2">
						<div>
							<div class="text-zinc-200">Global default timeout</div>
							<div class="text-[10px] text-zinc-500">For example 5m, 2h, or 3h15m</div>
						</div>
		<input type="text" value={formatDuration(serverConfig.defaultTimeout)}
							onchange={(e) => {
				const value = parseDuration(e.currentTarget.value);
				if (value) onUpdateServerConfig({ defaultTimeout: value });
							}}
							class="w-20 rounded border border-zinc-700 bg-zinc-950 px-2 py-1 text-right font-mono text-zinc-100" />
					</label>
					{/if}

					{#if selectedTab}
						{@const inheritsTimeout = selectedTab.timeoutOverride == null}
						<label class="flex items-center justify-between gap-2 rounded-lg border border-zinc-800/80 bg-zinc-900/50 px-3 py-2">
							<span class="text-zinc-200">Use global timeout for this chat</span>
							<input type="checkbox" checked={inheritsTimeout}
								onchange={(e) => onSetChatTimeout(selectedTab.tabId, selectedTab.timeoutOverride ?? serverConfig.defaultTimeout, e.currentTarget.checked)}
								class="h-4 w-4 accent-indigo-500" />
						</label>
						{#if !inheritsTimeout}
							<label class="flex items-center justify-between gap-2 rounded-lg border border-amber-700/70 bg-amber-950/30 px-3 py-2">
								<span class="text-zinc-200">Chat timeout</span>
								<input type="text" value={formatDuration(selectedTab.timeoutOverride ?? serverConfig.defaultTimeout)}
									onchange={(e) => {
								const value = parseDuration(e.currentTarget.value);
								if (value) onSetChatTimeout(selectedTab.tabId, value, false);
									}}
									class="w-20 rounded border border-zinc-700 bg-zinc-950 px-2 py-1 text-right font-mono text-zinc-100" />
							</label>
						{/if}
					{/if}

					{#if !selectedTab}
					<label class="flex items-center justify-between gap-2 rounded-lg border border-zinc-800/80 bg-zinc-900/50 px-3 py-2">
						<div>
							<div class="text-zinc-200">After a command fails</div>
							<div class="text-[10px] text-zinc-500">Choose which remaining commands can continue</div>
						</div>
						<select
							value={serverConfig.batchFailurePolicy}
							onchange={(e) =>
								onUpdateServerConfig({
									batchFailurePolicy: (e.currentTarget as HTMLSelectElement).value as typeof serverConfig.batchFailurePolicy
								})}
							class="rounded border border-zinc-700 bg-zinc-950 px-2 py-1 text-zinc-100"
						>
							<option value="continueAll">Continue all commands</option>
							<option value="skipUnsafeScripts">Skip later scripts only</option>
							<option value="stopAll">Stop the entire batch</option>
						</select>
					</label>

					<label class="flex items-center justify-between gap-2 rounded-lg border border-zinc-800/80 bg-zinc-900/50 px-3 py-2">
						<div>
							<div class="text-zinc-200">Max AI requests / min</div>
							<div class="text-[10px] text-zinc-500">Per-tab sliding-window rate limit (default 15, max 30)</div>
						</div>
						<input
							type="number"
							min={1}
							max={30}
							value={serverConfig.maxRpm}
							onchange={(e) => {
								const val = Number((e.currentTarget as HTMLInputElement).value);
								if (Number.isFinite(val) && val >= 1) {
									onUpdateServerConfig({ maxRpm: Math.min(30, Math.floor(val)) });
								}
							}}
							class="w-20 rounded border border-zinc-700 bg-zinc-950 px-2 py-1 text-right font-mono text-zinc-100 focus:border-indigo-500 focus:outline-none"
						/>
					</label>
					{/if}
				</section>

				{#if !selectedTab}
				<section class="space-y-2">
					<h3 class="text-[11px] font-semibold tracking-wider text-zinc-400 uppercase">
						Prompt Queue
					</h3>

					<label class="flex items-center justify-between gap-2 rounded-lg border border-zinc-800/80 bg-zinc-900/50 px-3 py-2">
						<span class="text-zinc-200">Auto-send queued prompts</span>
						<input
							type="checkbox"
							checked={serverConfig.promptQueue.autoSend}
							onchange={(e) =>
								onUpdateServerConfig({
									promptQueue: { autoSend: (e.currentTarget as HTMLInputElement).checked }
								})}
							class="h-4 w-4 accent-indigo-500"
						/>
					</label>

					<label class="flex items-center justify-between gap-2 rounded-lg border border-zinc-800/80 bg-zinc-900/50 px-3 py-2">
						<span class="text-zinc-200">Send from queue only if didn't find command to execute</span>
						<input
							type="checkbox"
							checked={serverConfig.promptQueue.onlyIfNoCommands}
							onchange={(e) =>
								onUpdateServerConfig({
									promptQueue: {
										onlyIfNoCommands: (e.currentTarget as HTMLInputElement).checked
									}
								})}
							class="h-4 w-4 accent-indigo-500"
						/>
					</label>

					<label class="flex items-center justify-between gap-2 rounded-lg border border-zinc-800/80 bg-zinc-900/50 px-3 py-2">
						<span class="text-zinc-200">Combine all queued prompts into one</span>
						<input
							type="checkbox"
							checked={serverConfig.promptQueue.combineAll}
							onchange={(e) =>
								onUpdateServerConfig({
									promptQueue: { combineAll: (e.currentTarget as HTMLInputElement).checked }
								})}
							class="h-4 w-4 accent-indigo-500"
						/>
					</label>

					<label class="flex items-center justify-between gap-2 rounded-lg border border-zinc-800/80 bg-zinc-900/50 px-3 py-2">
						<span class="text-zinc-200">Pause auto-send on command error</span>
						<input
							type="checkbox"
							checked={serverConfig.promptQueue.pauseOnError}
							onchange={(e) =>
								onUpdateServerConfig({
									promptQueue: { pauseOnError: (e.currentTarget as HTMLInputElement).checked }
								})}
							class="h-4 w-4 accent-indigo-500"
						/>
					</label>

					<label class="flex items-center justify-between gap-2 rounded-lg border border-zinc-800/80 bg-zinc-900/50 px-3 py-2">
						<span class="text-zinc-200">Auto-send delay (ms)</span>
						<input
							type="number"
							min={0}
							step={100}
							value={serverConfig.promptQueue.delayMs}
							onchange={(e) => {
								const val = Number((e.currentTarget as HTMLInputElement).value);
								if (Number.isFinite(val) && val >= 0) {
									onUpdateServerConfig({ promptQueue: { delayMs: Math.floor(val) } });
								}
							}}
							class="w-24 rounded border border-zinc-700 bg-zinc-950 px-2 py-1 text-right font-mono text-zinc-100 focus:border-indigo-500 focus:outline-none"
						/>
					</label>
				</section>
				{/if}

				{#if !selectedTab}
				<section class="space-y-2">
					<h3 class="text-[11px] font-semibold tracking-wider text-zinc-400 uppercase">
						Log Rotation
					</h3>

					<label class="flex items-center justify-between gap-2 rounded-lg border border-zinc-800/80 bg-zinc-900/50 px-3 py-2">
						<span class="text-zinc-200">Max lines per log file</span>
						<input
							type="number"
							min={1}
							step={10000}
							value={serverConfig.logRotation.maxLines}
							onchange={(e) => {
								const val = Number((e.currentTarget as HTMLInputElement).value);
								if (Number.isFinite(val) && val >= 1) {
									onUpdateServerConfig({ logRotation: { maxLines: Math.floor(val) } });
								}
							}}
							class="w-28 rounded border border-zinc-700 bg-zinc-950 px-2 py-1 text-right font-mono text-zinc-100 focus:border-indigo-500 focus:outline-none"
						/>
					</label>

					<label class="flex items-center justify-between gap-2 rounded-lg border border-zinc-800/80 bg-zinc-900/50 px-3 py-2">
						<span class="text-zinc-200">Max chars per log file</span>
						<input
							type="number"
							min={1}
							step={1000000}
							value={serverConfig.logRotation.maxChars}
							onchange={(e) => {
								const val = Number((e.currentTarget as HTMLInputElement).value);
								if (Number.isFinite(val) && val >= 1) {
									onUpdateServerConfig({ logRotation: { maxChars: Math.floor(val) } });
								}
							}}
							class="w-28 rounded border border-zinc-700 bg-zinc-950 px-2 py-1 text-right font-mono text-zinc-100 focus:border-indigo-500 focus:outline-none"
						/>
					</label>

					<label class="flex items-center justify-between gap-2 rounded-lg border border-zinc-800/80 bg-zinc-900/50 px-3 py-2">
						<span class="text-zinc-200">Max backup files</span>
						<input
							type="number"
							min={0}
							max={50}
							value={serverConfig.logRotation.maxBackups}
							onchange={(e) => {
								const val = Number((e.currentTarget as HTMLInputElement).value);
								if (Number.isFinite(val) && val >= 0) {
									onUpdateServerConfig({ logRotation: { maxBackups: Math.floor(val) } });
								}
							}}
							class="w-20 rounded border border-zinc-700 bg-zinc-950 px-2 py-1 text-right font-mono text-zinc-100 focus:border-indigo-500 focus:outline-none"
						/>
					</label>
				</section>
				{/if}
			</div>

			<footer class="flex items-center justify-between border-t border-zinc-800 px-4 py-2.5">
				{#if selectedTab && (selectedTab.timeoutOverride != null || selectedTab.autoExecute !== serverConfig.autoExecute)}
				<button
					type="button"
					onclick={() => {
						if (selectedTab!.timeoutOverride != null) onSetChatTimeout(selectedTab!.tabId, serverConfig.defaultTimeout, true);
						if (selectedTab!.autoExecute !== serverConfig.autoExecute) onToggleAutoExec(selectedTab!.tabId, serverConfig.autoExecute);
					}}
					class="inline-flex items-center gap-1.5 rounded-md border border-zinc-800 bg-zinc-900 px-2.5 py-1 text-xs text-zinc-400 hover:text-zinc-200"
				>
					<RotateCcw class="h-3.5 w-3.5" /> Reset to current global settings
				</button>
				{:else}<span></span>{/if}
				<button
					type="button"
					onclick={onClose}
					class="rounded-md bg-indigo-600 px-3 py-1 text-xs font-medium text-white hover:bg-indigo-500"
				>
					Done
				</button>
			</footer>
		</div>
	</div>
{/if}

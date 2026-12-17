<script lang="ts">
	import { Scale } from '@lucide/svelte';
	import type { PreferenceVoteData } from '../../../../shared/common/preference_vote/types';

	interface Props {
		tabId: string;
		vote: PreferenceVoteData;
		onSelectVariant: (tabId: string, idx: number) => void;
	}

	let { tabId, vote, onSelectVariant }: Props = $props();
</script>

<div class="rounded-xl border border-amber-500/40 bg-amber-950/20 p-4">
	<div class="mb-3 flex items-center gap-2 text-xs font-semibold text-amber-300">
		<Scale class="h-4 w-4" />
		<span>{vote.question}</span>
	</div>

	<div class="grid gap-3 md:grid-cols-2">
		{#each vote.options as opt (opt.index)}
			<div
				class="flex flex-col justify-between rounded-lg border border-zinc-800 bg-zinc-950/90 p-3"
			>
				<pre
					class="mb-3 max-h-64 overflow-auto font-mono text-xs whitespace-pre-wrap text-zinc-300">{opt.text}</pre>
				<button
					type="button"
					onclick={() => onSelectVariant(tabId, opt.index)}
					class="rounded-md bg-amber-600 px-3 py-1.5 text-xs font-semibold text-white transition hover:bg-amber-500"
				>
					Select Option {opt.index + 1} ({opt.side})
				</button>
			</div>
		{/each}
	</div>
</div>

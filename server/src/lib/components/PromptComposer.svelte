<script lang="ts">
	import { Send } from '@lucide/svelte';

	interface Props {
		tabId: string;
		isPrinting: boolean;
		onSubmit: (tabId: string, text: string) => void;
	}

	let { tabId, isPrinting, onSubmit }: Props = $props();
	let text = $state('');

	function send() {
		const trimmed = text.trim();
		if (!trimmed) return;
		onSubmit(tabId, trimmed);
		text = '';
	}
</script>

<div class="border-t border-zinc-800 bg-zinc-950 p-3">
	<div class="mx-auto flex max-w-4xl items-end gap-2">
		<textarea
			bind:value={text}
			rows={2}
			placeholder="Send prompt to Chrome AI Studio tab (Ctrl+Enter to submit)..."
			onkeydown={(e) => {
				if (e.key === 'Enter' && (e.ctrlKey || e.metaKey)) {
					e.preventDefault();
					send();
				}
			}}
			class="flex-1 resize-y rounded-xl border border-zinc-800 bg-zinc-900 px-3 py-2 text-sm text-zinc-100 placeholder-zinc-500 focus:border-indigo-500 focus:outline-none"
		></textarea>
		<button
			type="button"
			disabled={isPrinting || !text.trim()}
			onclick={send}
			class="inline-flex h-10 items-center gap-1.5 rounded-xl bg-indigo-600 px-4 text-xs font-semibold text-white transition hover:bg-indigo-500 disabled:opacity-40"
		>
			<Send class="h-3.5 w-3.5" /> Send
		</button>
	</div>
</div>

<script lang="ts">
	import { Send } from '@lucide/svelte';

	interface Props {
		tabId: string;
		isPrinting: boolean;
		onSubmit: (tabId: string, text: string) => void;
	}

	let { tabId, isPrinting, onSubmit }: Props = $props();
	let drafts = $state<Record<string, string>>({});

	const text = $derived(drafts[tabId] ?? '');

	function setDraft(value: string) {
		drafts = { ...drafts, [tabId]: value };
	}

	function send() {
		const trimmed = text.trim();
		if (!trimmed) return;
		onSubmit(tabId, trimmed);
		setDraft('');
	}
</script>

<div class="border-t border-zinc-800 bg-zinc-950 px-3 py-2">
	<div class="mx-auto flex max-w-5xl items-end gap-2">
		<textarea
			value={text}
			oninput={(e) => setDraft((e.currentTarget as HTMLTextAreaElement).value)}
			rows={2}
			placeholder="Send prompt to tab [{tabId}] (Ctrl+Enter to submit)..."
			onkeydown={(e) => {
				if (e.key === 'Enter' && (e.ctrlKey || e.metaKey)) {
					e.preventDefault();
					send();
				}
			}}
			class="flex-1 resize-y rounded-lg border border-zinc-800 bg-zinc-900 px-2.5 py-1.5 text-xs text-zinc-100 placeholder-zinc-500 focus:border-indigo-500 focus:outline-none"
		></textarea>
		<button
			type="button"
			disabled={isPrinting || !text.trim()}
			onclick={send}
			class="inline-flex h-8 items-center gap-1.5 rounded-lg bg-indigo-600 px-3 text-xs font-semibold text-white transition hover:bg-indigo-500 disabled:opacity-40"
		>
			<Send class="h-3.5 w-3.5" /> Send
		</button>
	</div>
</div>

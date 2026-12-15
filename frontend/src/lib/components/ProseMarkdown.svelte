<script lang="ts">
	import { marked, type Token, type Tokens } from 'marked';

	interface Props {
		text: string;
	}

	let { text }: Props = $props();
	const tokens = $derived(marked.lexer(text));

	function getInlineText(t: Token): string {
		if ('text' in t && typeof t.text === 'string') return t.text;
		if ('raw' in t && typeof t.raw === 'string') return t.raw;
		return '';
	}

	function inlineTokens(t: Token): Token[] {
		return 'tokens' in t && Array.isArray(t.tokens) ? t.tokens : [];
	}
</script>

{#snippet renderInline(items: Token[])}
	{#each items as tok, i (i)}
		{#if tok.type === 'strong'}
			<strong class="font-semibold text-zinc-100">{@render renderInline(inlineTokens(tok))}</strong>
		{:else if tok.type === 'em'}
			<em class="italic">{@render renderInline(inlineTokens(tok))}</em>
		{:else if tok.type === 'codespan'}
			<code class="rounded bg-zinc-800 px-1.5 py-0.5 font-mono text-[0.85em] text-amber-200">
				{(tok as Tokens.Codespan).text}
			</code>
		{:else if tok.type === 'link'}
			{@const link = tok as Tokens.Link}
			<a
				href={link.href}
				target="_blank"
				rel="noopener noreferrer"
				class="text-indigo-400 underline hover:text-indigo-300"
			>
				{@render renderInline(inlineTokens(tok))}
			</a>
		{:else if tok.type === 'del'}
			<del class="text-zinc-500">{@render renderInline(inlineTokens(tok))}</del>
		{:else if tok.type === 'br'}
			<br />
		{:else}
			{getInlineText(tok)}
		{/if}
	{/each}
{/snippet}

<div class="prose prose-sm max-w-none space-y-2 text-zinc-200 prose-invert">
	{#each tokens as tok, idx (idx)}
		{#if tok.type === 'heading'}
			{@const h = tok as Tokens.Heading}
			<div
				class="font-semibold text-zinc-100 {h.depth === 1
					? 'text-lg'
					: h.depth === 2
						? 'text-base'
						: 'text-sm'}"
			>
				{@render renderInline(h.tokens ?? [])}
			</div>
		{:else if tok.type === 'paragraph'}
			{@const p = tok as Tokens.Paragraph}
			<p class="leading-relaxed">{@render renderInline(p.tokens ?? [])}</p>
		{:else if tok.type === 'list'}
			{@const list = tok as Tokens.List}
			{#if list.ordered}
				<ol class="list-decimal space-y-1 pl-5">
					{#each list.items as item, j (j)}
						<li>{@render renderInline(item.tokens ?? [])}</li>
					{/each}
				</ol>
			{:else}
				<ul class="list-disc space-y-1 pl-5">
					{#each list.items as item, j (j)}
						<li>{@render renderInline(item.tokens ?? [])}</li>
					{/each}
				</ul>
			{/if}
		{:else if tok.type === 'blockquote'}
			{@const bq = tok as Tokens.Blockquote}
			<blockquote class="border-l-2 border-zinc-700 pl-3 text-zinc-400 italic">
				{bq.text}
			</blockquote>
		{:else if tok.type === 'hr'}
			<hr class="border-zinc-800" />
		{:else if tok.type !== 'space'}
			<p class="leading-relaxed whitespace-pre-wrap">{getInlineText(tok)}</p>
		{/if}
	{/each}
</div>

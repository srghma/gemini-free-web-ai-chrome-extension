# Web Chat Providers TODO

Other free / high-quota web chat UIs to add to the multiplexer (excluding Claude due to strict web token limits):

- [ ] **Qwen Chat** (`https://chat.qwen.ai/*`) — generous free Qwen3 / Qwen-Coder limits; `fetch` SSE completion endpoint.
- [ ] **Google Gemini Web** (`https://gemini.google.com/*`) — free Gemini models; Closure batchexecute/StreamGenerate RPC.
- [ ] **Grok** (`https://grok.com/*`) — generous free tier; `fetch` streaming JSON lines.
- [x] ~~**Kimi**~~ — **unsupported / removed** (real transport is Connect-RPC over
      fetch; `providers/kimi/*` is kept on disk but is not wired into the registry,
      manifest, or `injected.ts`). See PLAN.md backlog #2.
- [ ] **Z.ai / GLM** (`https://chat.z.ai/*`) — free GLM models; `fetch` SSE.
- [ ] **Mistral Le Chat** (`https://chat.mistral.ai/*`) — free coding/chat limits; `fetch` stream.
- [ ] **Perplexity** (`https://www.perplexity.ai/*`) — search-backed web chat; `fetch` SSE.

## Debugging Live Selectors & Stream Payloads

When testing a provider tab in Chrome DevTools Console:
1. Check `window.__bridgeDebug` (set by `injected.ts` in MAIN world) to see `lastUrl`, `lastRequestPayload`, `lastResponseLength`, and `lastResponseTail`.
2. Inspect composer / stop / send selectors:
   - ChatGPT: `document.querySelector('#prompt-textarea')`, `document.querySelector('[data-testid="stop-button"]')`
   - DeepSeek: `document.querySelector('textarea')`, `document.querySelectorAll('.ds-message')`

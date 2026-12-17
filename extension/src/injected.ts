// Runs in page's MAIN world to intercept XHR & fetch RPCs (non-streaming, strict transport checks)
import type { ProviderId } from "./types";
import {
  createBridgeDiagnostics,
  type BridgeTransport,
} from "./bridgeDiagnostics";

(() => {
  type Transport = BridgeTransport;

  interface BridgeWindow extends Window {
    __gemini_bridge_injected: boolean;
  }

  const win = window as unknown as BridgeWindow;
  if (win.__gemini_bridge_injected) return;
  win.__gemini_bridge_injected = true;

  const ALLOWED_TRANSPORTS: Record<ProviderId, ReadonlyArray<Transport>> = {
    aistudio: ["xhr"],
    chatgpt: ["fetch"],
    deepseek: ["fetch", "xhr"],
    kimi: ["fetch"],
    qwen: ["fetch"],
  };

  const { debugState, record: recordDiagnostic } = createBridgeDiagnostics(win);

  const dispatch = (name: string, detail: unknown): void => {
    window.dispatchEvent(new CustomEvent(name, { detail }));
  };

  const reportError = (
    provider: ProviderId,
    transport: Transport,
    url: string,
    message: string
  ): void => {
    const fullMsg = `[Bridge] (${provider}/${transport}) ${message} [${url}]`;
    debugState.lastError = fullMsg;
    console.error(new Error(fullMsg));
    dispatch("bridge_generation_error", { provider, transport, url, error: fullMsg });
  };

  const detectNetworkProvider = (
    url: string,
    method: string
  ): { provider: ProviderId; model?: string } | null => {
    const upperMethod = method.toUpperCase();
    if (upperMethod !== "POST") return null;

    const host = location.hostname;
    if (
      (host === "aistudio.google.com" || host.endsWith(".aistudio.google.com")) &&
      /MakerSuiteService\/GenerateContent/i.test(url)
    ) {
      return { provider: "aistudio", model: "" };
    }
    if (
      (host === "chatgpt.com" || host.endsWith(".chatgpt.com")) &&
      /\/backend-api\/(?:f\/)?conversation(?:\?|$)/i.test(url)
    ) {
      return { provider: "chatgpt", model: "chatgpt" };
    }
    if (
      (host === "deepseek.com" || host.endsWith(".deepseek.com")) &&
      /\/api\/v0\/chat\/(?:completion|regenerate|continue|edit_message)/i.test(url)
    ) {
      return { provider: "deepseek", model: "deepseek-chat" };
    }
    if (
      (host === "qwen.ai" || host.endsWith(".qwen.ai")) &&
      /\/api\/(?:v2\/)?chat\/completions(?:\?|$)/i.test(url)
    ) {
      return { provider: "qwen", model: "qwen" };
    }

    return null;
  };

  const extractModel = (provider: ProviderId, payload: unknown, fallbackModel?: string): string => {
    if (provider === "aistudio" && Array.isArray(payload) && typeof payload[0] === "string") {
      return payload[0];
    }
    if (payload && typeof payload === "object" && !Array.isArray(payload)) {
      const obj = payload as Record<string, unknown>;
      if (typeof obj.model === "string" && obj.model) return obj.model;
    }
    return fallbackModel || provider;
  };

  const isSseStreamComplete = (raw: string): boolean =>
    /(?:^|\n)data:\s*(?:\[DONE\]|\{"type":"message_stream_complete")/.test(raw);

  // --- 1. XHR Interception (AI Studio Closure RPC; errors on fetch-only providers) ---
  const origOpen = XMLHttpRequest.prototype.open;
  const origSend = XMLHttpRequest.prototype.send;

  type XHRWithMeta = XMLHttpRequest & { _url?: string | URL; _method?: string; _sendId?: number };

  const patchOpen = function (
    this: XHRWithMeta,
    method: string,
    url: string | URL,
    async?: boolean,
    username?: string | null,
    password?: string | null
  ): void {
    this._method = method;
    this._url = url;
    this._sendId = (this._sendId ?? 0) + 1;
    if (typeof async === "boolean") {
      const fn = origOpen as (
        m: string,
        u: string | URL,
        a: boolean,
        un?: string | null,
        pw?: string | null
      ) => void;
      fn.call(this, method, url, async, username, password);
    } else {
      const fn = origOpen as (m: string, u: string | URL) => void;
      fn.call(this, method, url);
    }
  };
  XMLHttpRequest.prototype.open = patchOpen as typeof XMLHttpRequest.prototype.open;

  XMLHttpRequest.prototype.send = function (
    this: XHRWithMeta,
    body?: Document | XMLHttpRequestBodyInit | null
  ): void {
    const url = String(this._url || "");
    const method = String(this._method || "GET");
    if (method.toUpperCase() === "POST" && /\/chat\/completions\/stop(?:\?|$)/i.test(url)) {
      recordDiagnostic("stop_request", { transport: "xhr", phase: "start", method, url });
      this.addEventListener(
        "loadend",
        () =>
          recordDiagnostic("stop_request", {
            transport: "xhr",
            phase: "end",
            method,
            url,
            status: this.status,
            statusText: this.statusText,
          }),
        { once: true }
      );
    }
    const matched = detectNetworkProvider(url, method);

    if (matched) {
      debugState.provider = matched.provider;
      debugState.transport = "xhr";
      debugState.lastUrl = url;
      debugState.lastError = null;

      if (!ALLOWED_TRANSPORTS[matched.provider].includes("xhr")) {
        reportError(
          matched.provider,
          "xhr",
          url,
          `Unexpected XHR transport (allowed: ${ALLOWED_TRANSPORTS[matched.provider].join(", ")})`
        );
        origSend.call(this, body);
        return;
      }

      const sendId = (this._sendId ?? 0) + 1;
      this._sendId = sendId;
      const ac = new AbortController();
      let parsedBody: unknown = null;
      let lastText = "";
      let finished = false;

      try {
        if (typeof body === "string") {
          parsedBody = JSON.parse(body);
        }
      } catch (e) {
        console.warn(`[Bridge] Failed to parse XHR request body as JSON: ${String(e)}`);
      }

      const reqModel = extractModel(matched.provider, parsedBody, matched.model);
      debugState.lastRequestPayload = parsedBody;

      dispatch("bridge_generation_start", {
        provider: matched.provider,
        model: reqModel,
        payload: parsedBody,
      });

      const readResponseText = (): string => {
        try {
          return typeof this.responseText === "string" ? this.responseText : "";
        } catch (e) {
          console.warn(`[Bridge] Could not read XHR responseText: ${String(e)}`);
          return "";
        }
      };

      const cacheChunk = (): void => {
        if (finished || this._sendId !== sendId) return;
        const text = readResponseText();
        if (text && text.length > lastText.length) {
          lastText = text;
          debugState.lastResponseLength = lastText.length;
          debugState.lastResponseTail = lastText.slice(-400);
          debugState.lastFullResponse = lastText;
        }
      };

      const notifyFinished = (reason: string): void => {
        if (finished || this._sendId !== sendId) return;
        const text = readResponseText();
        if (text && text.length > lastText.length) {
          lastText = text;
        }

        if (this.status >= 400) {
          finished = true;
          ac.abort();
          reportError(
            matched.provider,
            "xhr",
            url,
            `HTTP ${this.status} ${this.statusText || ""} (${reason})`
          );
          return;
        }

        if (lastText.length > 0) {
          finished = true;
          ac.abort();
          debugState.lastResponseLength = lastText.length;
          debugState.lastResponseTail = lastText.slice(-400);
          debugState.lastFullResponse = lastText;
          dispatch("bridge_generation_end", {
            provider: matched.provider,
            model: reqModel,
            fullResponse: lastText,
            requestPayload: parsedBody,
          });
          return;
        }

        if (this.readyState === 4 || reason === "loadend" || reason === "abort") {
          finished = true;
          ac.abort();
          reportError(
            matched.provider,
            "xhr",
            url,
            `XHR ended (${reason}) with empty response (status=${this.status})`
          );
        }
      };

      const signal = ac.signal;
      this.addEventListener("progress", cacheChunk, { signal });
      this.addEventListener(
        "readystatechange",
        () => {
          if (this._sendId !== sendId) return;
          if (this.readyState === 3) cacheChunk();
          if (this.readyState === 4 || (this.readyState === 0 && lastText.length > 0)) {
            notifyFinished("readystatechange");
          }
        },
        { signal }
      );
      this.addEventListener("abort", () => notifyFinished("abort"), { signal });
      this.addEventListener("loadend", () => notifyFinished("loadend"), { signal });
      this.addEventListener(
        "error",
        () => {
          if (this._sendId !== sendId || finished) return;
          finished = true;
          ac.abort();
          reportError(matched.provider, "xhr", url, "XHR network error event");
        },
        { signal }
      );
    }

    origSend.call(this, body);
  };

  // --- 2. Fetch SSE Interception (ChatGPT, DeepSeek, Qwen; buffered until complete) ---
  const origFetch = window.fetch.bind(window);
  window.fetch = async (input: RequestInfo | URL, init?: RequestInit): Promise<Response> => {
    const url =
      typeof input === "string" ? input : input instanceof URL ? input.toString() : input.url;
    const method = (
      init?.method ?? (input instanceof Request ? input.method : "GET")
    ).toUpperCase();

    if (method === "POST" && /\/chat\/completions\/stop(?:\?|$)/i.test(url)) {
      recordDiagnostic("stop_request", { transport: "fetch", phase: "start", method, url });
      try {
        const response = await origFetch(input, init);
        recordDiagnostic("stop_request", {
          transport: "fetch",
          phase: "end",
          method,
          url,
          status: response.status,
          statusText: response.statusText,
        });
        return response;
      } catch (error) {
        recordDiagnostic("stop_request", {
          transport: "fetch",
          phase: "error",
          method,
          url,
          error: String(error),
        });
        throw error;
      }
    }

    const matched = detectNetworkProvider(url, method);
    if (!matched) {
      return origFetch(input, init);
    }

    debugState.provider = matched.provider;
    debugState.transport = "fetch";
    debugState.lastUrl = url;
    debugState.lastError = null;

    if (!ALLOWED_TRANSPORTS[matched.provider].includes("fetch")) {
      reportError(
        matched.provider,
        "fetch",
        url,
        `Unexpected fetch transport (allowed: ${ALLOWED_TRANSPORTS[matched.provider].join(", ")})`
      );
      return origFetch(input, init);
    }

    let requestPayload: unknown = null;
    try {
      if (typeof init?.body === "string") {
        requestPayload = JSON.parse(init.body);
      } else if (input instanceof Request) {
        const cloned = input.clone();
        const text = await cloned.text();
        if (text) requestPayload = JSON.parse(text);
      }
    } catch (e) {
      console.warn(`[Bridge] Failed to parse fetch request body as JSON: ${String(e)}`);
    }

    const reqModel = extractModel(matched.provider, requestPayload, matched.model);
    debugState.lastRequestPayload = requestPayload;

    dispatch("bridge_generation_start", {
      provider: matched.provider,
      model: reqModel,
      payload: requestPayload,
    });

    let res: Response;
    try {
      res = await origFetch(input, init);
    } catch (err) {
      reportError(matched.provider, "fetch", url, `Fetch rejected: ${String(err)}`);
      throw err;
    }

    if (!res.ok || !res.body) {
      reportError(
        matched.provider,
        "fetch",
        url,
        `HTTP ${res.status} ${res.statusText || ""} (body=${res.body ? "present" : "null"})`
      );
      return res;
    }

    const contentType = (res.headers.get("content-type") || "").toLowerCase();
    if (!contentType.includes("text/event-stream")) {
      reportError(
        matched.provider,
        "fetch",
        url,
        `Unexpected content-type "${contentType || "(missing)"}" (expected text/event-stream)`
      );
      return res;
    }

    // Read a clone incrementally; return the ORIGINAL response untouched.
    // ChatGPT aborts its AbortController even after sending [DONE], which rejects .text().
    const spyStream = res.clone().body;
    if (!spyStream) {
      reportError(matched.provider, "fetch", url, "Cloned response had no readable stream");
      return res;
    }

    void (async () => {
      const reader = spyStream.getReader();
      const decoder = new TextDecoder();
      let fullResponse = "";

      const finish = (abortErr?: unknown): void => {
        const tail = decoder.decode();
        if (tail) fullResponse += tail;

        const completedNormally =
          abortErr === undefined ? fullResponse.length > 0 : isSseStreamComplete(fullResponse);

        if (completedNormally) {
          debugState.lastResponseLength = fullResponse.length;
          debugState.lastResponseTail = fullResponse.slice(-400);
          debugState.lastFullResponse = fullResponse;
          dispatch("bridge_generation_end", {
            provider: matched.provider,
            model: reqModel,
            fullResponse,
            requestPayload,
          });
          return;
        }

        const reason =
          abortErr !== undefined
            ? `Stream aborted before completion (${fullResponse.length} chars): ${String(abortErr)}`
            : "Stream ended with empty response";
        reportError(matched.provider, "fetch", url, reason);
      };

      try {
        while (true) {
          const { value, done } = await reader.read();
          if (done) break;
          if (value) {
            const chunk = decoder.decode(value, { stream: true });
            if (chunk) {
              fullResponse += chunk;
              debugState.lastResponseLength = fullResponse.length;
              debugState.lastResponseTail = fullResponse.slice(-400);
              debugState.lastFullResponse = fullResponse;
            }
          }
        }
      } catch (err) {
        finish(err);
        return;
      } finally {
        try {
          reader.releaseLock();
        } catch (e) {
          console.warn(`[Bridge] Failed to release cloned SSE reader lock: ${String(e)}`);
        }
      }
      finish();
    })();

    return res;
  };
})();

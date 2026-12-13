// Runs in page's MAIN world to intercept XHR & fetch streaming RPCs
import type { ProviderId } from "./types";

(() => {
  interface BridgeDebugState {
    provider: ProviderId | null;
    transport: "xhr" | "fetch" | null;
    lastUrl: string;
    lastRequestPayload: unknown;
    lastResponseLength: number;
    lastResponseTail: string;
    lastFullResponse: string;
  }

  interface BridgeWindow extends Window {
    __gemini_bridge_injected?: boolean;
    __bridgeDebug?: BridgeDebugState;
  }

  const win = window as unknown as BridgeWindow;
  if (win.__gemini_bridge_injected) return;
  win.__gemini_bridge_injected = true;

  const debugState: BridgeDebugState = {
    provider: null,
    transport: null,
    lastUrl: "",
    lastRequestPayload: null,
    lastResponseLength: 0,
    lastResponseTail: "",
    lastFullResponse: "",
  };
  win.__bridgeDebug = debugState;

  const dispatch = (name: string, detail?: unknown) => {
    window.dispatchEvent(new CustomEvent(name, { detail }));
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
    // if ((host === "kimi.com" || host.endsWith(".kimi.com")) && /ChatService\/Chat/i.test(url)) {
    //   return { provider: "kimi", model: "kimi" };
    // }
    if (
      (host === "qwen.ai" || host.endsWith(".qwen.ai")) &&
      /\/api\/(?:v2\/)?chat\/completions/i.test(url)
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

  // --- 1. XHR Interception (AI Studio Closure RPC + XHR-based providers) ---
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
    const matched = detectNetworkProvider(url, method);

    if (matched) {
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
      } catch {}

      const reqModel = extractModel(matched.provider, parsedBody, matched.model);
      debugState.provider = matched.provider;
      debugState.transport = "xhr";
      debugState.lastUrl = url;
      debugState.lastRequestPayload = parsedBody;

      dispatch("bridge_generation_start", {
        provider: matched.provider,
        model: reqModel,
        payload: parsedBody,
      });

      const readResponseText = (): string => {
        try {
          return typeof this.responseText === "string" ? this.responseText : "";
        } catch {
          return "";
        }
      };

      const cacheChunk = () => {
        if (finished || this._sendId !== sendId) return;
        const text = readResponseText();
        if (text && text.length > lastText.length) {
          lastText = text;
          debugState.lastResponseLength = lastText.length;
          debugState.lastResponseTail = lastText.slice(-400);
          debugState.lastFullResponse = lastText;
          if (matched.provider !== "aistudio") {
            dispatch("bridge_generation_chunk", {
              provider: matched.provider,
              model: reqModel,
              rawResponse: lastText,
              requestPayload: parsedBody,
            });
          }
        }
      };

      const notifyFinished = () => {
        if (finished || this._sendId !== sendId) return;
        const text = readResponseText();
        if (text && text.length > lastText.length) {
          lastText = text;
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
            notifyFinished();
          }
        },
        { signal }
      );
      this.addEventListener("abort", notifyFinished, { signal });
      this.addEventListener("loadend", notifyFinished, { signal });
      this.addEventListener(
        "error",
        () => {
          if (this._sendId !== sendId) return;
          ac.abort();
          dispatch("bridge_generation_error", { provider: matched.provider });
        },
        { signal }
      );
    }

    origSend.call(this, body);
  };

  // --- 2. Fetch SSE Interception (ChatGPT & DeepSeek) ---
  const origFetch = window.fetch.bind(window);
  window.fetch = async (input: RequestInfo | URL, init?: RequestInit): Promise<Response> => {
    const url =
      typeof input === "string" ? input : input instanceof URL ? input.toString() : input.url;
    const method = (
      init?.method ?? (input instanceof Request ? input.method : "GET")
    ).toUpperCase();

    const matched = detectNetworkProvider(url, method);
    if (!matched) {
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
    } catch {}

    const reqModel = extractModel(matched.provider, requestPayload, matched.model);

    debugState.provider = matched.provider;
    debugState.transport = "fetch";
    debugState.lastUrl = url;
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
      dispatch("bridge_generation_error", { provider: matched.provider, error: String(err) });
      throw err;
    }

    if (!res.ok || !res.body) {
      dispatch("bridge_generation_error", { provider: matched.provider, status: res.status });
      return res;
    }

    // Read a clone; return the ORIGINAL response untouched. Reconstructing a
    // new Response breaks providers (e.g. ChatGPT) whose AbortController is
    // bound to the original response object, throwing AbortError in the spy.
    const spyStream = res.clone().body;
    if (!spyStream) return res;

    void (async () => {
      const reader = spyStream.getReader();
      // const isKimi = false; // provider "kimi" is no longer wired (see registry.ts)
      const decoder = new TextDecoder();
      let fullResponse = "";
      // Kimi base64 helpers — provider no longer wired, kept for reference.
      // const byteChunks: Uint8Array[] = [];
      // const encodeBase64 = (bytes: Uint8Array): string => {
      //   let bin = "";
      //   const CH = 0x8000;
      //   for (let i = 0; i < bytes.length; i += CH) {
      //     bin += String.fromCharCode(...bytes.subarray(i, i + CH));
      //   }
      //   return btoa(bin);
      // };

      // Single exit for both the clean and the aborted stream. The page may
      // abort the request AFTER the answer is fully streamed (e.g. ChatGPT
      // swaps a speculative request); if any bytes arrived, treat them as a
      // normal end instead of discarding the whole reply. Only report an
      // error when the stream aborted AND nothing was salvaged.
      const finish = (abortErr?: unknown): void => {
        // if (!isKimi) {
        //   const tail = decoder.decode();
        //   if (tail) fullResponse += tail;
        // }
        const tail = decoder.decode();
        if (tail) fullResponse += tail;
        if (fullResponse.length > 0 || abortErr === undefined) {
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
        dispatch("bridge_generation_error", {
          provider: matched.provider,
          error: String(abortErr),
        });
      };

      try {
        while (true) {
          const { value, done } = await reader.read();
          if (done) break;
          // Kimi used a base64 byte accumulator; provider is no longer wired.
          // if (isKimi) {
          //   if (value) byteChunks.push(value);
          //   const total = byteChunks.reduce((n, c) => n + c.length, 0);
          //   const merged = new Uint8Array(total);
          //   let off = 0;
          //   for (const c of byteChunks) {
          //     merged.set(c, off);
          //     off += c.length;
          //   }
          //   fullResponse = encodeBase64(merged);
          // } else {
          //   const chunk = decoder.decode(value, { stream: true });
          //   if (chunk) fullResponse += chunk;
          // }
          if (value) {
            const chunk = decoder.decode(value, { stream: true });
            if (chunk) fullResponse += chunk;
          }
          if (fullResponse) {
            debugState.lastResponseLength = fullResponse.length;
            debugState.lastResponseTail = fullResponse.slice(-400);
            debugState.lastFullResponse = fullResponse;
            dispatch("bridge_generation_chunk", {
              provider: matched.provider,
              model: reqModel,
              rawResponse: fullResponse,
              requestPayload,
            });
          }
        }
      } catch (err) {
        // Page aborted the request mid-stream: salvage whatever arrived.
        finish(err);
        return;
      }
      finish();
    })();

    return res;
  };
})();

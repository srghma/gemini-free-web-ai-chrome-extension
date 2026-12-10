import { aiStudioProvider } from "./aistudio";
import { chatGptProvider } from "./chatgpt";
import { deepSeekProvider } from "./deepseek";
import { kimiProvider } from "./kimi";
import { qwenProvider } from "./qwen";
import type { ChatProvider } from "./types";

export function detectProvider(hostname = location.hostname): ChatProvider {
  const host = hostname.toLowerCase();
  if (host === "chatgpt.com" || host.endsWith(".chatgpt.com")) {
    return chatGptProvider;
  }
  if (host === "deepseek.com" || host.endsWith(".deepseek.com")) {
    return deepSeekProvider;
  }
  if (
    host === "kimi.com" ||
    host.endsWith(".kimi.com") ||
    host === "www.kimi.ai" ||
    host.endsWith(".kimi.ai")
  ) {
    return kimiProvider;
  }
  if (host === "qwen.ai" || host.endsWith(".qwen.ai")) {
    return qwenProvider;
  }
  return aiStudioProvider;
}

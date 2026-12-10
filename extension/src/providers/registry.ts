import { aiStudioProvider } from "./aistudio";
import { chatGptProvider } from "./chatgpt";
import { deepSeekProvider } from "./deepseek";
import type { ChatProvider } from "./types";

export function detectProvider(hostname = location.hostname): ChatProvider {
  const host = hostname.toLowerCase();
  if (host === "chatgpt.com" || host.endsWith(".chatgpt.com")) {
    return chatGptProvider;
  }
  if (host === "deepseek.com" || host.endsWith(".deepseek.com")) {
    return deepSeekProvider;
  }
  return aiStudioProvider;
}

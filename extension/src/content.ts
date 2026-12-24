import { registerWsCommands } from "./content/commands";
import { registerGenerationListeners } from "./content/generation";
import { createDomHydrator } from "./content/hydration";
import { createBridgeSession } from "./content/session";
import { detectProvider } from "./providers/registry";
import { AutoScrollManager } from "./ui/autoScroll";
import { StatusBadgeManager } from "./ui/statusBadge";
import { BridgeWebSocket } from "./ws/client";

(() => {
  const provider = detectProvider();
  const tabId = `${provider.id}_${Math.random().toString(36).substring(2, 7)}`;
  const statusBadge = new StatusBadgeManager(provider);
  const autoScroll = new AutoScrollManager(provider);
  const wsClient = new BridgeWebSocket(statusBadge, tabId, provider.id);

  const session = createBridgeSession({
    provider,
    tabId,
    statusBadge,
    wsClient,
  });

  const hydrator = createDomHydrator(session);
  registerGenerationListeners(session, hydrator, autoScroll);
  registerWsCommands(session, hydrator);

  statusBadge.onToggle((enabled) => {
    if (enabled) wsClient.enable();
    else wsClient.disable();
  });

  hydrator.start();
})();

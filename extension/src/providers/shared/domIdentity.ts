const nodeIds = new WeakMap<HTMLElement, string>();

const MESSAGE_ID_ATTRIBUTES = [
  "data-message-id",
  "data-transcript-key",
  "data-dil-source-message-id",
  "data-dil-message-id",
  "data-turn-id",
] as const;

export const domMessageKey = (node: HTMLElement): string | null => {
  for (const attribute of MESSAGE_ID_ATTRIBUTES) {
    const value = node.getAttribute(attribute);
    if (value) return value;
  }
  return null;
};

/**
 * Explicit provider IDs are preferred. The WeakMap fallback is stable while the
 * same DOM node survives; virtualized node remounts need a provider-level key.
 */
export const stableDomMessageId = (node: HTMLElement, prefix: string): string => {
  const key = domMessageKey(node);
  if (key) return `${prefix}_${key}`;

  let id = nodeIds.get(node);
  if (!id) {
    id = `${prefix}_${crypto.randomUUID()}`;
    nodeIds.set(node, id);
  }
  return id;
};

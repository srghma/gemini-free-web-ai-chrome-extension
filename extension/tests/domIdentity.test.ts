import { describe, expect, it } from "bun:test";
import { domMessageKey, stableDomMessageId } from "../src/providers/shared/domIdentity";

const nodeWithAttributes = (attributes: Record<string, string>): HTMLElement =>
  ({
    getAttribute: (name: string) => attributes[name] ?? null,
  }) as HTMLElement;

describe("stable DOM message identity", () => {
  it("reuses a fallback ID for the same node and distinguishes different nodes", () => {
    const first = nodeWithAttributes({});
    const second = nodeWithAttributes({});

    const firstId = stableDomMessageId(first, "ds_dom");

    expect(stableDomMessageId(first, "ds_dom")).toBe(firstId);
    expect(stableDomMessageId(second, "ds_dom")).not.toBe(firstId);
    expect(firstId).toMatch(/^ds_dom_/);
  });

  it("prefers an explicit provider message key", () => {
    const node = nodeWithAttributes({ "data-transcript-key": "message-42" });

    expect(domMessageKey(node)).toBe("message-42");
    expect(stableDomMessageId(node, "ds_dom")).toBe("ds_dom_message-42");
    expect(stableDomMessageId(node, "ds_dom")).toBe("ds_dom_message-42");
  });
});

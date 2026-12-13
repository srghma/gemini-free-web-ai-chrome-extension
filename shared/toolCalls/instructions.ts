import { Option_isSome, Option_none, type Option } from "../../core/types";
import { isRecord, nonEmptyString } from "./jsonScan";
import type { NormalizedToolSpec } from "./types";

export function normalizeToolSpecs(tools: unknown): NormalizedToolSpec[] {
  if (!Array.isArray(tools)) return [];
  const specs: NormalizedToolSpec[] = [];
  for (const tool of tools) {
    if (!isRecord(tool)) continue;
    const fn: Record<string, unknown> = isRecord(tool["function"]) ? tool["function"] : tool;
    const name = nonEmptyString(fn["name"]);
    if (Option_isNone(name)) continue;
    const description = nonEmptyString(fn["description"]);
    specs.push({
      name: name.v,
      description: Option_isSome(description) ? description.v : "",
      parameters: fn["parameters"] ?? { type: "object", properties: {} },
    });
  }
  return specs;
}

function Option_isNone<T>(opt: Option<T>): opt is { readonly t: "none" } {
  return !Option_isSome(opt);
}

function forcedToolName(toolChoice: unknown): Option<string> {
  if (isRecord(toolChoice)) {
    const fn = toolChoice["function"];
    if (isRecord(fn)) {
      const name = nonEmptyString(fn["name"]);
      if (Option_isSome(name)) return name;
    }
  }
  return Option_none;
}

export function buildToolInstructions(tools: unknown, toolChoice?: unknown): string {
  const specs = normalizeToolSpecs(tools);
  if (specs.length === 0) return "";

  const rendered = specs.map((spec) => JSON.stringify(spec)).join("\n");
  const example = specs[0]?.name ?? "tool_name";

  let out =
    "You can call functions (tools). Available tools, given as JSON Schema:\n\n" +
    rendered +
    "\n\nTo call one or more tools, your ENTIRE reply must be a single fenced code block in exactly this format and nothing else:\n\n" +
    "```tool_calls\n" +
    '[{"name": "", "arguments": {}}]\n' +
    "```\n\n" +
    "Hard rules:\n" +
    "- The fenced `tool_calls` block must be the WHOLE reply. Never write any text, plan, explanation, or reasoning before or after it.\n" +
    "- Never describe the action you are about to take — perform it by emitting the block.\n" +
    "- Use the exact tool name and an `arguments` object matching that tool's schema. To call several tools, put multiple objects in the array.\n" +
    "- Never use XML/DSML tags.\n" +
    "- Only if no tool is needed, answer normally in plain text and do NOT emit a tool_calls block.\n\n" +
    `Example — to use the \`${example}\` tool, reply with exactly:\n\n` +
    "```tool_calls\n" +
    `[{"name": "${example}", "arguments": {}}]\n` +
    "```";

  const forced = forcedToolName(toolChoice);
  if (Option_isSome(forced)) {
    out += `\n\nYou MUST call the tool \`${forced.v}\` now. Reply with ONLY the fenced tool_calls block.`;
  } else if (toolChoice === "required") {
    out += "\n\nYou MUST call one of the tools now. Reply with ONLY the fenced tool_calls block.";
  } else if (toolChoice === "none") {
    out += "\n\nDo NOT call any tools; answer in plain text.";
  }

  if (toolChoice !== "none") {
    out +=
      "\n\nREMINDER: if you are about to perform any action, respond with the fenced ```tool_calls block now, as your entire reply — no other text.";
  }
  return out;
}

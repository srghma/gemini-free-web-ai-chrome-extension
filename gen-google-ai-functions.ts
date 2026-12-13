#!/usr/bin/env bun
import * as fs from "node:fs";
import * as path from "node:path";
import { CANONICAL_TOOL_DECLARATIONS } from "./shared/toolCallSchemas";

const outPath = path.resolve(import.meta.dirname, "google-ai-functions.json");
const json = `${JSON.stringify(CANONICAL_TOOL_DECLARATIONS, null, 2)}\n`;
fs.writeFileSync(outPath, json, "utf-8");
console.log(`Wrote ${CANONICAL_TOOL_DECLARATIONS.length} declarations to ${outPath}`);

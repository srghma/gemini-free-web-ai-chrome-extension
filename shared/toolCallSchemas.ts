export interface GeminiParamProperty {
  type: "STRING" | "INTEGER" | "NUMBER" | "BOOLEAN" | "ARRAY" | "OBJECT";
  description: string;
}

export interface GeminiFunctionDeclaration {
  name: string;
  description: string;
  parameters: {
    type: "OBJECT";
    properties: Record<string, GeminiParamProperty>;
    required?: string[];
  };
}

export const CANONICAL_TOOL_DECLARATIONS: readonly GeminiFunctionDeclaration[] = [
  {
    name: "bash",
    description: "Run a bash command in pwd and return stdout/stderr.",
    parameters: {
      type: "OBJECT",
      properties: {
        command: { type: "STRING", description: "Shell command to execute" },
        timeout: { type: "STRING", description: "Optional timeout, e.g. '5m' or '1h'" },
      },
      required: ["command"],
    },
  },
  {
    name: "python",
    description:
      "Run Python code in pwd (os, sys, pathlib.Path, and ailib are pre-imported) and return stdout/stderr.",
    parameters: {
      type: "OBJECT",
      properties: {
        code: { type: "STRING", description: "Python script to execute" },
        timeout: { type: "STRING", description: "Optional timeout, e.g. '5m' or '1h'" },
      },
      required: ["code"],
    },
  },
  {
    name: "node",
    description: "Run JavaScript code with Node.js in pwd and return stdout/stderr.",
    parameters: {
      type: "OBJECT",
      properties: {
        code: { type: "STRING", description: "JavaScript code to execute" },
        timeout: { type: "STRING", description: "Optional timeout, e.g. '5m' or '1h'" },
      },
      required: ["code"],
    },
  },
  {
    name: "bun",
    description: "Run TypeScript or JavaScript code with Bun in pwd and return stdout/stderr.",
    parameters: {
      type: "OBJECT",
      properties: {
        code: { type: "STRING", description: "TypeScript/JavaScript code to execute" },
        timeout: { type: "STRING", description: "Optional timeout, e.g. '5m' or '1h'" },
      },
      required: ["code"],
    },
  },
  {
    name: "write_file",
    description: "Create or overwrite a file at path (relative to pwd or absolute).",
    parameters: {
      type: "OBJECT",
      properties: {
        path: { type: "STRING", description: "Target file path" },
        content: { type: "STRING", description: "Full file content to write" },
      },
      required: ["path", "content"],
    },
  },
  {
    name: "edit_file",
    description: "Replace an exact substring in an existing file.",
    parameters: {
      type: "OBJECT",
      properties: {
        path: { type: "STRING", description: "Target file path" },
        old_string: { type: "STRING", description: "Exact existing text to replace" },
        new_string: { type: "STRING", description: "Replacement text" },
        replace_all: {
          type: "BOOLEAN",
          description: "Replace all occurrences instead of requiring a unique match",
        },
      },
      required: ["path", "old_string", "new_string"],
    },
  },
  {
    name: "read_file",
    description: "Read file contents (optionally sliced by 1-indexed line offset and limit).",
    parameters: {
      type: "OBJECT",
      properties: {
        path: { type: "STRING", description: "File path to read" },
        offset: { type: "INTEGER", description: "1-indexed start line" },
        limit: { type: "INTEGER", description: "Maximum number of lines to read" },
      },
      required: ["path"],
    },
  },
  {
    name: "delete_file",
    description: "Delete a file at path.",
    parameters: {
      type: "OBJECT",
      properties: {
        path: { type: "STRING", description: "File path to delete" },
      },
      required: ["path"],
    },
  },
  {
    name: "list_dir",
    description: "List entries in a directory (defaults to pwd).",
    parameters: {
      type: "OBJECT",
      properties: {
        path: { type: "STRING", description: "Directory path (defaults to '.')" },
      },
    },
  },
  {
    name: "grep",
    description: "Search files for a regex pattern using rg.",
    parameters: {
      type: "OBJECT",
      properties: {
        pattern: { type: "STRING", description: "Regular expression pattern to search for" },
        path: { type: "STRING", description: "File or directory to search (defaults to '.')" },
      },
      required: ["pattern"],
    },
  },
  {
    name: "glob",
    description: "Find files matching a glob pattern.",
    parameters: {
      type: "OBJECT",
      properties: {
        pattern: { type: "STRING", description: "Glob pattern, e.g. '**/*.ts'" },
        path: { type: "STRING", description: "Root directory (defaults to '.')" },
      },
      required: ["pattern"],
    },
  },
  {
    name: "cd",
    description: "Change the persistent working directory for subsequent commands.",
    parameters: {
      type: "OBJECT",
      properties: {
        path: { type: "STRING", description: "Directory path" },
      },
      required: ["path"],
    },
  },
];

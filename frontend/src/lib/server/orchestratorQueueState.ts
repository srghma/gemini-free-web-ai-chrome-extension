import type { CommandBatch } from "./types";

export const executionQueue: CommandBatch[] = [];
export const queueState = { workerRunning: false };
export const idleWaiters: Array<() => void> = [];

1. one time I got

cd backend && lake exe server --port 5173 --static-dir ../frontend/build
[server] starting on http://127.0.0.1:5173 (static=/home/srghma/projects/gemini-free-web-ai/frontend/build, state=/home/srghma/.local/state/gemini-bridge)
serving (concurrent, keep-alive) on http://127.0.0.1:5173/
[State] Failed to send message to UI socket 1: resource vanished (error code: 32, broken pipe)

and on web in chrome

500
Internal Error

in devtools console I see

app.Di0VnW4a.js:2 Error: https://svelte.dev/e/each_key_duplicate
    at CQX-zvY3.js:3:3463
    at CQX-zvY3.js:3:3512
    at gc (CQX-zvY3.js:1:19487)
    at ul (CQX-zvY3.js:1:22933)
    at pa (CQX-zvY3.js:1:13952)
    at io (CQX-zvY3.js:1:14808)
    at ph (CQX-zvY3.js:3:2904)
    at P (2.DxN7rdjk.js:108:3546)
    at CQX-zvY3.js:2:1699
    at gc (CQX-zvY3.js:1:19487)
handleError	@	app.Di0VnW4a.js:2

at this func

```js
    var _ = {
        effect: io( () => {
            var e = ++p === 1
              , c = q(d)
              , g = c.length;
            let _ = !1;
            T && ce(o) === `[!` != (g === 0) && (o = se(),
            O(o),
            E(!1),
            _ = !0);
            for (var v = new Set, y = N, b = _u() || !1, x = 0; x < g; x += 1) {
                T && X(D) === 8 && dd(D) === `]` && (o = D,
                _ = !0,
                E(!1));
                var ee = c[x]
                  , S = r(ee, x)
                  , C = e ? null : s.get(S);
                C ? (C.v && fr(C.v, ee),
                C.i && fr(C.i, x),
                b && y.unskip_effect(C.e)) : (C = gh(s, e ? o : fh(), ee, S, x, i, t, n),
                e || (C.e.f |= l),
                b && y.unskip_new_effect(C.e),
                s.set(S, C)),
                v.add(S)
            }
            if (g === 0 && a && !u && (e ? u = L( () => a(o)) : (u = L( () => a(fh())),
            u.f |= l,
            b && y.unskip_new_effect(u))),
            b && u !== null && (g === 0 ? y.unskip_effect(u) : y.skip_effect(u)),
            g > v.size && function(e, t, n) {
                throw Error(`https://svelte.dev/e/each_key_duplicate`)
            }(``, ``, ``),
```

when interacted with chatgpt

sun 20/12 12:35

though the autoexec continued to work

why did it happen? in logs I didnt find anything by "resource vanished" or "socket". why could it happen? how to show to stderr next time it will happen more info

I think it happens after I click "Show all lines" on tool_calls block

I added

  build: {
    minify: false,
    sourcemap: true,
  },
and dev mode, testing now

the error now is

app.js:16 Error: https://svelte.dev/e/each_key_duplicate
    at each_key_duplicate (errors.js:163:9)
    at each.js:490:5
    at update_reaction (runtime.js:721:46)
    at update_effect (runtime.js:1393:18)
    at #traverse (batch.js:987:6)
    at #process_step (batch.js:715:11)
    at #process (batch.js:624:18)
    at Batch.flush (batch.js:1247:9)
    at Array.<anonymous> (batch.js:1465:13)
    at run_all (utils.js:47:9)
(anonymous)	@	app.js:16

happens in here

export const hooks = {
	handleError: (({ kind, error }) => { if (kind === 'unknown') { console.error(error); } }),

	reroute: (() => {}),
	transport: {}
};

Svelte error: each_key_duplicate
Keyed each block has duplicate key `net_turn_54` at indexes 49 and 54
https://svelte.dev/e/each_key_duplicate
    at +page.svelte:100:14

(anonymous) @ app.js:16

at  						{#each bridge.selectedTab.turns as turn (turn.id)}

				{:else}
					<div class="mx-auto max-w-5xl space-y-2">
						{#each bridge.selectedTab.turns as turn (turn.id)}
							<TurnCard
								tabId={bridge.selectedTab.tabId}
								provider={bridge.selectedTab.provider}
								{turn}
								parsedTurn={bridge.selectedTab.parsedTurns.find((p) => p.turnId === turn.id)}
								autoExecute={bridge.selectedTab.autoExecute}
								runningBlocks={bridge.runningBlocks}
								codeResults={bridge.codeResults}
								onExecuteBlock={(turnId, bId) =>
									bridge.executeBlock(bridge.selectedTab!.tabId, turnId, bId, false)}
								onWriteBlock={(bId, path, code) =>
									bridge.writeBlock(bridge.selectedTab!.tabId, bId, path, code)}
								onExtractMessage={(tId, turnId) => bridge.openExtractModal(tId, turnId)}
								onRunTurnCommands={(tId, turnId, selectedBlocks) =>
									bridge.runTurnCommands(tId, turnId, selectedBlocks)}
								onCancelBlock={(bId) => bridge.cancelTask(undefined, bId)}
								onSendResult={(tId, res) => bridge.sendExecutionResults(tId, [res])}
								onSendBatchResults={(tId, results) => bridge.sendExecutionResults(tId, results)}
								onEditTurn={(tId, turnId, chatContent) => bridge.editTurn(tId, turnId, chatContent)}
							/>
						{/each}


I have changed

Δ extension/src/content.ts
• 195: interface BridgeGenerationErrorDetail {
    text: string,
    status: "streaming" | "completed" = "completed"
  ): ExtractedTurn => ({
    -id: `net_turn_${turnsHistory.length}`,
    +id: `local_ai_${crypto.randomUUID()}`,
    type: "ai_chat",
    status,
    chatContent: text,

but sometimes still same error, please modify other 2 places

extension/src/content.ts|275 col 42-51| turnsHistory.push({ ...t, id: `net_turn_${turnsHistory.length}` });
extension/src/providers/aistudio/networkParser.ts|194 col 14-23| id: `net_turn_${i}`,

so I changed one to id: `from_aistudio_network_parser_${i}`,


2.

ON WEB GENERATED RESPONSE WAS

```
[
  {
    "name": "bash",
    "arguments": {
      "command": "cd /home/srghma/projects/notes/2026-12-04/cslib-alike-libs/logic-projects && echo '===== PAGE 1 =====' && sed -n '1,115p' src/routes/+page.svelte && echo '===== PAGE 2 =====' && sed -n '116,240p' src/routes/+page.svelte && echo '===== LINKS 1 =====' && sed -n '1,100p' src/lib/utils/links.ts && echo '===== LINKS 2 =====' && sed -n '101,220p' src/lib/utils/links.ts",
      "timeout": "2m"
    }
  },
  {
    "name": "bash",
    "arguments": {
      "command": "cd /home/srghma/projects/notes/2026-12-04/cslib-alike-libs/logic-projects && echo '===== ROUTE =====' && cat src/routes/open-local/+server.ts && echo '===== LAYOUT =====' && cat src/routes/+layout.svelte && echo '===== DRAWER =====' && sed -n '1,180p' src/lib/components/LogicDetailDrawer.svelte && echo '===== MATRIX SCRIPT =====' && sed -n '1,190p' src/lib/components/LogicMatrixTable.svelte",
      "timeout": "2m"
    }
  },
  {
    "name": "bash",
    "arguments": {
      "command": "cd /home/srghma/projects/notes/2026-12-04/cslib-alike-libs/logic-projects && echo '===== TREE HEAD INFO =====' && git show HEAD:src/lib/data/projects-with-logics-dirs-and-files-info.json | sed -n '1,100p' && echo '===== TREE DATA STRUCTURE =====' && git show HEAD:src/lib/data/projects-with-logics-dirs-and-files.json | sed -n '1,100p' && echo '===== DOCUMENT 01 FULL =====' && cat docs/01-all-logics.md",
      "timeout": "2m"
    }
  },
  {
    "name": "bash",
    "arguments": {
      "command": "cd /home/srghma/projects/notes/2026-12-04/cslib-alike-libs/logic-projects && echo '===== DOCUMENT 02 FULL =====' && cat docs/02-all-logics-table.md && echo '===== UNITY DIAGRAM =====' && sed -n '1,180p' /home/srghma/projects/lean-melearning-2001.06138-sequent-calculi-for-a-unity-of-logic/RequestProject/Logics/Diagram.lean && echo '===== UNITY GRAMMARS =====' && sed -n '40,105p' /home/srghma/projects/lean-melearning-2001.06138-sequent-calculi-for-a-unity-of-logic/map-of-grammars.typ",
      "timeout": "2m"
    }
  },
  {
    "name": "bash",
    "arguments": {
      "command": "cd /home/srghma/projects/notes/2026-12-04/cslib-alike-libs/logic-projects && echo '===== FILTER AREA =====' && sed -n '1,150p' src/lib/components/LogicMatrixTable.svelte && echo '===== APP FILTERS =====' && sed -n '1,193p' src/routes/+page.svelte && echo '===== PAGE FILTER CHECK =====' && rg -n 'checkbox|Linear only|linear' src/**/*.svelte",
      "timeout": "2m"
    }
  }
]
```

```
[
  {
    "name": "bash",
    "arguments": {
      "command": "cd /home/srghma/projects/notes/2026-12-04/cslib-alike-libs/logic-projects && sed -n '1,220p' src/lib/utils/links.ts && sed -n '1,220p' src/routes/open-local/+server.ts && sed -n '1,220p' src/routes/+page.svelte",
      "timeout": "2m"
    }
  },
  {
    "name": "bash",
    "arguments": {
      "command": "cd /home/srghma/projects/notes/2026-12-04/cslib-alike-libs/logic-projects && sed -n '1,180p' src/lib/components/LogicMatrixTable.svelte && sed -n '1,100p' src/lib/components/LogicDetailDrawer.svelte && sed -n '1,100p' src/lib/components/RepoTreeExplorer.svelte",
      "timeout": "2m"
    }
  },
  {
    "name": "bash",
    "arguments": {
      "command": "cd /home/srghma/projects/notes/2026-12-04/cslib-alike-libs/logic-projects && git show HEAD:src/lib/data/projects-with-logics-dirs-and-files-info.json | sed -n '1,100p' && echo '===== TREE DATA SHAPE =====' && git show HEAD:src/lib/data/projects-with-logics-dirs-and-files.json | sed -n '1,70p' && echo '===== UNITY FORMULAS =====' && sed -n '1,240p' /home/srghma/projects/lean-melearning-2001.06138-sequent-calculi-for-a-unity-of-logic/RequestProject/Logics/Formulas.lean",
      "timeout": "2m"
    }
  },
  {
    "name": "bash",
    "arguments": {
      "command": "cd /home/srghma/projects/notes/2026-12-04/cslib-alike-libs/logic-projects && sed -n '1,190p' docs/01-all-logics.md && echo '===== TABLE =====' && cat docs/02-all-logics-table.md && echo '===== MATRIX FILTER =====' && rg -n -C 3 'checkbox|Linear only|linearOnly|linear' src/lib/components/LogicMatrixTable.svelte src/routes/+page.svelte",
      "timeout": "2m"
    }
  },
  {
    "name": "bash",
    "arguments": {
      "command": "cd /home/srghma/projects/notes/2026-12-04/cslib-alike-libs/logic-projects && git show HEAD:src/lib/data/projects-with-logics-dirs-and-files-info.json > /tmp/logic-info-original.json && git show HEAD:src/lib/data/projects-with-logics-dirs-and-files.json > /tmp/logic-tree-original.json && python - <<'PY'\nimport json\nfor p in ['/tmp/logic-info-original.json','/tmp/logic-tree-original.json']:\n d=json.load(open(p)); print('\\n',p, type(d).__name__, list(d) if isinstance(d,dict) else len(d));\n if isinstance(d,dict):\n  for k,v in d.items(): print(k, type(v).__name__, len(v) if hasattr(v,'__len__') else v)\nPY",
      "timeout": "2m"
    }
  }
]
```

BUT EXTENSION SENT TO SERVER THE

[
  {
    "name": "bash",
    "arguments": {
      "command": "cd /home/srghma/projects/notes/2026-12-04/cslib-alike-libs/logic-projects && echo '===== PAGE 1 =====' && sed -n '1,115p' src/routes/+page.svelte && echo '===== PAGE 2 =====' && sed -n '116,240p' src/routes/+page.svelte && echo '===== LINKS 1 =====' && sed -n '1,100p' src/lib/utils/links.ts && echo '===== LINKS 2 =====' && sed -n '101,220p' src/lib/utils/links.ts",
      "timeout": "2m"
    }
  },
  {
    "name": "bash",
    "arguments": {
      "command": "cd /home/srghma/projects/notes/2026-12-04/cslib-alike-libs/logic-projects && echo '===== ROUTE =====' && cat src/routes/open-local/+server.ts && echo '===== LAYOUT =====' && cat src/routes/+layout.svelte && echo '===== DRAWER =====' && sed -n '1,180p' src/lib/components/LogicDetailDrawer.svelte && echo '===== MATRIX SCRIPT =====' && sed -n '1,190p' src/lib/components/LogicMatrixTable.svelte",
      "timeout": "2m"
    }
  },
  {
    "name": "bash",
    "arguments": {
      "command": "cd /home/srghma/projects/notes/2026-12-04/cslib-alike-libs/logic-projects && echo '===== TREE HEAD INFO =====' && git show HEAD:src/lib/data/projects-with-logics-dirs-and-files-info.json | sed -n '1,100p' && echo '===== TREE DATA STRUCTURE =====' && git show HEAD:src/lib/data/projects-with-logics-dirs-and-files.json | sed -n '1,100p' && echo '===== DOCUMENT 01 FULL =====' && cat docs/01-all-logics.md",
      "timeout": "2m"
    }
  },
  {
    "name": "bash",
    "arguments": {
      "command": "cd /home/srghma/projects/notes/2026-12-04/cslib-alike-libs/logic-projects && echo '===== DOCUMENT 02 FULL =====' && cat docs/02-all-logics-table.md && echo '===== UNITY DIAGRAM =====' && sed -n '1,180p' /home/srghma/projects/lean-melearning-2001.06138-sequent-calculi-for-a-unity-of-logic/RequestProject/Logics/Diagram.lean && echo '===== UNITY GRAMMARS =====' && sed -n '40,105p' /home/srghma/projects/lean-melearning-2001.06138-sequent-calculi-for-a-unity-of-logic/map-of-grammars.typ",
      "timeout": "2m"
    }
  },
  {
    "name": "bash",
    "arguments": {
      "command": "cd /home/srghma/projects/notes/2026-12-04/cslib-alike-libs/logic-projects && echo '===== FILTER AREA =====' && sed -n '1,150p' src/lib/components/LogicMatrixTable.svelte && echo '===== APP FILTERS =====' && sed -n '1,193p' src/routes/+page.svelte && echo '===== PAGE FILTER CHECK =====' && rg -n 'checkbox|Linear only|linear' src/**/*.svelte",
      "timeout": "2m"
    }
  }
][
  {
    "name": "bash",
    "arguments": {
      "command": "cd /home/srghma/projects/notes/2026-12-04/cslib-alike-libs/logic-projects && sed -n '1,220p' src/lib/utils/links.ts && sed -n '1,220p' src/routes/open-local/+server.ts && sed -n '1,220p' src/routes/+page.svelte",
      "timeout": "2m"
    }
  },
  {
    "name": "bash",
    "arguments": {
      "command": "cd /home/srghma/projects/notes/2026-12-04/cslib-alike-libs/logic-projects && sed -n '1,180p' src/lib/components/LogicMatrixTable.svelte && sed -n '1,100p' src/lib/components/LogicDetailDrawer.svelte && sed -n '1,100p' src/lib/components/RepoTreeExplorer.svelte",
      "timeout": "2m"
    }
  },
  {
    "name": "bash",
    "arguments": {
      "command": "cd /home/srghma/projects/notes/2026-12-04/cslib-alike-libs/logic-projects && git show HEAD:src/lib/data/projects-with-logics-dirs-and-files-info.json | sed -n '1,100p' && echo '===== TREE DATA SHAPE =====' && git show HEAD:src/lib/data/projects-with-logics-dirs-and-files.json | sed -n '1,70p' && echo '===== UNITY FORMULAS =====' && sed -n '1,240p' /home/srghma/projects/lean-melearning-2001.06138-sequent-calculi-for-a-unity-of-logic/RequestProject/Logics/Formulas.lean",
      "timeout": "2m"
    }
  },
  {
    "name": "bash",
    "arguments": {
      "command": "cd /home/srghma/projects/notes/2026-12-04/cslib-alike-libs/logic-projects && sed -n '1,190p' docs/01-all-logics.md && echo '===== TABLE =====' && cat docs/02-all-logics-table.md && echo '===== MATRIX FILTER =====' && rg -n -C 3 'checkbox|Linear only|linearOnly|linear' src/lib/components/LogicMatrixTable.svelte src/routes/+page.svelte",
      "timeout": "2m"
    }
  },
  {
    "name": "bash",
    "arguments": {
      "command": "cd /home/srghma/projects/notes/2026-12-04/cslib-alike-libs/logic-projects && git show HEAD:src/lib/data/projects-with-logics-dirs-and-files-info.json > /tmp/logic-info-original.json && git show HEAD:src/lib/data/projects-with-logics-dirs-and-files.json > /tmp/logic-tree-original.json && python - <<'PY'\nimport json\nfor p in ['/tmp/logic-info-original.json','/tmp/logic-tree-original.json']:\n d=json.load(open(p)); print('\\n',p, type(d).__name__, list(d) if isinstance(d,dict) else len(d));\n if isinstance(d,dict):\n  for k,v in d.items(): print(k, type(v).__name__, len(v) if hasattr(v,'__len__') else v)\nPY",
      "timeout": "2m"
    }
  }
]

WHY? To see the dump see /home/srghma/projects/gemini-free-web-ai/.git/chatgpt-debug.json

3. when ai successfully finishes and responds with without any tool_calls etc - server puts autoexec to off. expected - should not touch autoexec

1. there was this problem

on deepseek we should handle the continue button (extension should click on it automatically after waiting 3 seconds (should be globally configurable))

<div class="ds-flex _0a3d93b" style="align-items: center; gap: 10px; flex-wrap: wrap-reverse;"><div class="ds-flex _965abe9 _54866f7" style="align-items: center; gap: 10px;"><div role="button" class="ds-button ds-button--iconLabelTertiary ds-button--icon ds-button--capsule ds-button--xs ds-button--icon-relative-l db183363" tabindex="0"><div class="ds-button__background"></div><div class="ds-button__icon ds-button__icon--last-child"><div class="ds-cross-fade"><span aria-hidden="true" class="_3ec07d9 ea97c74a"></span></div></div></div><div aria-disabled="false" role="button" class="ds-button ds-button--iconLabelTertiary ds-button--icon ds-button--capsule ds-button--xs ds-button--icon-relative-l db183363" tabindex="0"><div class="ds-button__background"></div><div class="ds-button__icon ds-button__icon--last-child"><span aria-hidden="true" class="_3ec07d9 _2d88257"></span></div></div><div role="button" class="ds-button ds-button--iconLabelTertiary ds-button--icon ds-button--capsule ds-button--xs ds-button--icon-relative-l db183363" tabindex="0"><div class="ds-button__background"></div><div class="ds-button__icon ds-button__icon--last-child"><span aria-hidden="true" class="_3ec07d9 e996ff6d"></span></div></div><div role="button" class="ds-button ds-button--iconLabelTertiary ds-button--icon ds-button--capsule ds-button--xs ds-button--icon-relative-l db183363" tabindex="0"><div class="ds-button__background"></div><div class="ds-button__icon ds-button__icon--last-child"><span aria-hidden="true" class="_3ec07d9 _95fcad4"></span></div></div><div role="button" class="ds-button ds-button--iconLabelTertiary ds-button--icon ds-button--capsule ds-button--xs ds-button--icon-relative-l db183363" tabindex="0"><div class="ds-button__background"></div><div class="ds-button__icon ds-button__icon--last-child"><span aria-hidden="true" class="_3ec07d9 _878ccd3"></span></div></div><div aria-label="Consumo de esta ronda" aria-expanded="false" role="button" class="ds-button ds-button--iconLabelTertiary ds-button--icon ds-button--capsule ds-button--xs ds-button--icon-relative-l db183363" tabindex="0"><span aria-hidden="true" class="_2ee987f"></span><div class="ds-button__background"></div><div class="ds-button__icon ds-button__icon--last-child"><span aria-hidden="true" class="_3ec07d9 _6d82c3b"></span></div></div></div><div style="flex: 1 1 0%;"></div><div class="_8e85838"><div role="button" class="ds-button ds-button--outlinedNeutral ds-button--outlined ds-button--capsule ds-button--s ds-button--icon-relative-m ds-button--min-width _6eef0b0" tabindex="0"><div class="ds-button__background"></div><div class="ds-button__border"></div><span class="ds-button__content">Continuar</span></div></div></div>

bc rn error
Error: [Bridge] deepseek parser returned 0 candidates (8252 chars)
{
    "tail": "t_status\ndata: {\"generated_at\":1797550771.267,\"mute\":null,\"quotas\":[]}\n\ndata: {\"p\":\"response/status\",\"o\":\"SET\",\"v\":\"INCOMPLETE\"}\n\nevent: hint\ndata: {\"type\":\"error\",\"content\":\"Servidor no disponible temporalmente.\",\"clear_response\":false,\"finish_reason\":\"generation_err\"}\n\nevent: update_session\ndata: {\"updated_at\":1797550771.272054}\n\nevent: close\ndata: {\"click_behavior\":\"none\",\"auto_resume\":false}\n\n"
}

check the current solution.

2. it is possible that deepseek generated only thinking without any response - in this case extension should send that latest generated thinking

wanna I run some js on already existing chat https://chat.deepseek.com/a/chat/s/ab7ba907-7daf-4dfa-9bfd-647d0813873b (which currently in "only thinking + continue button" state)

3. need to make this test pass

==== FILE: backend/AiResponseParserSpec/Golden/golden/toolcalls-deepseek-realworld/expected ====

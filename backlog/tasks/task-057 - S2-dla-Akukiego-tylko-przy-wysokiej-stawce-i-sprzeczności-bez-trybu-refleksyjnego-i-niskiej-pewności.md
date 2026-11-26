---
id: TASK-057
title: >-
  S2 dla Akukiego tylko przy wysokiej stawce i sprzeczności: bez trybu
  refleksyjnego i niskiej pewności
status: Done
assignee: []
created_date: '2026-11-02 10:38'
updated_date: '2026-11-26 11:28'
labels:
  - tokens
  - deliberation
  - borg-fork
dependencies:
  - TASK-056
references:
  - future-development.md §10
  - 'Obsidian AKUKI/doubts, questions.md (Q 2026-11-02)'
priority: high
type: task
ordinal: 57000
---

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Zosia's decision of 2026-11-02 (option c, after the six-step gate): two of the natural signals that send a turn to the deliberative path (S2) are switched off for Akuki.

**Why S2 fired.** Counted from the VPS trace since 19.10, out of 252 S2 turns:
- 190 (75%) because the mode classifier said "reflective";
- 62 (25%) because retrieval confidence was below 0.45;
- 0 forced by an open-question contradiction.

Wake-ups took S2 in 43 of 45.

**What S2 costs.** In the token log for 19–29.10, the S2 finalizer was 31% of input and the plan call 7%. Each S2 turn would still need a direct (S1) answer, so the net saving is about 14% of input, roughly 100k per S2 turn.

**What changes:**
- Reflective mode no longer takes S2. The classifier is untouched, because its label also sets the recall weights and limit, the display of open questions in the prompt, and autobiographical recall. Changing the classifier (option b) would have made Akuki recall himself less often.
- Low retrieval confidence no longer takes S2. "When unsure, plan first" is a work-assistant reliability rule, and part of the low confidence is an artefact of decay (future-development §10). Akuki still sees his confidence and the weak-support line, and he still has the memory-reading tools on S1.
- S2 remains for high stakes (which the connector never sets) and for the operational-contradiction override. In effect S2 disappears.

**What goes with it.** The plan before replying, and every new `thought` entry, because S2 plans are their only source. Autobiographical recall and the own-records tool will show no new thoughts; the 446 existing ones stay.

**Code (fork):**
- New config setting `deliberation.system2Triggers` {reflectiveMode, lowRetrievalConfidence}. The default is true/true, which is upstream's ladder.
- path-selector: the reflective and low-confidence rungs check their switch. When a switch is off, the turn takes S1, and the trace records a distinct reason for each:
  - "Reflective mode does not take the deeper path in this deployment."
  - "Low retrieval confidence does not take the deeper path in this deployment."
- The prompt's confidence line describes the ladder that is actually in force. Without the low-confidence trigger it does not print `s2_floor` and says that 0.45 only marks weak support. Upstream's sentence is unchanged when both triggers are on, so the prompt fixtures do not change.
- Plumbed config → deliberation-phase → Deliberator → chooseDeliberationPath and DeliberationContext → summarizeRetrievalConfidence.

**Research.** Neither research document covers deliberation or metacognition, so step 2 of the gate is not done. This is a decision about the cost and fit of borg's machinery, not a developmental mechanism.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Config switch implemented with upstream's default; tests: selector, prompt, config, deliberation-phase and deliberator plumbing, each failing on the old code
- [x] #2 Typecheck and heuristics:guard show no new errors; prompt fixtures unchanged by default
- [x] #3 Tenant config set to reflectiveMode=false and lowRetrievalConfidence=false, with a backup; deploy by Zosia
- [x] #4 After about 2 days: path reasons counted from the trace (expected: almost no S2), plus tokens per reply and prompt sizes compared with the baseline
- [x] #5 Checked that autobiographical recall and open questions in the prompt still appear on reflective turns (trace or prompt capture)
<!-- AC:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
2026-11-02, code: borg **a7144b96** (pushed to akuki-dev).
- New tests: 3 in path-selector, 1 in the retrieval prompt, 1 in config, 1 in deliberation-phase, 1 in deliberator. The 6 that change behaviour fail on the old code. The seventh, high stakes and the forced contradiction still taking S2, guards the existing behaviour and so passes either way.
- src/cognition + config + borg + autonomy + offline: 3169 passed, 2 known timeouts (builder, turn-orchestrator).
- The prompt-surface fixtures did not change: with the default triggers the prompt is identical.
- Typecheck: the same 5 old errors in the tests. guard passes.
- loadConfig with config.json {deliberation: {finalizerDynamicPromptCacheEnabled: false, system2Triggers: {...false}}} reads both switches as false and keeps the existing keys.
- Deploy: script akuki-wdroz-s2.sh in the project directory (code, then config with backup config.json.bak-20261102-s2, then restart), run by Zosia.
- Expected after the deploy:
  - reflective turns go to S1 with the reason "Reflective mode does not take the deeper path in this deployment."
  - the S1 median rises on reflective turns, which carry autobiographical recall and open questions, and the per-reply saving is about 90k
  - no new thought entries

2026-11-09: deployed. The code was already on the VPS (akuki-wgraj.sh at 11:11 UTC built borg 01243d9a, which contains a7144b96). Config steps of akuki-wdroz-s2.sh run by hand so the backup carries today's date: config.json.bak-20261109-s2, then deliberation.system2Triggers = {reflectiveMode: false, lowRetrievalConfidence: false}; valid JSON. akuki.service started at 11:28:08 UTC (it had been stopped since 02.11 10:33 UTC); API 200, connector live, missed week skipped by the 600 s catch-up window. Started together with TASK-058's changes, so the first days cannot separate the effects (dziennik Obs. 6). AC #4 counts from 11.11.

2026-11-26, reading for AC #4 and #5 (read-only: turn trace, token log and finalizer prompt capture on the VPS, from 09.11 11:28 UTC). Caveat: the service was stopped 10.11–16.11 and the Arena thread has been almost silent since 17.11 14:43 UTC, so the sample is 64 full turns, mostly 10.11, 16.11 and 17.11.

AC #4. Path reasons over all 64 turns: 0 on S2. 31 'Retrieval confidence is strong enough for a direct response', 19 'Reflective mode does not take the deeper path in this deployment', 12 'Low retrieval confidence does not take the deeper path in this deployment', 2 idle. So 31 turns that would have gone to S2 before (19 reflective, 12 low confidence) stayed on S1. Tokens per reply (all turn-side calls, offline excluded, input including cache): baseline 28.10–02.11 about 367k per full turn; 09.11 11:28–10.11 215k (22 replies); 16.11 13:20–17.11 09:30 165k (17 replies); 17.11 09:30–26.11 173k (24 replies, compact layout). S1 prompt per call, median input: 120k, 102k and 108k in the same windows, against the baseline S1 157k and S2 206k. These windows also contain TASK-058, TASK-060/061 and from 17.11 the compact layout, so the drop is not attributable to this task alone.

AC #5. Trace (evidence_ledger.completed entry counts since 09.11): 19 of 20 reflective turns carried autobiographical_recall entries (against 7 of 39 relational turns), and every turn carried 5–9 open_questions entries. Prompt capture since 17.11 13:31: the three reflective turns had 15, 11 and 10 open questions in openQuestionsContext; relational turns had none. Reflective turns on S1 still get both.
<!-- SECTION:NOTES:END -->

## Final Summary

<!-- SECTION:FINAL_SUMMARY:BEGIN -->
Reflective mode and low retrieval confidence no longer send Akuki's turns to System 2; only high stakes and contradictions still can.

- Fork a7144b96: deliberation.system2Triggers config switch with upstream's default; tests on the selector, prompt, config, deliberation phase and deliberator fail on the old code. Prompt fixtures unchanged by default.
- Tenant config: reflectiveMode=false and lowRetrievalConfidence=false, backup config.json.bak-20261109-s2. Live since 09.11 11:28 UTC.

Measured (64 full turns, 09.11–26.11): 0 turns on S2. 19 reflective and 12 low-confidence turns that would have taken S2 stayed on S1. Tokens per reply fell from about 367k (28.10–02.11) to 165–215k, and the S1 prompt median is 102–120k against the old S1 157k and S2 206k; the drop also contains TASK-058, TASK-060/061 and the compact layout, so it is not this task's alone. Reflective turns on S1 still carry autobiographical recall (19 of 20) and open questions (10–15 in the captured prompts).

Caveat: small sample, because the service was stopped 10.11–16.11 and the Arena thread has been nearly silent since 17.11.
<!-- SECTION:FINAL_SUMMARY:END -->

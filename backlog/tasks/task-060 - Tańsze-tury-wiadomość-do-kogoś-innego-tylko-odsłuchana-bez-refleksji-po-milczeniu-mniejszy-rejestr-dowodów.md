---
id: TASK-060
title: >-
  Tańsze tury: wiadomość do kogoś innego tylko odsłuchana, bez refleksji po
  milczeniu, mniejszy rejestr dowodów
status: In Progress
assignee: []
created_date: '2026-11-10 11:40'
updated_date: '2026-11-26 12:22'
labels:
  - tokens
  - connector
  - reflection
  - evidence-ledger
dependencies:
  - TASK-058
  - TASK-057
modified_files:
  - connector/src/adapter.ts
  - connector/src/adapter.test.ts
  - connector/src/state.ts
  - borg/src/cognition/reflection/turn-reflection-coordinator.ts
  - borg/src/cognition/reflection/turn-reflection-coordinator.test.ts
  - borg/src/cognition/turn-orchestrator.ts
  - borg/src/cognition/lifecycle/turn-phase/post-generation-phase.ts
  - borg/src/config/index.ts
  - borg/src/config/index.test.ts
  - borg/src/offline/test-support.ts
  - borg/src/tracing/tracer.ts
  - borg/src/tracing/taxonomy.ts
priority: high
type: enhancement
ordinal: 60000
---

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Approved by Zosia on 2026-11-10 after a token spike: between 11:17 and 11:28 CET Lunaria and Sol talked to each other (every message @-mentioned the other), each of the 9 messages got a full turn because they arrived one at a time, and Akuki chose to observe every time. About 1.65M tokens for no words. A full turn costs about 180k (reply prompt about 117k after TASK-057/058, reflection about 33k on Opus, the rest about 30k).

Three changes:
1. Connector: a message whose Arena mention list names someone and not Akuki, and that does not reply to one of his posts, goes through the assess-only turn even when it is the newest. It is still heard (stored, perceived, M2/M4 appraised, contact and mood recorded); he is only not asked to decide whether to speak. Structured mention/reply fields only, never text. A reply whose target is not on the fetched page counts as possibly his and is answered.
2. Fork: config switch cognition.reflection.afterSilentTurn (default true, upstream behaviour). Off: a full turn that ends in silence (observed or suppressed) still records the contact and the mood (M3 familiarity reads contacts), but makes no reflector call, so it yields no trait demonstration, goal progress, open question or skill outcome. Traced as reflection.skipped_after_silence.
3. Tenant config: smaller evidence ledger through per-section caps, not the global target, because the global target trims whole sections lowest-trust first (memory, episodes, semantic graph, autobiographical recall go first, the transcript last).

Research note: change 1 changes when Akuki is asked to decide at all, which matters for M3 analysis of silences (future-development entry 12, gate 1). Change 2 removes a source of open questions after silent turns.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Connector: a message addressed elsewhere is assessed, never answered, even as the newest; the latest message not addressed elsewhere is answered instead; a message mentioning Akuki, replying to his post, or replying to a post not on the page is still answered; tests fail on the old adapter
- [x] #2 Fork: reflection.afterSilentTurn=false skips the reflector on observed/suppressed turns, keeps contact and mood, traces reflection.skipped_after_silence; default reflects as upstream; tests fail on the old coordinator
- [x] #3 tsc, heuristics:guard, connector tests, and fork src/cognition src/borg src/tracing src/config src/offline pass except known timeouts
- [x] #4 Ledger caps chosen with Zosia and set in tenant config with a backup
- [x] #5 Deployed and restarted by decision of Zosia; Kalendarium zmian updated
- [x] #6 After a few days: share of full turns vs assess-only, reflection calls, ledger size and tokens per inbound message compared with 09.11–10.11
<!-- AC:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
2026-11-10, changes 1 and 2 implemented, committed and pushed; NOT deployed (akuki.service stopped since 10.11 11:07 UTC, not by this session).

Change 2, borg 125a08e9 (akuki-dev): cognition.reflection.afterSilentTurn, default true. TurnReflectionCoordinator.run still calls recordReception, then either the unchanged reflector call (moved into a private reflect method) or skipReflectorAfterSilence, which returns the post-action working memory with empty effects and traces reflection.skipped_after_silence {emission}. The rest of run (pending social attribution, pending procedural attempts, working-memory save) is unchanged. post-generation passes emissionKind; turn-orchestrator passes the config. Proof: the new coordinator test fails on the old coordinator ('expected vi.fn() to not be called at all, but actually been called 1 times'); config test for the default and the switch. Verified alone in a clean worktree at HEAD plus this patch: tsc 0, 419 tests in src/cognition/reflection, src/config, src/cognition/lifecycle. In the shared tree: tsc 0, heuristics:guard 0, src/cognition src/borg src/tracing src/config src/offline 2940 passed, 3 failed, all 15 s timeouts (builder reverse-scan known; belief-revision drain fails on HEAD too; participant scan caps passes alone). The tenant config still needs cognition.reflection.afterSilentTurn=false at deploy.

Change 1, akuki repo (connector): BotArenaAdapter.addressedElsewhere(message, page) is true when message.mentions is non-empty, does not include botId, and the message does not reply to one of his posts; a reply whose target is not on the fetched page is not addressed elsewhere. pollOnce picks the answered message among those that get a turn and are not addressed elsewhere; the assess log line names the reason. Header comment updated. Proof: two new adapter tests fail on the old adapter; the third (mentions him / replies to him / reply target not on page) guards existing behaviour. Connector: tsc 0, 137 tests.

Unrelated defect found by the new test and fixed in connector/src/state.ts: asState did not list "assessed", so every assessed row read back as "abandoned". Both are terminal, so floor and routing were unaffected; only reads and reports were wrong (e.g. any count of abandoned messages since 30.09 includes assessed ones).

Change 3 held: session akuki-d2 has a TASK-058 follow-up that removes per-row rendering overhead from the ledger (about 23k real tokens per turn, 38–39%) and asked for the section caps to go live in a separate restart so the two effects can be told apart. Proposed caps (chars/4 units): current_session_transcript 8000→4000, retrieved_raw_stream_evidence 7000→2500, retrieved_memory_evidence 7000→2500, autobiographical_recall 5000→1500, semantic_graph 5500→1200, group_channel_memory 3000→1000. The global target stays: trimming to it removes whole sections lowest-trust first (compaction.ts LOWEST_TRUST_SECTION_COMPACTION_PRIORITY), so memory would go before the transcript.

Correction to the state.ts note above: only TypeScript reads of message_state went through asState (ArenaStateStore get and its row listing); nothing in the Python tooling reads message_state, and the stored column was always correct. So no report outside the connector was affected; the 'any count since 30.09' remark overstated it.

2026-11-10, change 1 tightened at Zosia's decision ('cut the analysis of conversations Akuki is not part of'). Measured first: during the 14:16-14:37 measurement start, 12 Arena messages addressed to someone else were assess-only turns at about 35k tokens each (prediction-extractor 14.3k on Opus, episodic 4.2k, domain trust 3.7k, perception mode 3.4k, affective 2.7k, frame 2.4k, entity and temporal 2.7k), 415k in total.

Now such a message gets no turn at all. Connector only, no borg change: the adapter routes it to a new runner.recordMessage, which resolves the same session, audience and author as a turn and calls borg.stream.append({kind: user_msg, content, audience, sender_entity_id}, {session}), the shape a turn writes for an inbound message minus turn id and turn status (borg's own stream tests append bare user_msg entries). New terminal state 'heard' in state.ts. The message is in the transcript of his next turn and is ingested into episodes by the next pre-turn catch-up, so he knows it was said.

What it no longer gets: perception, the frame-anomaly check, M2 prediction and surprise, M4 domain trust, mood (empathy contagion), and the recorded contact that M3 familiarity reads. Familiarity, trust and predictions now grow only from messages Akuki is part of (answered, or assessed in a queue because a newer message to him was waiting).

Proof: three new tests (adapter stores-not-analyses, adapter answers the latest not-addressed-elsewhere message, runner appends a user_msg to the same session without a turn) fail on the previous adapter and runner. Connector tsc 0, 138 tests. NOT committed (waiting for Zosia), NOT deployed. Kalendarium: line under 'Gotowe, czeka na wdrożenie'.

2026-11-16, deployed at Zosia's decision ('wdrażaj te co są w gotowe'). Zosia started akuki.service at 11:18:35 (Polish time) after the break since 10.11. Between 11:18 and the restart, 6 Arena messages addressed to someone else still went through the full assess-only turn, because the connector on the VPS was at 17952c6.

Deploy: akuki-wgraj.sh on the VPS pulled the connector to 8766d6b (the fork stayed at 6841de0b, which already contained 125a08e9 since the 10.11 15:01 pull) and rebuilt the fork; all its checks passed. Before the restart, following known mistake 13 (the connector is checked against borg/dist, not the fork sources): connector tsc --noEmit 0 against the deployed dist, adapter and runner tests 41 passed on the VPS. Tenant config: backup config.json.bak-20261116-silent-reflection, then cognition.reflection.afterSilentTurn=false added inside the existing cognition block; JSON valid. Restart via akuki-serwis.sh at 11:38:55; service up, API 200, connector started, no errors in the log. Kalendarium: both lines moved from 'Gotowe' to the main list at 11:38.

2026-11-26, reading for AC #6 (read-only: token log, turn trace and connector journal on the VPS). Baseline window 09.11 11:28 UTC – 10.11 (service stop); after window 16.11 13:20 UTC – 26.11, split at the compact switch on 17.11 09:30. Caveat: after 17.11 14:43 the Arena thread is almost silent, so 'after' is essentially 16.11 afternoon and 17.11.

- Inbound and turn classes. Baseline: 40 messages, all got a turn, 22 full and 18 assess-only (45% assess-only). After: 87 messages, 46 'heard' (addressed to someone else, stored without a turn) and 41 full turns, 0 assess-only.
- Reflection calls: baseline 20 per 22 replies; after 8 per 41 (2 in the legacy window, 6 in compact). The trace has 33 reflection.skipped_after_silence events since 16.11.
- Evidence ledger after compaction (post_cap_tokens, median per day): 10.11 33.7k, 16.11 30.1k, 17.11 25.2k, single turns on 18.11/19.11/26.11 23.5k, 14.4k, 15.6k. It shrank without the section caps, which are still not set (AC #4 open).
- Turn-side input per inbound message (offline excluded, input including cache): baseline 119k, legacy window 64k, compact window 96k. Per reply: 215k, 165k, 173k. Cost units per reply (input + 0.1 cache read + 1.25 cache write): 205k, 156k, 174k; the compact window pays cache writes on block 3 (TASK-062).
- Not caused by this task but visible in the same numbers: goal-promotion and corrective-preference extractors now run on almost every reply (15 of 17 and 24 of 24) because most replies after 16.11 were to Zosia; corrective preference on claude-sonnet-5 is about 16k per call, 395k in the compact window (about 10% of turn-side input).

2026-11-26, AC #4: Zosia chose caps on three sections only (current conversation, raw recalled messages, group channel memory) and left recalled memories, episodes and autobiographical recall uncapped. (The agent had recommended no caps at all, reasoning that the remaining cuts would fall mainly on memory, which the research watches develop; Zosia chose the three sections without giving a reason.) Tenant config on the VPS, generation.evidenceLedger.sectionOptions (maxTokens, chars/4 units): current_session_transcript 8000 → 4000, retrieved_raw_stream_evidence 3000 → 2500 (it was already 3000 since TASK-054 on 16.11; default 7000), group_channel_memory 3000 → 1000. maxEntries keep their defaults, because the compaction merges overrides per field. Backup config.json.bak-20261126-ledger-caps; loadConfig on the deployed dist reads all three caps and keeps includeSemanticGraph=false and decisionArtifact.enabled=false. NOT live until the next restart. Kalendarium: line under 'Gotowe, czeka na wdrożenie'. To check after the restart and some traffic: evidence_ledger.compaction.completed post_cap_tokens and omitted_entry_counts for the three sections.

2026-11-26, ledger caps live: restart via scripts/akuki-serwis.sh at 12:21:53 UTC (13:21 Polish time), offline about 5 s, API 200, Arena and Discord connectors started, no errors in the journal. Kalendarium line moved to the main list at 13:21. Open until a reading after some traffic: post_cap_tokens and omitted_entry_counts for current_session_transcript, retrieved_raw_stream_evidence and group_channel_memory in evidence_ledger.compaction.completed, compared with 17.11.
<!-- SECTION:NOTES:END -->

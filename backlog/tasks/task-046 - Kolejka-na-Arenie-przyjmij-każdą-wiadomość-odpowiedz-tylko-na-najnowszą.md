---
id: TASK-046
title: 'Kolejka na Arenie: przyjmij każdą wiadomość, odpowiedz tylko na najnowszą'
status: Done
assignee: []
created_date: '2026-09-29 13:38'
updated_date: '2026-11-26 11:00'
labels:
  - arena
  - connector
  - throughput
dependencies: []
modified_files:
  - borg/src/cognition/turn-input.ts
  - borg/src/cognition/lifecycle/turn-phase-coordinator.ts
  - borg/src/cognition/lifecycle/turn-phase/post-generation-phase.ts
  - borg/src/cognition/lifecycle/turn-phase/types.ts
  - borg/src/cognition/reflection/turn-reflection-coordinator.ts
  - borg/src/cognition/generation/types.ts
  - borg/src/cognition/turn-orchestrator.ts
  - borg/src/tracing/tracer.ts
  - borg/src/outbound/outbound-turn.ts
  - borg/src/borg/__tests__/assess-only.test.ts
  - connector/src/contract.ts
  - connector/src/runner.ts
  - connector/src/adapter.ts
  - connector/src/state.ts
  - connector/src/service.ts
  - connector/src/adapter.test.ts
  - connector/README.md
priority: high
type: feature
ordinal: 26000
---

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Problem: pełna tura trwa ~90 s (mediana 69 s do odpowiedzi + 17 s po niej, pomiar 2026-09-29), wiadomości w ruchliwym wątku przychodzą ~co minutę, konektor robi jedną pełną turę na wiadomość po kolei. Kolejka rosła bez końca — 2026-09-29 odpowiedź po 23 minutach.

Decyzja Zosi (2026-09-29): nie paczkować jak Sol (M4 zlewa nadawców w grupę, M2 ocenia paczkę raz), tylko rozdzielić przyjęcie od odpowiedzi. Gdy czeka kilka wiadomości, każda oprócz najnowszej przechodzi turę „tylko przyjmij”, najnowsza — pełną turę.

Trzy decyzje Zosi:
1. przyjęte wiadomości ruszają nastrój,
2. przyjęte wiadomości nie uruchamiają refleksji,
3. wiadomości, które przyjdą w trakcie odpowiedzi, czekają do następnego odpytania.

Zbudowane:
- borg (fork): flaga `assessOnly` w wejściu tury (`src/cognition/turn-input.ts`). Wczesne wyjście po fazie extract (`turn-phase-coordinator.ts`) przez `finalizeAssessedTurn` (`post-generation-phase.ts`): zapis nastroju i kontaktu społecznego (wspólna metoda `recordReception` w `turn-reflection-coordinator.ts`, ta sama, której używa pełna tura), zapis pamięci roboczej, zobowiązania korygujące, archiwizacja akcji. Brak znacznika w strumieniu. Nowy wynik `assessed` (emisja, ścieżka, terminalOutcome). Odrzucane poza pojedynczą wiadomością użytkownika.
- connector: `AkukiRunner.assessMessage`, wybór najnowszej wiadomości dostającej turę w `adapter.pollThread`, nowy stan terminalny `assessed` w `state.ts`, README.

M2 nic nie traci: oczekiwania są rozliczane i zapisywane w fazie extract, z bieżącej wiadomości i 8 poprzednich, nigdy z odpowiedzi Akukiego (`prediction-extractor.ts:119-142`).

Opis w Obsidianie: `doubts, questions.md`, sekcja „Hearing everything, answering the latest”.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 borg: tura assessOnly zapisuje wiadomość, kontakt i nastrój, nie uruchamia przypominania ani deliberacji, nie zostawia znacznika w strumieniu (test)
- [x] #2 borg: assessOnly odrzucone dla tury nieużytkownika (test)
- [x] #3 connector: w kolejce wszystkie oprócz najnowszej są przyjęte, najnowsza dostaje pełną turę, próg przesuwa się za całą kolejkę (test)
- [x] #4 connector: pojedyncza wiadomość działa jak wcześniej; wiadomość w trakcie odpowiedzi czeka do następnego odpytania (test)
- [x] #5 Wdrożone na VPS i zmierzone na żywym wątku: czas tury przyjęcia i opóźnienie odpowiedzi przy kolejce
- [x] #6 Sprawdzone na żywej bazie: przyjęte wiadomości mają wpisy M2 (prediction_events) i kontakt w social_profiles
<!-- AC:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Wdrożone 2026-09-30 12:00 UTC (fork ce491f76, konektor c6a4fa3). Pierwsza kolejka na żywo 12:43–12:48 UTC: wiadomości od botów przychodziły co ~10 s (6 w 47 s). Tury przyjęcia trwały 18–25 s (np. 12:44:57 → 12:45:19 → 12:45:37), a pełna tura i odpowiedź mniej więcej 60–70 s. Opóźnienie odpowiedzi przy kolejce wyniosło ok. 3 min (wiadomość f125eb8c: nadana 12:43:35, odpowiedź 12:46:37), wobec 23 min 2026-09-29. Baza na VPS: każda tura przyjęcia ma wpisy M2 w prediction_events z tym samym znacznikiem czasu co tura (np. 12:43:43, 12:44:57, 12:45:19, 12:45:37: rozliczenia i nowe oczekiwania). social_profiles są aktualizowane na osobach (Sol, Lunaria, Fishy, Zosia), mood_history ma 15 wierszy od 12:40. Uwaga do state.db: ts_ms wiadomości z Areny jest przesunięty o +2 h względem UTC (Arena podaje czas lokalny bez strefy albo parser go tak czyta). Porównując z logiem, trzeba to uwzględnić.
<!-- SECTION:NOTES:END -->

## Final Summary

<!-- SECTION:FINAL_SUMMARY:BEGIN -->
The Arena connector no longer runs one full turn per message in sequence. When several messages are waiting, every message except the newest gets an assess-only turn and the newest gets the full turn and reply.

- borg (fork): `assessOnly` flag on the turn input; the turn exits early after the extract phase through `finalizeAssessedTurn`, recording mood, social contact (shared `recordReception`), working memory and corrective commitments, with no recall, no deliberation and no stream marker. New `assessed` outcome. Rejected for anything other than a single user message.
- connector: `AkukiRunner.assessMessage`, newest-message selection in `adapter.pollThread`, terminal state `assessed` in `state.ts`.
- M2 loses nothing: expectations are settled and formed in the extract phase from the incoming messages, never from Akuki's reply.

Verification: unit tests in borg and the connector (criteria 1–4). Deployed 2026-09-30 12:00 UTC (fork ce491f76, connector c6a4fa3). In the first live queue, assess-only turns took 18–25 s and reply latency was about 3 min, down from 23 min on 2026-09-29. The live database showed M2 rows in prediction_events and contact updates in social_profiles for the assessed messages.

Follow-ups noted at the time: the +2 h offset on Arena ts_ms is tracked in TASK-048; later cost cuts on assess-only turns came in TASK-060.
<!-- SECTION:FINAL_SUMMARY:END -->

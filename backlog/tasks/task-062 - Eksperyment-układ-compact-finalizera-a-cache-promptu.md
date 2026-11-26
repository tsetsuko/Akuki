---
id: TASK-062
title: 'Eksperyment: układ compact finalizera a cache promptu'
status: In Progress
assignee: []
created_date: '2026-11-17 08:54'
updated_date: '2026-11-26 11:01'
labels: []
dependencies:
  - TASK-043
  - TASK-013
references:
  - borg/docs/finalizer-cache-tiers.md
  - borg/src/cognition/deliberation/finalizer.ts
  - borg/src/cognition/deliberation/prompt/finalizer-context.ts
  - borg/scripts/finalizer-cache-report.ts
  - scripts/akuki-compact-zapis.sh
  - scripts/akuki-compact-raport.sh
  - scripts/akuki-compact-przelacz.sh
priority: medium
type: spike
ordinal: 62000
---

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Tomek od kilku miesięcy kieruje zmiany w borgu na lepsze wykorzystanie cache'u promptu, a u Akukiego cache czyta prawie wyłącznie statyczny początek promptu odpowiedzi (TASK-043: cognition-system-2 średnio ~184 tys. tokenów spoza cache'u na wywołanie, system-1 ~129 tys.). Główna część tej pracy Tomka siedzi w układzie promptu finalizera o nazwie compact (commity 913fbdff i ba768267 z 2026-09-06, opis w borg/docs/finalizer-cache-tiers.md). Fork ma ten kod, ale chodzi na układzie legacy, bo legacy jest domyślny (deliberation.finalizerSurfaceVariant), a od 2026-09-29 ma też wyłączony breakpoint dynamiczny (TASK-043).

Czym compact różni się od legacy. Prompt jest dzielony na cztery bloki, każdy z własnym znacznikiem cache: (0) statyczne ramy i trwały kontekst globalny, ttl 1h; (1) trwały kontekst odbiorców, ttl 1h; (2) pamięć stała, która zmienia się rzadko, ttl 5m; (3) wszystko, co zmienia się co turę, ttl 5m. W legacy wszystko poza statycznym początkiem jest w jednym bloku, który zaczyna się od bieżącego czasu, więc nigdy nie trafia. Ustawienie finalizerDynamicPromptCacheEnabled nie działa w compact: compact zawsze ma cztery znaczniki.

Dlaczego to eksperyment, a nie poprawka. Compact zmienia kolejność i postać sekcji promptu odpowiedzi, czyli to, co Akuki czyta przed odpowiedzią. Dodatkowo cięcia promptu z forka były pisane pod renderer legacy (system-prompt.ts): 01243d9a (każde zobowiązanie raz w bloku standing) nie obejmuje compact, bo compact renderuje pamięć stałą własnym kodem (renderCompleteStandingMemoryIndexes w finalizer-context.ts). Sekcje bazowe, w tym M4 (zaufanie per dziedzina w profilu odbiorcy), dowód mechanizmów po d1bf46c8 i M3 (borg_speech_inhibition jako sekcja dodatkowa), compact bierze z tego samego źródła co legacy, ale przenosi je do bloku 3. Rozmiar promptu w compact u Akukiego nie jest więc znany i trzeba go zmierzyć, zanim cokolwiek się przełączy.

Plan w trzech fazach, każda z osobną zgodą Zosi:

Faza 0, tylko pomiar (akuki-compact-zapis.sh). Włącza zapis kontekstów finalizera (finalizerContextCaptureSampleRate=1). Borg wtedy przy każdym wywołaniu finalizera składa prompt w obu układach, do modelu idzie legacy jak dotąd, a oba trafiają do pliku captures/finalizer-contexts.jsonl w katalogu tenanta. Plik zawiera pełne prompty (treść rozmów i pamięci), więc zostaje na VPS-ie obok borg.db. Zbieramy przez 3–7 dni ruchu Areny albo do 30 par wywołań tej samej ścieżki, co nastąpi później. Wyłączenie: akuki-compact-zapis.sh --wylacz.

Faza 1, liczenie offline (akuki-compact-raport.sh). Na zamrożonej kopii pliku, bez wywołań modelu: (a) rozmiar promptu legacy i compact dla tych samych tur, (b) dla każdej pary kolejnych wywołań tej samej ścieżki: odstęp w czasie, wspólny prefiks każdego bloku compact i najgłębszy poziom cache'u, który by trafił (cały prefiks identyczny i wpis jeszcze żywy), (c) borgowy finalizer:cache-report --same-session, który pokazuje po nazwie sekcji, co rozbija prefiks. Na laptop trafiają same liczby i nazwy sekcji.

Faza 2, przełączenie na żywo (akuki-compact-przelacz.sh compact|legacy), tylko jeśli faza 1 pokaże, że compact czyta z cache'u wyraźnie więcej niż legacy i nie wydłuża promptu. Porównanie token-usage.jsonl per miejsce wywołania: okno przed i okno po o podobnej liczbie tur. Odpowiedzi Akukiego mogą zmienić styl, bo zmienia się kolejność promptu, i to jest koszt badawczy: obserwacje z okresu compact trzeba oznaczać w kalendarium. Ocenę jakości odpowiedzi można zrobić osobno przez borgowe finalizer:ab-replay i finalizer:ab-judge na tych samych zapisach, ale to kosztuje tokeny i wymaga osobnej zgody.

Ograniczenia pomiaru z fazy 1, znane z góry: liczy znaki, nie tokeny; nie widzi definicji narzędzi, które stoją przed promptem systemowym i też muszą być identyczne; zakłada, że kolejne wywołania tej samej ścieżki idą na ten sam model. Wynik fazy 1 to więc górna granica trafień, a prawdziwą liczbę daje dopiero faza 2.

Opus 5.0: in-scope, bo to wybór między dwoma istniejącymi układami prezentacji w harnessie i znacznikami cache, a nie nowa maszyneria oceniająca.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Faza 0 zatwierdzona przez Zosię, zapis włączony, linia w kalendarium (tylko pomiar)
- [ ] #2 Zebrane co najmniej 30 par wywołań tej samej ścieżki albo 7 dni ruchu
- [ ] #3 Raport fazy 1: rozmiar promptu legacy vs compact i przewidywany odczyt z cache'u per para, z rozkładem odstępów
- [ ] #4 Wskazane sekcje, które rozbijają poziom slow (2) w compact, jeśli go rozbijają
- [ ] #5 Decyzja Zosi o fazie 2 zapisana z liczbami, na których się opiera
- [ ] #6 Zapis kontekstów wyłączony po pomiarze, a pliki zapisu usunięte albo świadomie zostawione
<!-- AC:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
2026-11-17 10:30 CET — decyzja Zosi: fazy 0 i 1 pominięte, compact włączony od razu na żywo (akuki-compact-przelacz.sh compact, restart 09:30:50 UTC, usługa żywa, API HTTP 200). Config po zmianie: finalizerSurfaceVariant=compact, finalizerDynamicPromptCacheEnabled=false (w compact bez znaczenia), system2Triggers bez zmian. Kopia configu sprzed zmiany: config.json.bak-20261117-0930-wariant na VPS-ie. Jedyny błąd w logu (SessionBusyError, 09:10 UTC) jest sprzed restartu. Plan oceny: przez kilka dni porównać w panelu tokenów (akuki-tokeny.sh) tokeny na wywołanie cognition-system-1 i system-2 oraz cache_read i cache_creation z oknem przed 17.11; jeśli wyjdzie drożej, powrót przez akuki-compact-przelacz.sh legacy. Kryteria 1–4 (faza 0 i 1) nieaktualne przy tej ścieżce.

2026-11-17 13:30 CET — pierwszy odczyt po włączeniu compact (log tokenów pobrany 12:28 UTC). Od restartu tylko jedna rozmowa: 9 wywołań cognition-system-1 (Opus 5) 10:19–10:27 UTC, potem cisza; S2 nie wywołane. Na wywołanie: wejście poza cache'em ~3,2 tys., odczyt 30 060 (od drugiego wywołania, stały), zapis 70–76 tys. (pierwsze 106 tys.). Łączna długość promptu 104–110 tys., mediana z 10–17.11 przed zmianą 106,8 tys. (n=39), czyli prompt NIE urósł. Koszt w jednostkach (wejście + 0,1 odczyt + 1,25 zapis): po zmianie średnio ~103 tys. z pierwszym wywołaniem, ~99 tys. bez niego; przed zmianą mediana 97,8 tys. (zakres 80–138 tys.). Na razie remis w granicach rozrzutu. Wcześniejsze porównanie z samą poranną rozmową („ok. 15% drożej”) było zbyt wąskim oknem. Struktura: trafiają tylko poziomy 0 i 1; poziom 2 (pamięć stała) jest zapisywany od nowa co turę, choć odstępy były 30–110 s, więc coś w nim zmienia się co turę — przyczyna niezmierzona, do ustalenia zapisem kontekstów i finalizer:cache-report. Ekstraktory nadal cache_read 0 i cache_creation 0, także na Opus 5 i Sonnet 5 (prediction-, domain-trust-, corrective-preference-extractor) — przyczyna otwarta.

2026-11-17 13:31 CET — zapis kontekstów finalizera włączony (akuki-compact-zapis.sh, finalizerContextCaptureSampleRate=1, limit pliku 300 MB, restart 12:31:18 UTC, usługa żywa). Cel: ustalić po nazwie sekcji, co zmienia poziom 2 (pamięć stałą) między turami. Raport: akuki-compact-raport.sh po kilku turach w jednej rozmowie. Po ustaleniu wyłączyć: akuki-compact-zapis.sh --wylacz.

2026-11-17 13:50 CET — raport z zapisu kontekstów (data/experiments/compact/20261117-1347-*), trzy odpowiedzi S1 w jednej sesji, porównane z logiem tokenów tych samych wywołań.

Bloki compact (znaki): 0 = 39 787, 1 = 3 777, 2 = 10 973, 3 = 135–140 tys. Bloki 0, 1 i 2 są identyczne bajt w bajt we wszystkich trzech wywołaniach; blok 3 rozchodzi się po 244 bajtach (borg_current_time jest jego drugą sekcją, a dalej zmienia się większość sekcji tury). Największa sekcja bloku 3 to borg_evidence_ledger: 88–93 tys. znaków.

Na żywo: 12:39:25 UTC odczyt 0, zapis 88 692 (pierwsze po restarcie, wpisy 1h z rana już wygasły); 12:46:19 (odstęp 414 s) odczyt 19 380, zapis 67 649 — trafiły poziomy 0–1, poziom 2 wygasł po 5 min; 12:47:20 (odstęp 62 s) odczyt 23 884, zapis 64 257 — trafiły poziomy 0–2. Przewidywanie z raportu (poziom 1, potem poziom 2) zgodne z żywymi licznikami.

KOREKTA wcześniejszej notatki: poziom 2 NIE jest zapisywany od nowa co turę. Wniosek z 13:30 był wyprowadzony z samych liczników zapisu i był błędny: zapis ~64–76 tys. na wywołanie to blok 3, nie blok 2. Hipoteza o zmiennym stanie w poziomie 2 także obalona.

PRAWDZIWA PRZYCZYNA słabego wyniku: znacznik cache na bloku 3. Blok 3 zmienia się przy każdej turze z założenia, a znacznik ma sens tylko wtedy, gdy finalizer woła model drugi raz w tej samej turze (pętla narzędzi, regeneracja). U Akukiego jedno wywołanie cognition-system-1 na turę (9 tur = 9 wywołań rano, 3 = 3 teraz), więc ~64 tys. tokenów na turę idzie po 1,25 zamiast 1,0 i nikt ich nie czyta. Jednostki dla wywołania z 12:47 (wejście + 0,1 odczyt + 1,25 zapis): compact obecnie ~83,9 tys.; compact bez znacznika na bloku 3 ~67,8 tys. (−19%); legacy dla tego samego rozmiaru promptu szacunkowo ~77 tys. (statyczny początek ~13,6 tys. odczytu, reszta po 1,0). Wniosek: compact bije legacy dopiero bez znacznika na bloku 3. W kodzie compact ignoruje finalizerDynamicPromptCacheEnabled, więc usunięcie znacznika wymaga zmiany w forku.

2026-11-26, backlog review: criterion 1 checked; context capture was switched on 2026-11-17 13:31 with a Kalendarium line. Seven days of traffic ended 2026-11-24, so criterion 2 is likely met and the phase 1 report is due. Capture is still on. The scripts akuki-compact-przelacz.sh, akuki-compact-raport.sh and akuki-compact-zapis.sh in the repo root belong to this task and are not committed yet.
<!-- SECTION:NOTES:END -->

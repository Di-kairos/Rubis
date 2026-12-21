# Session 29 Kickoff — Rubis / Rubis Music

## Прочитать при старте
1. `PROGRESS.md` (frontmatter) → 2. `DECISIONS.md` (D-031, D-033, D-034) →
3. `docs/sessions/progress-report-session28.md` → 4. `HANDOFF.md` →
5. `TASKS.md` («Запросы владельца S28», «Albums: три вида», «Album Radio») →
6. `docs/manual-checklist.md` (ЦАП-пункты).

## Состояние

- Код **`4686231`** (`Merge branch 'feat/check-it-yourself'`), сверху docs.
  У владельца 0.11.10 (41).
- Пакеты 331/331, EscapementTests 29/29, `audio-verify` 24/24 (на `ae17c74`,
  PlaybackEngine после него не менялся).
- Не в релизе: DISCSUBTITLE (`05753c0`), клавиши громкости (`ae17c74`), двойной
  клик (`1401e3d`), подписанная лента (`fd56bbd`), Check It Yourself (`4686231`).

## Фокус сессии 29

1. **Релиз 0.11.11** (только MacBook, D-022; экран разблокирован). Порядок по
   D-033: сначала подписать живую ленту
   `Tools/sign-appcast.sh ../rubis-releases/appcast.xml <dmg 0.11.10>` и push,
   потом сборка и публикация; после — живое обновление 0.11.10 → 0.11.11.
2. **Живьём на QX13**: клавиши громкости и Mute при любом активном приложении,
   двойной клик, 9.6, DSD128 с DoP, остальные ЦАП-пункты.
3. Дальше по журналу владельца: Albums — три вида (D-030), Album Radio (D-028).

## Не забыть

- Каждая правка appcast — только через `Tools/sign-appcast.sh`.
- App-тесты: `xcodebuild test -scheme Escapement -destination 'platform=macOS'
  -only-testing:EscapementTests`.
- Граф — `graphify update "$PWD"` после единицы работы с кодом.
- Debug-стенд на копии библиотеки требует закрыть рабочий Rubis (общие
  настройки и очередь).
- Продвижение закрыто (§3.3).

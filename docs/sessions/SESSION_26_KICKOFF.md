# Session 26 Kickoff — Rubis / Rubis Music

## Прочитать при старте
1. `PROGRESS.md` (frontmatter) → 2. `DECISIONS.md` (D-024, D-025) →
3. `docs/sessions/progress-report-session25.md` → 4. `HANDOFF.md` →
5. `docs/manual-checklist.md` (ЦАП-пункты, 6.4).

## Состояние

- Код **`2ad0da5`** (`chore(release): version 0.11.9 (40)`), сверху docs.
  Опубликована и стоит у владельца **0.11.9 (40)** (автообновление подтверждено).
- Пакеты 318/318, EscapementTests 24/24, `audio-verify` 24/24.
  SOAK=8 новым детектором: 0 dropouts, 0 gaps, 0 overflows (чек-лист 1.7 ✅).
- Финальный аудит Codex закрыт (4 круга, последний без замечаний).
- Цель владельца — готовность к публичному запуску. Блокеры: ЦАП-пункты и
  первый запуск на чистом аккаунте. Продвижение закрыто (§3.3) до фразы
  «начинаем продвижение».

## Фокус сессии 26 — по порядку

1. **ЦАП-сессия** с FiiO QX13: DSD128, 1.2–1.6, 9.3/9.4/9.6, 6a.5. Отдельно —
   бейдж bit-perfect после D-025 (24-бит FLAC на QX13 должен гореть).
2. **Первый запуск на чистом аккаунте** macOS (6.4).
3. Живьём на 0.11.9: Untinted после Rescan одним альбомом, пробел сразу после
   запуска.

## Не забыть

- Релиз — только при разблокированном экране: иначе `notarytool` не видит
  профиль `rubis` в связке ключей.
- Релизный DMG — в scratchpad (`RUBIS_RELEASE=1 Tools/make-dmg.sh <dir>`);
  `~/Desktop/RubisMusic-0.11.6.dmg` — неопубликованная сборка форка.
- App-тесты: `xcodebuild test -scheme Escapement -destination 'platform=macOS'
  -only-testing:EscapementTests` (с `-derivedDataPath build/dd` раннер виснет).
- Debug-стенд делит UserDefaults с установленной копией; базу — копией через
  `RUBIS_DB_PATH`.
- Граф — `graphify update "$PWD"` после единицы работы с кодом.

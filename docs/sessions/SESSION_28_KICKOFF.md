# Session 28 Kickoff — Rubis / Rubis Music

## Прочитать при старте
1. `PROGRESS.md` (frontmatter) → 2. `DECISIONS.md` (D-025) →
3. `docs/sessions/progress-report-session27.md` → 4. `HANDOFF.md` →
5. `docs/manual-checklist.md` (ЦАП-пункты).

## Состояние

- Код **`2ad0da5`** (`chore(release): version 0.11.9 (40)`), сверху docs.
  У владельца 0.11.9 (40).
- Пакеты 318/318, EscapementTests 24/24, `audio-verify` 24/24 (S25).
- 6.4 закрыт (S27). Блокер публичного запуска — только ЦАП-пункты.
  Продвижение закрыто (§3.3).

## Фокус сессии 28

1. **ЦАП-сессия** с FiiO QX13 (подключить к Mac): DSD128, 1.2–1.6,
   9.3/9.4/9.6, 6a.5, бейдж bit-perfect на 24-бит FLAC (D-025).
2. Попутно на 0.11.9: Untinted после Rescan одним альбомом, пробел сразу после
   запуска.

## Не забыть

- Релиз — только при разблокированном экране (`notarytool` и связка ключей).
- App-тесты: `xcodebuild test -scheme Escapement -destination 'platform=macOS'
  -only-testing:EscapementTests`.
- Граф — `graphify update "$PWD"` после единицы работы с кодом.

## Экосистема «Ковчег» — проект-хаб `ark-hub`
Модель и решения экосистемы живут в `/Volumes/X10 Pro/projects/ark-hub/` (`docs/ECOSYSTEM.md`, `DECISIONS.md`).
Первая связка — «Ключі» в Offline Kit (ark-hub D-003): ждёт утверждения шаблона Di-kairos, код — после.

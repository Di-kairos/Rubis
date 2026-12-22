# Session 30 Kickoff — Rubis / Rubis Music

## Прочитать при старте
1. `PROGRESS.md` (frontmatter) → 2. `DECISIONS.md` (D-028, D-030, D-031, D-033) →
3. `docs/sessions/progress-report-session29.md` → 4. `HANDOFF.md` →
5. `TASKS.md` («Albums: три вида», «Album Radio») →
6. `docs/manual-checklist.md` (ЦАП-пункты).

## Состояние

- Код **`aff9b84`** (`chore(release): version 0.11.11 (42)`), сверху docs.
  Опубликована 0.11.11 (42), appcast `9e303fb` подписан. Невыпущенного кода нет.
- Пакеты 331/331, EscapementTests 29/29, `audio-verify` 24/24.

## Фокус сессии 30

1. Спросить итог живого обновления 0.11.10 → 0.11.11 у владельца. Не встало —
   разбирать первым (лог Sparkle, подпись ленты).
2. **Albums — три вида** (D-030): дизайн-пакет, §14 глобальных правил
   (ui-ux-pro-max → better-interface), эталон — текущая витрина и `DESIGN.md`.
3. **Album Radio** (D-028).
4. Если подключён QX13 — живые пункты: клавиши громкости и Mute, двойной клик,
   9.6, DSD128 с DoP.

## Не забыть

- Каждая правка appcast — только через `Tools/sign-appcast.sh`; с 0.11.11
  неподписанная лента останавливает обновления.
- Релизы только с MacBook, экран разблокирован.
- App-тесты: `xcodebuild test -scheme Escapement -destination 'platform=macOS'
  -only-testing:EscapementTests`.
- Граф — `graphify update "$PWD"` после единицы работы с кодом.
- Продвижение закрыто (§3.3).

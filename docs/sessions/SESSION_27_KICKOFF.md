# Session 27 Kickoff — Rubis / Rubis Music

## Прочитать при старте
1. `PROGRESS.md` (frontmatter) → 2. `DECISIONS.md` (D-024, D-025) →
3. `docs/sessions/progress-report-session26.md` → 4. `HANDOFF.md` →
5. `docs/manual-checklist.md` (6.4, ЦАП-пункты).

## Состояние

- Код **`2ad0da5`** (`chore(release): version 0.11.9 (40)`), сверху docs.
  У владельца 0.11.9 (40).
- Пакеты 318/318, EscapementTests 24/24, `audio-verify` 24/24 (S25).
- Блокеры публичного запуска: 6.4 и ЦАП-пункты. Продвижение закрыто (§3.3).

## Фокус сессии 27 — по порядку

1. **6.4 — чистый аккаунт.** Владелец создаёт пользователя `rubistest`
   (System Settings → Users & Groups, Standard, или
   `sudo sysadminctl -addUser rubistest -fullName "Rubis Test" -password -`),
   кладёт 2–3 альбома в `/Users/Shared/RubisTest`, входит под ним:
   - a. Safari: https://github.com/Di-kairos/rubis-releases/releases/download/v0.11.9/RubisMusic-0.11.9.dmg
   - b. DMG → Applications;
   - c. запуск двойным кликом: обычный диалог «загружено из интернета… Apple
     проверила» → Open; не «не удаётся проверить разработчика» / «повреждено»;
   - d. первое окно: пустая библиотека, понятный первый шаг, без крашей;
   - e. добавить `/Users/Shared/RubisTest`: скан, альбомы, обложки;
   - f. Play на встроенном выходе, signal path разумный;
   - g. Cmd+Q и снова: Gatekeeper молчит, библиотека на месте;
   - h. Check for Updates…: «up to date» 0.11.9 (40).
   Прислать скриншоты c и d. Закрыть строку 6.4 в чек-листе. Удаление
   пользователя — владелец (`sudo sysadminctl -deleteUser rubistest`).
2. **ЦАП-сессия** с FiiO QX13: DSD128, 1.2–1.6, 9.3/9.4/9.6, 6a.5, бейдж
   bit-perfect после D-025.
3. Живьём на 0.11.9: Untinted после Rescan, пробел сразу после запуска.

## Не забыть

- Релиз — только при разблокированном экране (`notarytool` и связка ключей).
- App-тесты: `xcodebuild test -scheme Escapement -destination 'platform=macOS'
  -only-testing:EscapementTests`.
- Граф — `graphify update "$PWD"` после единицы работы с кодом.

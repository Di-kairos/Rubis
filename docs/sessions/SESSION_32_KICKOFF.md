# Сессия 32 — kickoff

## Состояние

- Код: `907a241` — `fix(transport): a refused track keeps its cover and shows no stale length`.
- Ветка `wip/gapless-arm-after-start` (`fdd8d38`) — правка движка, в `main` не влита.
- Тесты: EscapementCore 81/81, EscapementTests 36/36 (2026-12-29). На ветке:
  PlaybackEngine 80/80, `audio-verify` 24/24.
- Опубликована 0.11.11 (42). Albums в трёх видах и правки сессии 31 — не в релизе.

## Что читать

1. `PROGRESS.md` (frontmatter)
2. `DECISIONS.md` — D-039, D-040
3. `docs/sessions/progress-report-session31.md`
4. `tri-mozga-out/2026-12-29-replay-album-silence/` — три ревью Codex (только X10)
5. `TASKS.md` — «Запросы владельца S31»

## Фокус

1. **Решение владельца: четвёртый проход по правке движка** (D-040). Баг в релизе:
   повторный запуск очереди во время игры → тишина при состоянии «играет», 57/60.
   Открыто после R3: мост событий на пути enqueue → Play; старый `endOfAudio` во
   время `.loading`; кадры прежнего заряда в буфере; старт с остатком короче буфера;
   тест на путь через событие. Пишет Opus, проверяет новый Codex `gpt-6.3-astra`
   xhigh, перед коммитом `audio-verify` и `SOAK`.
2. Аудит D-038: DoP при неподтверждённой частоте (I01), гонка режимов DSD (I02),
   затем C03, I04, U03.
3. Album Radio (D-028); контекстное меню в таблице Albums.

## Риски и запреты

- `audio-verify` — только `Tools/audio-verify/.build/release/audio-verify`.
- Не запускать `Tools/tests/sign-appcast.bats` и не создавать тестовые ключи Sparkle
  (D-036). Смену ключа обновлений не предлагать.
- Следующий релиз 42 → 43: проверить живое обновление до объявления готовым.
- Живые проверки (полка стрелками и Return, ⌘L, тёмная тема, VoiceOver, QX13) — за
  владельцем.

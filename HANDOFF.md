# HANDOFF — Rubis / Rubis Music

Актуальный указатель для «Продолжаем работу».

- Следующая: **32** — kickoff `docs/sessions/SESSION_32_KICKOFF.md`: решение
  владельца о четвёртом проходе по правке движка (D-040), затем аудит D-038
- Сессия **31** (2026-12-29…30, MacBook): три бага с записи экрана владельца.
  Закрыты полка витрины (`622c82e`) и отказ в транспорте (`907a241`), D-039.
  Тишина при повторном запуске очереди: причина найдена (D-040), правка на
  `wip/gapless-arm-after-start` (`fdd8d38`), ревью Codex открыто после трёх
  раундов. EscapementCore 81/81, EscapementTests 36/36. Не в релизе. Отчёт
  `docs/sessions/progress-report-session31.md`
- Следующая: **31** — kickoff `docs/sessions/SESSION_31_KICKOFF.md`: решение
  владельца по аудиту (D-038), первым рекомендован пакет аудиотракта (DoP при
  неподтверждённой частоте, гонка режимов DSD), затем Album Radio (D-028)
- Сессия **30** (2026-12-23…26, MacBook): **Albums в трёх видах** влиты в `main`
  (`ea6e4e0`, D-037), правки `c84d5b6`, `92e9ad1`, `57c9fa8`. Живое обновление
  0.11.10 → 0.11.11 подтверждено. Смена ключа закрыта (D-036). Аудит Codex —
  31 находка (D-038); Antigravity не ответил. MusicLibrary 127/127,
  EscapementTests 36/36. Не в релизе. Отчёт
  `docs/sessions/progress-report-session30.md`
- Следующая: **30** — kickoff `docs/sessions/SESSION_30_KICKOFF.md`: итог живого
  обновления 0.11.10 → 0.11.11, Albums — три вида (D-030), Album Radio (D-028),
  живые пункты на QX13
- Сессия **29** (2026-12-21, MacBook): **опубликована 0.11.11 (42)** из
  `aff9b84`, живая лента подписана (appcast `b282902`, затем `9e303fb`).
  `sign-appcast.sh` починен для X10 (`be5a782`). Живое обновление не проверено.
  Отчёт `docs/sessions/progress-report-session29.md`
- Следующая: **29** — kickoff `docs/sessions/SESSION_29_KICKOFF.md`: релиз
  0.11.11 (сначала подписать живую ленту, D-033), живые проверки на QX13,
  затем Albums — три вида (D-030) и Album Radio (D-028)
- Сессия **28** (2026-12-09…21, MacBook и Mac Mini): **опубликована 0.11.10 (41)**.
  Код `4686231`, пакеты 331/331, EscapementTests 29/29, `audio-verify` 24/24.
  После релиза, не выпущено: DISCSUBTITLE (`05753c0`, D-032), клавиши громкости
  → ЦАП (`ae17c74`, D-031), двойной клик по строке (`1401e3d`), подписанная
  лента (`fd56bbd`, D-033), экран Check It Yourself (`4686231`, D-034). Отчёт
  `docs/sessions/progress-report-session28.md`
- Следующая: **28** — kickoff `docs/sessions/SESSION_28_KICKOFF.md`: ЦАП-сессия
  с FiiO QX13 (DSD128, 1.2–1.6, 9.3/9.4/9.6, 6a.5, бейдж после D-025)
- Сессия **27** (2026-12-04…07, MacBook): кода нет, `2ad0da5`. 6.4 закрыт
  решением владельца (`2dbdb39`) — чистый аккаунт не нужен. Отчёт
  `docs/sessions/progress-report-session27.md`
- Следующая: **27** — kickoff `docs/sessions/SESSION_27_KICKOFF.md`: 6.4 на
  чистом аккаунте (план a–h), ЦАП-сессия, Untinted после Rescan
- Сессия **26** (2026-12-02…03, MacBook): кода нет, `2ad0da5`. Исправлены
  ссылки в `PROGRESS.md` (`e0b7d52`); выдан план 6.4, строка чек-листа
  переписана под нотаризованную сборку. Отчёт
  `docs/sessions/progress-report-session26.md`
- Следующая: **26** — kickoff `docs/sessions/SESSION_26_KICKOFF.md`: ЦАП-сессия
  (DSD128, 1.2–1.6, 9.3/9.4/9.6, 6a.5, бейдж после D-025), первый запуск на
  чистом аккаунте (6.4), Untinted после Rescan
- Сессия **25** (2026-11-28…30, MacBook): **опубликованы 0.11.7 (38), 0.11.8 (39),
  0.11.9 (40)**; автообновление до 0.11.9 подтверждено. Код `2ad0da5`, пакеты
  318/318, EscapementTests 24/24, `audio-verify` 24/24. Поиск: Space и фокус
  (`d76dea9`, `bfc3089`); сборник одной папкой (`dbb8b92`, D-024); финальный
  аудит Codex — 4 круга, всё закрыто (D-025: bit-perfect только если биты
  доходят до ЦАП). SOAK=8 новым детектором: 0 dropouts, 0 gaps (1.7 ✅).
  Релиз только при разблокированном экране. Отчёт
  `docs/sessions/progress-report-session25.md`
- Следующая: **25** — kickoff `docs/sessions/SESSION_25_KICKOFF.md`: живые
  проверки фиксов S24 («not connected», двойной клик на полке и в поиске),
  ночной `SOAK=8`, ЦАП-пункты, первый запуск на чистом аккаунте
- Сессия **24** (2026-11-21…23, MacBook): **опубликованы 0.11.5 (36) и
  0.11.6 (37)**, обе с живым автообновлением. Код `95124f0`, пакеты 295/295,
  EscapementTests 20/20, `audio-verify` 24/24. Gapless repeat-track (`667bf61`,
  D-023, на слух подтверждён), отключённый ЦАП «not connected» в Settings
  (`c68e003`), двойной клик по системному порогу (`52dc620`, живой A/B).
  На Desktop лежит НЕ опубликованный `RubisMusic-0.11.6.dmg` от форк-сессии.
  Отчёт `docs/sessions/progress-report-session24.md`
- Сессия **23** (2026-11-08, MacBook): релиз 0.11.4 (35), DSD256 через DoP на
  FiiO QX13. Закрыта без отчёта — итоги в `PROGRESS.md`
- Следующая: **23** — kickoff `docs/sessions/SESSION_23_KICKOFF.md` (MacBook):
  итог ночного `SOAK=8 audio-verify`, релиз 0.11.4, первый запуск на чистом
  аккаунте — путь к ответу «можно ли запускать в мир»
- Сессия **22** (2026-11-06, Mac Mini): код `23ee944`. Фикс «… is offline»
  после удаления источника (`76860bb`, EscapementTests 16/16); `SOAK=<часы>
  audio-verify` — побитовый счётчик dropout (`23ee944`, 3 мин / 0 dropouts).
  Оценка готовности: скачать можно, объявлять — нет (ЦАП, 8 ч, 6.4, 0.11.4).
  Найдено: repeat-track не gapless. Отчёт `docs/sessions/progress-report-session22.md`
- Следующая: **22** — kickoff `docs/sessions/SESSION_22_KICKOFF.md`: живая
  проверка 0.11.3, баг «… is offline» после удаления источника, потерянные
  файлы в BLUES и Nu Jazz:Funk
- Сессия **21** (2026-11-05/06, MacBook): **опубликована 0.11.3 (34)** — код
  `fa49a30`, тесты 285/285, нотаризация `Accepted`, staple, скачанный образ
  `accepted / Notarized Developer ID`, sha256
  `316e3cb93096521bfeb1ae591fff81060c69bcf443e035339df80524f13af53a`,
  appcast `be2558a` (item 34) сверен по живой ссылке. В бандле лицензии
  (24 пакета / 33 файла) и свежий `audio-verify` (по старому пути лежал бинарь
  от 2026-09-20 — он уехал в 0.11.0–0.11.2).
  https://github.com/Di-kairos/rubis-releases/releases/tag/v0.11.3
  Живьём начата: двойные строки в альбоме оказались тем же альбомом с сервера
  Subsonic `localhost` (offline) — источник раздавал те же папки и удалён
  владельцем. D-022: релизы только с MacBook. Отчёт
  `docs/sessions/progress-report-session21.md`
- Сессия **20** (2026-11-05, Mac Mini): код `fa49a30`. `make-dmg.sh` брал
  устаревший `audio-verify` под Xcode 27 (`e87a38f`); бюджеты §12 — CPU 0.99%,
  Play → сэмпл 61 мс (`bba82ee`); флейк захвата на 192 кГц починен (`fa49a30`),
  `audio-verify` 24/24 на Mac Mini. Отчёт `docs/sessions/progress-report-session20.md`
- Следующая: **21** — kickoff `docs/sessions/SESSION_21_KICKOFF.md`: MacBook —
  релиз 0.11.3, перенос секретов на Mac Mini, затем живая проверка
- Сессия **19** закрыта 2026-11-05 на Mac Mini: код `be72cdf` — **0.11.3 (34)**
  не опубликована (лицензии в бандле, `44938dd`). Релиз с Mac Mini невозможен:
  нет Developer ID, профиля `rubis` и ключа Sparkle EdDSA — переносить с MacBook.
  Отчёт `docs/sessions/progress-report-session19.md`
- Следующая: **20** — kickoff `docs/sessions/SESSION_20_KICKOFF.md`: на MacBook
  релиз 0.11.3 и перенос секретов на Mac Mini, затем живая проверка
- Сессия **19** (2026-11-01, MacBook): **опубликованы 0.11.1 (32) и 0.11.2 (33)**.
  0.11.2 — код `314e759`: имя нового плейлиста спрашивается до создания
  (`f0d0f73`, D-021), мультивыделение в альбоме и плейлисте (`778d1c7`).
  Нотаризация `Accepted`, staple, скачанный образ `accepted / Notarized
  Developer ID`, sha256
  `a163ca784601ef828d82f8cc73e3041535a21d0f2f585337d7b0f6b7b6eaff49`,
  appcast `4e0266f` (item 33). EscapementTests 13/13, пакеты 285/285.
  https://github.com/Di-kairos/rubis-releases/releases/tag/v0.11.2
  Живьём ни 0.11.1, ни 0.11.2 не проверены.
- Сессия **19**, первая половина: **опубликована 0.11.1 (32)** — соглашение
  Apple принято, `notarytool` → `Accepted`, staple, скачанный образ
  `accepted / Notarized Developer ID`, sha256
  `ff935b7e2c27cc66f9467a7a8df33fa818eb00019b7450d66403555a609be5cf`,
  appcast `aa1243b` (item 32) сверен по живой ссылке.
  https://github.com/Di-kairos/rubis-releases/releases/tag/v0.11.1
  Осталось живьём на 0.11.1: обложки после запуска, выделение в Tracks
- Сессия **18** (2026-10-03…05, MacBook): код `f4174ca` — **0.11.1 (32)**
  собрана, **не опубликована**: `notarytool` → HTTP 403, истекло соглашение Apple
  Developer Program (принимает владелец). В ней: обложки из вычищенного кэша
  (`26676b7`, `74bbfba`), выделение мышью в Tracks (`18a5cac`). Debug-стенд на
  MacBook не сканирует — bookmarks привязаны к подписи. Отчёт
  `docs/sessions/progress-report-session18.md`
- Следующая: **19** — kickoff `docs/sessions/SESSION_19_KICKOFF.md`: релиз 0.11.1,
  живая проверка фиксов, баг-лист (имя New Playlist, мультивыделение в альбоме)
- Сессия **17** (2026-09-21, MacBook): `audio-verify` **24/24 bit-perfect** на
  `ef7bc62`; **опубликована 0.11.0 (31)** — нотаризация `Accepted`, staple,
  Gatekeeper на скачанном образе `accepted / Notarized Developer ID`,
  sha256 `de6a6a16e12b647902590e1b4b539e2c7aa3d7a4a79d3e31fd1219764fcfe0ae`,
  appcast `0432d34` сверен по живой ссылке; **§9.11 ретест 0.10.2 → 0.11.0
  пройден** — тихая установка на выходе, обновлённый бандл `accepted /
  Notarized Developer ID`. Осталось живьём: проверка фич S16, остаток §9
  и железо (ЦАП, VoiceOver, 8 часов).
  Лицензия Xcode 27 на MacBook принята:
  `sudo DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -license accept`.
  Отчёт `docs/sessions/progress-report-session17.md`
- Сессия **16** (2026-09-17, Mac Mini): код `ef7bc62` — версия
  **0.11.0 (31)** поднята, не опубликована (нет Developer ID/EdDSA/notary);
  UX-решения делегированы Claude (D-020): Add to Playlist, режимы между
  запусками, Cancel/Retry, стрелки на полке; пакеты 284, app 5/5. Отчёт
  `docs/sessions/progress-report-session16.md`

### Релиз 0.11.0 — опубликован 2026-09-21

https://github.com/Di-kairos/rubis-releases/releases/tag/v0.11.0

Заметки релиза (тон — владелец):
- A file that moved is recognised by its content, not by size and date alone:
  two different files can no longer swap identities. The first scan after the
  update reads a few small pieces of every file once.
- DSD goes out as PCM until you tick “This DAC decodes DoP” for your DAC in
  Settings → Audio.
- Playback transport, gapless and CUE seeking were hardened after an external
  audit; playlists survive deduplication, CUE rebuilds and server syncs.
- Secondary text is easier to read; playlist edits can be undone.
- A source folder that can no longer be read shows one line in the sidebar
  instead of failing silently.
- Add to Playlist in every track’s context menu, including a new playlist.
- Shuffle and repeat are remembered between launches, and the queue comes
  back in the same order.
- While a track downloads from your server, Play becomes Cancel; after a
  failure it becomes Retry.
- Arrow keys browse the album shelf when it has focus.

- Сессия **15** (2026-09-16, Mac Mini: **F03 закрыт** —
  `track.content_hash`, миграция v4, D-019, код `33e5b75`; Xcode 27 —
  `import Combine`, сборка без сертификата; живые проверки 9.7 и 9.10 ✅ на
  Debug-стенде `build/run-live-check.sh`) — отчёт
  `docs/sessions/progress-report-session15.md`
- Сессия **14** (2026-09-14, Mac Mini: без кода; живое
  автообновление Sparkle 0.10.0 → 0.10.2 подтверждено, тихий режим
  `SUAutomaticallyUpdate = 1` ставит на Cmd+Q без диалога) — отчёт
  `docs/sessions/progress-report-session14.md`
- Сессия **13** (2026-09-12…14: ответ на внешний аудит плеера — 33
  пункта, три раунда перепроверки; `phase/10-audit` **слита в main** `765bef9`
  по команде владельца) — отчёт `docs/sessions/progress-report-session13.md`,
  итог для аудитора `AUDIT_RESPONSE_2026-09-12.md` §1–§8
- `main` код `33e5b75` — все пункты аудита §14 закрыты (F03 — §9 ответа).
  Пакеты **277/277**, `EscapementTests` **2/2**, Debug без warnings (Xcode 27).
  Решения — D-014…D-019
- **Поведение изменилось для владельца:** DSD идёт через PCM, пока для его
  ЦАПа не стоит галка «This DAC decodes DoP» (Settings → Audio, D-014)
- Прежняя сессия **12** (2026-08-12: CUE влит и вылечен по битам, релиз
  0.10.0) — отчёт `docs/sessions/progress-report-session12.md`
- **CUE закрыт по коду и по битам**: ветка слита (`33ab227`), границы дорожек
  сверены с полным декодом (`CueDecodeTests`). Прошлое «0/24» у `audio-verify`
  было отсутствием TCC на захват, не регрессом — смотреть строку
  `mic permission status` (нужно 3). Осталось живое: тестовый рип уже лежит в
  `~/Music/CUE test - Shelly Manne 2-3-4/`, слушать границы
- **Опубликована Rubis Music 0.10.0** (build 28): CUE с точными границами, MIT,
  `audio-verify` в бандле, подписанный отчёт, адаптивная вёрстка, лого. SHA256
  скачанного файла сверён (`34198fa7…`), appcast запушен и проверен по живому
  URL. Невыпущенного в `main` не осталось
- **Репозиторий кода публичный**: https://github.com/Di-kairos/Rubis, лицензия MIT

## Стенд Navidrome (для работы над фазой 6)

- `brew install navidrome` — путь из документации (`/opt` + launchd + sudo)
  не нужен
- конфиг `~/.navidrome-test/navidrome.toml`: `MusicFolder` — папка с музыкой,
  `DataFolder` — `~/.navidrome-test/data`, `Port = 4533`
- запуск: `navidrome --configfile ~/.navidrome-test/navidrome.toml`
- админ создаётся в веб-морде `localhost:4533` (в S10 — `rubis` / `rubis-test`)
- в плеере: Settings → Server → адрес `http://localhost:4533` → Test connection
  → Save → Sync

## Релиз: где можно, где нельзя

- Релиз одной командой `./Tools/make-dmg.sh` — но **только на машине, где в
  связке лежит приватный ключ** `Developer ID Application: Daniel Diamant
  (TA24A89R8H)` и профиль нотаризации `rubis`. На машине сессии 10 (Mac Mini)
  оба на месте — релиз выпускается отсюда целиком. Где ключа нет, сборка идёт
  ad-hoc (`CODE_SIGN_IDENTITY="-" CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM=""`)
- Проверка наличия ключа (команды владельцу — `security` у Claude режется):
  `security find-identity -v -p codesigning`,
  `xcrun notarytool history --keychain-profile rubis`
- **Перенос ключа на вторую машину**: Keychain Access → сертификат Developer ID
  Application → Export → `.p12` с паролем → на второй машине двойной клик.
  Профиль нотаризации завести заново:
  `xcrun notarytool store-credentials rubis --key <AuthKey_XXX.p8> --key-id <KEY_ID> --issuer <ISSUER_ID>`
- Порядок публикации: ассет → сверка SHA256 скачанного файла → правка appcast →
  `Tools/sign-appcast.sh ../rubis-releases/appcast.xml <dmg>` (D-033; без подписи
  обновления у всех встанут) → push appcast. `gh release create` режется предохранителем через раз — пробовать
  самому, доводить до конца без владельца

## Ждёт решения владельца

1. **Живая проверка CUE** — рип собран, ушей владельца ждёт (см. kickoff 13)
2. **Перемотка иглой** промахивается до блока FLAC (D-013, дополнение): чинить
   значит подменять seek у `AudioPlayer` — браться только по команде
3. **Личные детали в манифесте** — биографию Claude не выдумывает
4. **Mac App Store (D-009)** — по команде, два гейта
5. Публичная база ЦАПов (вторая половина B) — против SPEC §1.2

Закрыто в сессии 12: CUE целиком (D-013 + фикс границ), релиз 0.10.0, манифест
на двух языках наверху README, тёмные скриншоты, скролл 120 fps на 120 Гц.

## Знать до того, как копать

- **`swift test` без Xcode-тулчейна не идёт**: гонять с
  `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`
- **Новые файлы App-таргета**: не править `project.pbxproj` руками —
  `xcodegen generate` по `project.yml` (стоит через brew). Всё, что раньше
  дописывалось в Info.plist руками, должно быть в `project.yml`, иначе
  регенерация это стирает (в S10 так чуть не потерялся
  `SUScheduledCheckInterval`)
- **Снимки окна харнессом** (DEBUG): `RUBIS_WINDOW_SIZE=1000x640`,
  `RUBIS_FAKE_QUEUE=1`, `RUBIS_START_SECTION="Now Playing"`,
  `RUBIS_HARNESS_DELAY=10`, `RUBIS_HARNESS_EXIT=1`. Ad-hoc сборка не резолвит
  security-scoped bookmark подписанного релиза — без `RUBIS_FAKE_QUEUE` очередь
  пустая. Панели `List` и плавающий сайдбар в снимок не попадают — артефакт
  `cacheDisplay`, не баг
- **Тихое восстановление очереди оставляет `playbackState` в `idle`** — экраны
  подписываются на `env.queueRevision`, а не на id играющего трека (S09, баг
  «Queue is empty до первого Play»)
- **Журнал соединений и история прослушиваний — файлы**, не таблицы
  (`Application Support/Escapement/network-ledger.json`,
  `listening-history.json`): схема БД заморожена после фазы 2
- **Keychain**: у владельца диалог пароля всплывает, пока не нажат `Always
  Allow` (записи созданы старыми подписями). Data-protection keychain проверен
  опытом и недоступен вне App Store — к этой идее не возвращаться
- **SwiftUI-высоты**: два гибких скролла в одном стеке SwiftUI делит
  непредсказуемо — размеры задаются числом через GeometryReader. В S09 та же
  болезнь нашлась ещё в трёх местах (Now Playing, Albums, Tracks)
- **Wikipedia**: только `search/page` (полнотекстовый); `search/title` молчит
  на большинстве альбомов
- **Заметки**: Wikipedia первой, писатель (Claude/DeepSeek) — для того, чего в
  ней нет. Обратный порядок стоит десятков секунд на альбом
- **Subsonic**: старый сервер без `samplingRate` оставляет частоту нулём —
  не выдумывать 44100, на честности этого числа стоит SPEC §4
- **Треки с сервера** играют файлами: `StreamCache` качает целиком, имя файла —
  отпечаток `remote_id`, поэтому очередь собирается до приезда байтов. Склейку
  gapless приходится собирать повторно (`Player.rearmGapless`) — в момент старта
  трека следующий ещё качается
- **Молчащий сервер** метит свои треки флагом `unavailable` — тем же, что и
  пропавшие файлы. Отдельного оформления офлайна нет и не нужно
- **Sparkle** отдаёт «обновлений нет» ошибкой: в журнале соединений это успех,
  а не провал (вылечено в S10)
- **CUE-сегменты не начинаются сами**: `SFBFLACDecoder` после seek теряет блок
  с целевым сэмплом, поэтому `CueRegion.decoder(url:)` целится на блок раньше и
  доедает разницу (D-013, дополнение). Ломается модель — падает `CueDecodeTests`
- **CUE**: строка на дорожку в общем файле (`cue_start`/`cue_end`, схема v3).
  Сканер группирует известные строки по пути; файл, у которого число строк не
  сходится с листом, перечитывается даже при неизменных size/mtime — иначе
  подложенный позже лист не разрежет файл никогда. Сегменты не участвуют в
  распознавании переезда: подпись size+mtime у них общая
- **Новый файл в пакете не виден соседним пакетам**, пока у них не сброшен план
  сборки: `rm -f Packages/<pkg>/.build/build.db`. Симптом — «cannot find X in
  scope» при том, что файл на месте
- Acceptance фазы 7 = прогон `docs/manual-checklist.md` на железе: внешний ЦАП,
  gapless, 8 часов без dropout, VoiceOver, обе a11y-настройки. Acceptance фазы 6
  закрыт весь, кроме bit-perfect с сервера на внешнем ЦАПе (§6a.5)

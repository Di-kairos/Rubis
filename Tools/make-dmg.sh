#!/bin/zsh
# Собирает установочный DMG: Release-сборка + симлинк /Applications.
# Использование: Tools/make-dmg.sh [output-dir]  (по умолчанию ~/Desktop)
#
# Два режима. Локальный (по умолчанию) — образ для себя: без Developer ID,
# нотаризации и подписи appcast обходится и говорит об этом. Релизный
# (RUBIS_RELEASE=1) — то, что уходит слушателям: каждый обязательный этап
# либо проходит, либо роняет сборку ненулевым кодом; тихого «почти релиза»
# не бывает. RUBIS_SKIP_NOTARIZE=1 пропускает нотаризацию только в локальном.
set -euo pipefail

release="${RUBIS_RELEASE:-}"
fail_release() {
    echo "RELEASE BLOCKED: $1" >&2
    exit 1
}
if [[ -n "$release" && -n "${RUBIS_SKIP_NOTARIZE:-}" ]]; then
    fail_release "RUBIS_SKIP_NOTARIZE is not allowed in release mode"
fi

repo="$(cd "$(dirname "$0")/.." && pwd)"
out_dir="${1:-$HOME/Desktop}"
derived="$(mktemp -d)/derived"
stage="$(mktemp -d)/RubisMusic"

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

if [[ -n "$release" ]]; then
    # Релиз собирается только из зелёного дерева: тесты всех пакетов до сборки.
    echo "==> Tests (release mode)"
    "$repo/Tools/test.sh" || fail_release "package tests failed"
else
    echo "==> LOCAL BUILD — not a release (set RUBIS_RELEASE=1 for the strict path)"
fi

echo "==> Release build"
xcodebuild -project "$repo/Escapement.xcodeproj" -scheme Escapement \
    -configuration Release -derivedDataPath "$derived" build | tail -1

app="$derived/Build/Products/Release/Rubis Music.app"
version=$(defaults read "$app/Contents/Info" CFBundleShortVersionString)
dmg="$out_dir/RubisMusic-$version.dmg"

# Идентичность нужна раньше подписи образа: ею же подписывается вложенный
# audio-verify и перезапечатывается бандл. Без Developer ID (сборка ad-hoc)
# подписываем прочерком — локально этого достаточно, нотаризация всё равно
# не пойдёт.
# Именно та идентичность, которой подписывал Xcode (DEVELOPMENT_TEAM в
# Config/Escapement.xcconfig): чужой Developer ID в связке дал бы приложение и
# фреймворки с разными Team ID — codesign промолчит, а dyld откажется грузить.
team="TA24A89R8H"
identity=$(security find-identity -v -p codesigning \
    | awk -F'"' -v team="($team)" '/Developer ID Application/ && index($2, team) {print $2; exit}')
identity="${identity:--}"
if [[ -n "$release" && "$identity" == "-" ]]; then
    fail_release "no Developer ID Application identity for team $team in the keychain"
fi
# Ad-hoc не умеет защищённый штамп времени: с ним codesign просто откажет.
if [[ "$identity" == "-" ]]; then stamp=(); else stamp=(--timestamp); fi

# audio-verify едет внутри бандла (D-011): доказательство bit-perfect должно
# быть у того, кто слушает, а не только у того, кто собирает. Отдельным файлом
# в образе он потянул бы за собой копию всех десяти фреймворков-декодеров —
# внутри бандла он берёт те же, что и приложение.
echo "==> audio-verify"
# Архитектура — как у приложения (ARCHS = arm64): на Intel-хосте SwiftPM собрал
# бы x86_64, и бинарь не подхватил бы arm64-фреймворки из бандла.
swift build -c release --arch arm64 --package-path "$repo/Tools/audio-verify" | tail -1
# Путь спрашиваем у SwiftPM: Xcode 27 перенёс продукты в .build/out/Products,
# а по старому пути лежал устаревший бинарь — cp молча брал его.
helper="$(swift build -c release --arch arm64 --package-path "$repo/Tools/audio-verify" --show-bin-path)/audio-verify"
cp "$helper" "$app/Contents/MacOS/audio-verify"
install_name_tool -add_rpath "@executable_path/../Frameworks" "$app/Contents/MacOS/audio-verify"
codesign --force --sign "$identity" --options runtime "${stamp[@]}" \
    --entitlements "$repo/Tools/audio-verify/audio-verify.entitlements" \
    "$app/Contents/MacOS/audio-verify"
# Тексты лицензий едут внутри бандла: LGPL требует копию лицензии рядом с
# распространяемой работой, а в скачанном DMG нет ни SPM-чекаута, ни апстрима —
# ссылка на них лицензию не заменяет. Собираем из чекаутов, пока они под рукой.
echo "==> Licenses"
licenses="$app/Contents/Resources/Licenses"
rm -rf "$licenses"
mkdir -p "$licenses"
while IFS= read -r file; do
    pkg="$(basename "$(dirname "$file")")"
    mkdir -p "$licenses/$pkg"
    cp -R "$file" "$licenses/$pkg/"
done < <(find "$derived/SourcePackages/checkouts" -maxdepth 2 \
    \( -iname "licen[cs]e*" -o -iname "copying*" \) 2>/dev/null)
count=$(find "$licenses" -type f | wc -l | tr -d ' ')
echo "licenses bundled: $count files"
# Пустая папка значит, что чекауты переехали и бандл снова уходит без лицензий.
if [[ "$count" -eq 0 ]]; then
    if [[ -n "$release" ]]; then
        fail_release "no third-party licence texts found in $derived/SourcePackages/checkouts"
    fi
    echo "warning: no licence texts bundled (local image)" >&2
fi

# Вложенный бинарь ломает печать бандла — запечатываем заново поверх него.
# Без --deep: вложенные подписи (Sparkle, фреймворки) уже поставлены Xcode
# изнутри наружу, и --deep раскатал бы по ним чужие entitlements.
codesign --force --sign "$identity" --options runtime "${stamp[@]}" \
    --entitlements "$repo/App/Escapement.entitlements" "$app"
codesign --verify --deep --strict "$app"
# Смоук-проверка: под hardened runtime библиотечная валидация пускает
# фреймворки только с тем же Team ID, что у процесса. Пусть образ ломается
# здесь, а не у слушателя после нотаризации. Код 2 — штатный ответ утилиты
# «фикстур нет»; до него она успевает загрузить все десять фреймворков.
smoke=$("$app/Contents/MacOS/audio-verify" /nonexistent-fixtures 2>&1) && smoke_status=0 ||
    smoke_status=$?
if [[ $smoke_status -ne 2 || "$smoke" != *"No fixtures"* ]]; then
    echo "$smoke" >&2
    echo "audio-verify does not start inside the bundle — check framework Team IDs" >&2
    exit 1
fi

echo "==> Staging"
mkdir -p "$stage"
cp -R "$app" "$stage/"
ln -s /Applications "$stage/Applications"

echo "==> DMG"
rm -f "$dmg"
hdiutil create -volname "Rubis Music $version" -srcfolder "$stage" \
    -fs HFS+ -format UDZO -quiet "$dmg"

echo "==> Verify"
hdiutil verify -quiet "$dmg" && echo "DMG OK: $dmg"

# Подписываем сам образ той же идентичностью — иначе Gatekeeper оценивает его
# как «no usable signature» (приложение внутри при этом заверено). Подпись
# ставится ДО отправки: нотаризация заверяет уже подписанный образ.
if [[ "$identity" != "-" ]]; then
    codesign --force --sign "$identity" --timestamp "$dmg"
fi

# Нотаризация: Apple заверяет пакет, Gatekeeper открывает его на чужой машине
# двойным кликом (без right-click → Open). Профиль ключницы создаётся один раз:
#   xcrun notarytool store-credentials rubis --apple-id <id> --team-id <team> --password <app-specific>
# Профиля нет — выходим с готовым, но не заверенным DMG (RUBIS_SKIP_NOTARIZE=1
# пропускает шаг осознанно).
if [[ -n "${RUBIS_SKIP_NOTARIZE:-}" ]]; then
    echo "==> Notarization skipped (RUBIS_SKIP_NOTARIZE) — local image only"
    exit 0
fi
if ! xcrun notarytool history --keychain-profile rubis >/dev/null 2>&1; then
    if [[ -n "$release" ]]; then
        fail_release "no 'rubis' notary profile in the keychain"
    fi
    echo "==> No 'rubis' notary profile — DMG is signed but NOT notarized (local image only)"
    exit 0
fi

echo "==> Notarize (submitting to Apple, takes a few minutes)"
xcrun notarytool submit "$dmg" --keychain-profile rubis --wait

echo "==> Staple"
xcrun stapler staple "$dmg"
# Финальная проверка глазами Gatekeeper: так пакет увидит чужой Mac.
# В релизе отказ Gatekeeper — отказ релиза: образ, который чужой Mac не откроет
# двойным кликом, публиковать нельзя. Локально — только предупреждение.
if ! spctl --assess --type open --context context:primary-signature -v "$dmg"; then
    if [[ -n "$release" ]]; then
        fail_release "Gatekeeper rejected the notarized DMG"
    fi
    echo "warning: Gatekeeper rejected the DMG (local image)" >&2
fi

# Подпись обновления для Sparkle. Утилита приезжает из SPM вместе с пакетом,
# приватный ключ EdDSA лежит в связке ключей машины — ни внешний диск, ни
# файлы репозитория для этого не нужны (клон с GitHub выпускает релиз сам).
echo "==> Appcast enclosure"
sign_update="$derived/SourcePackages/artifacts/sparkle/Sparkle/bin/sign_update"
# Аккаунт ключа — явно: после смены ключа (D-035) умолчание подписало бы старым.
sparkle_account="${RUBIS_SPARKLE_ACCOUNT:-ed25519}"
if [[ -x "$sign_update" ]]; then
    echo "Sparkle key account: $sparkle_account"
    "$sign_update" --account "$sparkle_account" "$dmg" || fail_release "sign_update failed — appcast signature missing"
    echo "sha256: $(shasum -a 256 "$dmg" | cut -d' ' -f1)"
elif [[ -n "$release" ]]; then
    fail_release "sign_update not found in SPM artifacts — appcast cannot be signed"
else
    echo "sign_update not found in SPM artifacts — sign the DMG manually"
fi
if [[ -n "$release" ]]; then
    echo "==> RELEASE OK: $dmg"
    echo "    built from $(git -C "$repo" rev-parse --short HEAD) with $(xcodebuild -version | head -1)"
fi

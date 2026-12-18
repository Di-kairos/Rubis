#!/bin/zsh
# Подписывает ленту обновлений ключом Sparkle EdDSA из связки ключей и
# проверяет результат. Запускать после КАЖДОЙ правки appcast.xml, перед push:
# приложение требует подписанную ленту (SURequireSignedFeed), неподписанная
# останавливает обновления у всех установленных копий.
#
# Использование: Tools/sign-appcast.sh [appcast.xml] [RubisMusic-X.Y.Z.dmg]
#   appcast.xml — по умолчанию ../rubis-releases/appcast.xml
#   образ       — обязателен, когда в ленте появился новый выпуск: верхний
#                 выпуск сверяется с его байтами
#
# Скрипт подписывает только то, что прошло сверку: ключ связки равен ключу в
# приложении, прошлая редакция ленты подписана им же, утилиты Sparkle — те
# самые. Смысл правки ленты глазами проверяет человек: дифф печатается целиком.
set -euo pipefail

fail() { echo "APPCAST NOT SIGNED: $1" >&2; exit 1; }

repo="$(cd "$(dirname "$0")/.." && pwd)"
appcast="${1:-$repo/../rubis-releases/appcast.xml}"
dmg="${2:-}"
[[ -f "$appcast" && ! -L "$appcast" ]] || fail "no regular file at $appcast"
releases="$(cd "$(dirname "$appcast")" && pwd -P)"
name="$(basename "$appcast")"
appcast="$releases/$name"

# Утилиты приезжают из SPM вместе с Sparkle. Берём только те, чьи байты
# совпадают с закреплёнными: программа, которой открывается релизный ключ, не
# выбирается «самой свежей из найденных». Обновил Sparkle — сверь и обнови хеши.
# Sparkle 2.9.6:
sign_update_sha="bfb52400c3da18bb4c251ac4818c2c2e1e31c2e649a45b31c11109b6e57b34ad"
generate_keys_sha="2d18ed3a9c744e58150513d9b2e3c2eb76fd0b9621e3e4678d46dd972547e8fe"
sha() { shasum -a 256 "$1" | cut -d' ' -f1; }
bin=""
for candidate in "$HOME"/Library/Developer/Xcode/DerivedData/Escapement-*/SourcePackages/artifacts/sparkle/Sparkle/bin(N); do
    if [[ -x "$candidate/sign_update" && -x "$candidate/generate_keys"
        && "$(sha "$candidate/sign_update")" == "$sign_update_sha"
        && "$(sha "$candidate/generate_keys")" == "$generate_keys_sha" ]]; then
        bin="$candidate"
        break
    fi
done
[[ -n "$bin" ]] || fail "no Sparkle tools with the pinned hashes — build the app in Xcode, or update the hashes after a Sparkle upgrade"

# Ключ связки обязан быть тем, что зашит в приложение. Иначе подпись и её
# проверка сойдутся между собой, а установленные копии ленту отвергнут.
pinned=$(plutil -extract SUPublicEDKey raw "$repo/App/Info.plist") || fail "SUPublicEDKey not found in App/Info.plist"
grep -qF "SUPublicEDKey: $pinned" "$repo/project.yml" || fail "SUPublicEDKey differs between project.yml and App/Info.plist"
keychain=$("$bin/generate_keys" -p) || fail "cannot read the public key from the keychain"
[[ "$keychain" == "$pinned" ]] || fail "keychain key is not the app's SUPublicEDKey"

# Всё дальше — на снимке: проверяется, показывается и подписывается одно и то
# же содержимое. Каталог рядом с лентой — замена в конце будет переименованием
# внутри одной файловой системы.
work="$(mktemp -d "$releases/.sign-appcast.XXXXXX")"
trap 'rm -rf "$work"' EXIT
cp "$appcast" "$work/appcast.xml"
snapshot="$work/appcast.xml"
xmllint --noout "$snapshot" || fail "not well-formed XML"

# Sparkle читает /rss/channel/item и его прямых детей — так же читаем и мы.
ask() { xmllint --xpath "string($2)" "$1"; }
top='/rss/channel/item[1]'
sparkle_attr() { xmllint --xpath "string($top/enclosure/@*[local-name()='$2' and namespace-uri()='http://www.andymatuschak.org/xml-namespaces/sparkle'])" "$1"; }
sparkle_child() { xmllint --xpath "string($top/*[local-name()='$2' and namespace-uri()='http://www.andymatuschak.org/xml-namespaces/sparkle'])" "$1"; }
items() { xmllint --xpath 'count(/rss/channel/item)' "$1"; }

# Прошлая редакция: подписываем только продолжение ленты, которую уже
# подписывали сами. Единственная неподписанная редакция, от которой можно
# начать, — выпуск 0.11.10 (41), сверенный по живой ссылке при публикации.
unsigned_origin="c2f165c159637fa5f22b358fcbc844e65086172f"
git -C "$releases" rev-parse --is-inside-work-tree >/dev/null 2>&1 || fail "$releases is not a git repository"
git -C "$releases" rev-parse --verify -q HEAD >/dev/null || fail "$releases has no commits"
blob=$(git -C "$releases" rev-parse --verify -q "HEAD:./$name") || fail "$name is not committed in $releases"
git -C "$releases" cat-file blob "$blob" > "$work/previous.xml"
if grep -q '<!-- sparkle-signatures:' "$work/previous.xml"; then
    "$bin/sign_update" --verify "$work/previous.xml" >/dev/null \
        || fail "the committed appcast does not pass its own signature — the releases repo was changed by someone else"
elif [[ "$blob" != "$unsigned_origin" ]]; then
    fail "the committed appcast is unsigned and is not the known 0.11.10 feed ($unsigned_origin)"
fi

echo "==> Changes against the committed appcast (read all of them):"
diff "$work/previous.xml" "$snapshot" || [[ $? == 1 ]] || fail "diff failed"

# Новый выпуск — только с образом и только с бо́льшим номером сборки.
build=$(sparkle_child "$snapshot" version)
previous_build=$(sparkle_child "$work/previous.xml" version)
[[ "$build" == <-> && "$previous_build" == <-> ]] || fail "top item has no numeric sparkle:version"
if (( $(items "$snapshot") != $(items "$work/previous.xml") )); then
    (( $(items "$snapshot") == $(items "$work/previous.xml") + 1 )) || fail "item count changed by more than one release"
    (( build > previous_build )) || fail "new top build $build is not above the published $previous_build"
    [[ -n "$dmg" ]] || fail "a new release needs its DMG: Tools/sign-appcast.sh <appcast.xml> <dmg>"
else
    (( build == previous_build )) || fail "top build changed from $previous_build to $build without a new item"
fi

# Верхний выпуск против настоящего образа: адрес, длина и подпись его байтов.
if [[ -n "$dmg" ]]; then
    [[ -f "$dmg" ]] || fail "no DMG at $dmg"
    [[ "$(xmllint --xpath "count($top/enclosure)" "$snapshot")" == 1 ]] || fail "top item must have exactly one enclosure"
    version=$(sparkle_child "$snapshot" shortVersionString)
    length=$(ask "$snapshot" "$top/enclosure/@length")
    signature=$(sparkle_attr "$snapshot" edSignature)
    url=$(ask "$snapshot" "$top/enclosure/@url")
    [[ "$(basename "$dmg")" == "RubisMusic-$version.dmg" ]] || fail "$(basename "$dmg") is not the image of top item $version"
    [[ "$url" == "https://github.com/Di-kairos/rubis-releases/releases/download/v$version/RubisMusic-$version.dmg" ]] \
        || fail "top item url is not the release asset of $version: $url"
    [[ "$length" == "$(stat -f %z "$dmg")" ]] || fail "top item length $length is not the size of $dmg"
    # Клиент разбирает подпись строго: ровно 64 байта в каноническом Base64.
    [[ "$signature" =~ '^[A-Za-z0-9+/]{86}==$' ]] || fail "top item edSignature is not a canonical 64-byte Base64 value"
    "$bin/sign_update" --verify "$dmg" "$signature" >/dev/null || fail "top item signature does not match $dmg"
    echo "==> Top item $version ($build) matches $(basename "$dmg"), $length bytes"
fi

"$bin/sign_update" "$snapshot" >/dev/null || fail "sign_update failed"
"$bin/sign_update" --verify "$snapshot" >/dev/null || fail "signature check failed"
xmllint --noout "$snapshot" || fail "signed file is not well-formed XML"
mv -f "$snapshot" "$appcast" || fail "could not replace $appcast"
echo "==> appcast signed and verified with the app's key: $appcast"
echo "    commit and push exactly this file; any later edit needs this script again"

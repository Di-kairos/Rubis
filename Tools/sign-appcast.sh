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
# The mount point lives on the system volume: a volume with ownership disabled
# (an external drive) refuses to mount an image onto its folders.
mount="$(mktemp -d)"
trap 'hdiutil detach "$mount" -force -quiet 2>/dev/null || true; rmdir "$mount" 2>/dev/null || true; rm -rf "$work"' EXIT
cp "$appcast" "$work/original.xml"
cp "$work/original.xml" "$work/appcast.xml"
snapshot="$work/appcast.xml"
xmllint --noout "$snapshot" || fail "not well-formed XML"

# Прошлая редакция: подписываем только продолжение ленты, которую уже
# подписывали сами. Единственная неподписанная редакция, от которой можно
# начать, — выпуск 0.11.10 (41), сверенный по живой ссылке при публикации.
unsigned_origin="c2f165c159637fa5f22b358fcbc844e65086172f"
previous="$work/previous.xml"
git -C "$releases" rev-parse --is-inside-work-tree >/dev/null 2>&1 || fail "$releases is not a git repository"
git -C "$releases" rev-parse --verify -q HEAD >/dev/null || fail "$releases has no commits"
blob=$(git -C "$releases" rev-parse --verify -q "HEAD:./$name") || fail "$name is not committed in $releases"
git -C "$releases" cat-file blob "$blob" > "$previous"
if grep -q '<!-- sparkle-signatures:' "$previous"; then
    "$bin/sign_update" --verify "$previous" >/dev/null \
        || fail "the committed appcast does not pass its own signature — the releases repo was changed by someone else"
elif [[ "$blob" != "$unsigned_origin" ]]; then
    fail "the committed appcast is unsigned and is not the known 0.11.10 feed ($unsigned_origin)"
fi

echo "==> Changes against the committed appcast (read all of them):"
diff "$previous" "$snapshot" || [[ $? == 1 ]] || fail "diff failed"

# Формат ленты закреплён. Sparkle читает /rss/channel/item и его прямых детей,
# а номер версии берёт сначала из атрибута enclosure и лишь потом из элемента;
# у нас номер живёт только в элементе, и всё, чего в списке нет, — отказ.
sp="namespace-uri()='http://www.andymatuschak.org/xml-namespaces/sparkle'"
plain="namespace-uri()=''"
xp() { xmllint --xpath "$2" "$1"; }
child_ok="($plain and (local-name()='title' or local-name()='pubDate' or local-name()='description' or local-name()='enclosure')) or ($sp and (local-name()='version' or local-name()='shortVersionString' or local-name()='minimumSystemVersion'))"
attr_ok="($plain and (local-name()='url' or local-name()='length' or local-name()='type')) or ($sp and local-name()='edSignature')"
item_ok="count(*[local-name()='version'])=1 and count(*[local-name()='shortVersionString'])=1 and count(*[local-name()='enclosure'])=1"
[[ "$(xp "$snapshot" "count(/rss/channel/item/*[not($child_ok)])")" == 0 ]] || fail "an item has an element outside the pinned feed format"
[[ "$(xp "$snapshot" "count(/rss/channel/item/enclosure/@*[not($attr_ok)])")" == 0 ]] || fail "an enclosure has an attribute outside the pinned feed format"
[[ "$(xp "$snapshot" "count(/rss/channel/item/*[not(self::enclosure)]/@*)")" == 0 ]] || fail "an item element carries attributes"
[[ "$(xp "$snapshot" "count(/rss/channel/item[not($item_ok)])")" == 0 ]] || fail "an item lacks exactly one version, shortVersionString and enclosure"
[[ "$(xp "$snapshot" "count(/rss/channel/item/@* | /rss/channel/item/*/*)")" == 0 ]] || fail "an item carries attributes or nested elements"
# $(...) срезает переводы строк в конце значения, а Sparkle получит их как
# есть — поэтому каждое прочитанное значение сверяется ещё раз внутри XPath.
exact() { [[ "$(xp "$snapshot" "boolean($1 = '$2')")" == true ]]; }

top='/rss/channel/item[1]'
count=$(xp "$snapshot" 'count(/rss/channel/item)')
previous_count=$(xp "$previous" 'count(/rss/channel/item)')
build=$(xp "$snapshot" "string($top/*[local-name()='version'])")
previous_build=$(xp "$previous" "string($top/*[local-name()='version'])")
[[ "$build" == <-> && "$previous_build" == <-> ]] || fail "top item has no numeric sparkle:version"
exact "$top/*[local-name()='version']" "$build" || fail "top item sparkle:version is not a bare number"
[[ "$(xp "$snapshot" "count(/rss/channel/item[position()>1][not(number(*[local-name()='version']) < $build)])")" == 0 ]] \
    || fail "top item build $build is not the highest in the feed"

# Опубликованное не переписывается. Обе редакции приводятся к одному виду:
# без подписи Sparkle, без текста заголовков и заметок, новая — без своего
# нового выпуска. Всё остальное дерево обязано совпасть до байта.
cat > "$work/frozen.xsl" <<'XSL'
<xsl:stylesheet version="1.0" xmlns:xsl="http://www.w3.org/1999/XSL/Transform">
  <xsl:param name="skip" select="0"/>
  <xsl:strip-space elements="*"/>
  <xsl:template match="@*|node()"><xsl:copy><xsl:apply-templates select="@*|node()"/></xsl:copy></xsl:template>
  <xsl:template match="/comment()"/>
  <xsl:template match="/rss/channel/item"><xsl:if test="count(preceding-sibling::item) &gt;= $skip"><xsl:copy><xsl:apply-templates select="@*|node()"/></xsl:copy></xsl:if></xsl:template>
  <xsl:template match="/rss/channel/item/title/text()|/rss/channel/item/description/text()"/>
</xsl:stylesheet>
XSL
# frozen <file> <new items on top to leave out>
frozen() { xsltproc --nonet --param skip "$2" "$work/frozen.xsl" "$1" | xmllint --c14n -; }
if (( count == previous_count )); then
    (( build == previous_build )) || fail "top build changed from $previous_build to $build without a new item"
elif (( count == previous_count + 1 )); then
    (( build > previous_build )) || fail "new top build $build is not above the published $previous_build"
    [[ -n "$dmg" ]] || fail "a new release needs its DMG: Tools/sign-appcast.sh <appcast.xml> <dmg>"
else
    fail "item count changed from $previous_count to $count: one new release at a time"
fi
frozen "$previous" 0 > "$work/frozen.previous" || fail "cannot read the committed appcast"
frozen "$snapshot" $(( count - previous_count )) > "$work/frozen.new" || fail "cannot read the appcast"
cmp -s "$work/frozen.previous" "$work/frozen.new" \
    || fail "the feed changed outside a new top item and the text of titles and notes: $(diff "$work/frozen.previous" "$work/frozen.new" | head -4 | cut -c1-200)"

# Верхний выпуск против настоящего образа: адрес, длина, подпись его байтов
# и номера версии приложения внутри.
if [[ -n "$dmg" ]]; then
    [[ -f "$dmg" && ! -L "$dmg" ]] || fail "no regular file at $dmg"
    # Одна своя копия образа на все проверки: длина, подпись и содержимое
    # снимаются с одних и тех же байтов.
    image="$work/image.dmg"
    cp "$dmg" "$image"
    version=$(xp "$snapshot" "string($top/*[local-name()='shortVersionString'])")
    length=$(xp "$snapshot" "string($top/enclosure/@length)")
    signature=$(xp "$snapshot" "string($top/enclosure/@*[local-name()='edSignature'])")
    url="https://github.com/Di-kairos/rubis-releases/releases/download/v$version/RubisMusic-$version.dmg"
    [[ "$version" =~ '^[0-9]+(\.[0-9]+)*$' ]] && exact "$top/*[local-name()='shortVersionString']" "$version" \
        || fail "top item shortVersionString is not a plain version number"
    [[ "$(basename "$dmg")" == "RubisMusic-$version.dmg" ]] || fail "$(basename "$dmg") is not the image of top item $version"
    exact "$top/enclosure/@url" "$url" || fail "top item url is not exactly $url"
    [[ "$length" == "$(stat -f %z "$image")" ]] && exact "$top/enclosure/@length" "$length" \
        || fail "top item length is not the size of $dmg"
    # Клиент разбирает подпись строго: ровно 64 байта в каноническом Base64.
    [[ "$signature" =~ '^[A-Za-z0-9+/]{86}==$' && "$(base64 -d <<< "$signature" | base64)" == "$signature" ]] \
        && exact "$top/enclosure/@*[local-name()='edSignature']" "$signature" \
        || fail "top item edSignature is not a canonical 64-byte Base64 value"
    "$bin/sign_update" --verify "$image" "$signature" >/dev/null || fail "top item signature does not match $dmg"
    # Подпись верна для байтов — но тот ли это выпуск, знает только приложение
    # внутри: старый образ под новым номером прошёл бы всё, что выше.
    hdiutil attach -nobrowse -readonly -mountpoint "$mount" "$image" >/dev/null || fail "cannot mount $dmg"
    inner="$mount/Rubis Music.app/Contents/Info.plist"
    # Sparkle wants both as strings; the marker keeps a trailing newline inside the value visible.
    inner_build=$(plutil -extract CFBundleVersion raw -expect string "$inner" && printf x) || fail "no Rubis Music.app with a string CFBundleVersion inside $dmg"
    inner_version=$(plutil -extract CFBundleShortVersionString raw -expect string "$inner" && printf x) || fail "no string CFBundleShortVersionString inside $dmg"
    inner_build="${inner_build%$'\n'x}"
    inner_version="${inner_version%$'\n'x}"
    hdiutil detach "$mount" -quiet || fail "cannot unmount $dmg"
    [[ "$inner_build" == "$build" && "$inner_version" == "$version" ]] \
        || fail "the app inside $(basename "$dmg") is $inner_version ($inner_build), the top item says $version ($build)"
    echo "==> Top item $version ($build) matches $(basename "$dmg"): $length bytes, signature, app inside"
fi

"$bin/sign_update" "$snapshot" >/dev/null || fail "sign_update failed"
"$bin/sign_update" --verify "$snapshot" >/dev/null || fail "signature check failed"
xmllint --noout "$snapshot" || fail "signed file is not well-formed XML"
cmp -s "$work/original.xml" "$appcast" || fail "$appcast changed while it was being checked — run again"
mv -f "$snapshot" "$appcast" || fail "could not replace $appcast"
echo "==> appcast signed and verified with the app's key: $appcast"
echo "    commit and push exactly this file; any later edit needs this script again"

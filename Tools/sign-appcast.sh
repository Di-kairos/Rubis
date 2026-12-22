#!/bin/zsh
# Подписывает ленту обновлений ключом Sparkle EdDSA из связки ключей и
# проверяет результат. Запускать после КАЖДОЙ правки appcast.xml, перед push:
# приложение требует подписанную ленту (SURequireSignedFeed), неподписанная
# останавливает обновления у всех установленных копий.
#
# Использование: Tools/sign-appcast.sh [--account <a>] [appcast.xml] [RubisMusic-X.Y.Z.dmg]
#   --account   — аккаунт ключа в связке, по умолчанию ed25519 (умолчание Sparkle)
#   appcast.xml — по умолчанию ../rubis-releases/appcast.xml
#   образ       — обязателен, когда в ленте появился новый выпуск: верхний
#                 выпуск сверяется с его байтами
#
# Смена ключа (D-035) — два явных режима, ровно один новый выпуск с образом:
#   Tools/sign-appcast.sh --rotate-transition [appcast.xml] <dmg>  — T1: подписывает
#       старый ключ, приложение в образе несёт новый;
#   Tools/sign-appcast.sh --rotate-cutover [appcast.xml] <dmg>     — T2: первый выпуск
#       под новым ключом.
# Всё о смене берётся только из закоммиченной записи Tools/key-rotation.plist
# (phase, oldPublicKey, newPublicKey, oldAccount, newAccount, build,
# previousFeedSHA256) — ни из командной строки, ни из окружения. Пока запись
# есть, обычный режим отказывает.
#
# Скрипт подписывает только то, что прошло сверку: ключ связки равен ключу в
# приложении, прошлая редакция ленты подписана им же, утилиты Sparkle — те
# самые. Смысл правки ленты глазами проверяет человек: дифф печатается целиком.
set -euo pipefail

fail() { echo "APPCAST NOT SIGNED: $1" >&2; exit 1; }
# mismatch <account> <file> [signature]: 0 — подпись этим ключом НЕ проходит.
# sign_update отвечает одним кодом и на несовпадение, и на сбой связки, поэтому
# несовпадением считается только его собственное сообщение; остальное — отказ.
mismatch() {
    local out
    out=$("$bin/sign_update" --account "$1" --verify "${@:2}" 2>&1) && return 1
    [[ "$out" == *"failed to pass signing verification"* ]] || fail "cannot check a signature with account $1: ${out##*$'\n'}"
}

account_ok() { [[ "$1" =~ '^[A-Za-z0-9._-]+$' ]]; }
account="" account_set="" mode="" positional=()
while (( $# )); do
    case "$1" in
        --account)
            (( $# >= 2 )) && account_ok "$2" || fail "--account needs an account name (letters, digits, . _ -)"
            [[ -z "$account_set" ]] || fail "--account given twice"
            account="$2" account_set=1
            shift 2 ;;
        --rotate-transition|--rotate-cutover)
            [[ -z "$mode" ]] || fail "--rotate-transition and --rotate-cutover are mutually exclusive"
            mode="${1#--rotate-}"
            shift ;;
        -*) fail "unknown option $1" ;;
        *) positional+=("$1"); shift ;;
    esac
done
[[ -z "$mode" || -z "$account_set" ]] || fail "--account does not combine with a rotation flag: the accounts come from Tools/key-rotation.plist"
(( ${#positional} <= 2 )) || fail "too many arguments"
account="${account:-ed25519}"
# В режимах смены образ обязателен: единственный аргумент — это он.
if [[ -n "$mode" && ${#positional} == 1 ]]; then positional=("" "${positional[1]}"); fi

repo="$(cd "$(dirname "$0")/.." && pwd)"
appcast="${positional[1]:-$repo/../rubis-releases/appcast.xml}"
dmg="${positional[2]:-}"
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

# Запись о смене ключа. Принимается только закоммиченная и неизменённая: она
# проходит обычный просмотр диффа, а значение, набранное при вызове, под
# давлением возьмут из текущего состояния репозитория выпусков (D-035).
record="$repo/Tools/key-rotation.plist"
sign_account="$account"
if [[ -z "$mode" ]]; then
    [[ ! -e "$record" && ! -L "$record" ]] \
        || fail "a key rotation is in progress ($record): use --rotate-transition or --rotate-cutover, or remove the record"
else
    [[ -f "$record" && ! -L "$record" ]] || fail "no rotation record at $record"
    git -C "$repo" cat-file -e "HEAD:./Tools/key-rotation.plist" 2>/dev/null || fail "Tools/key-rotation.plist is not committed in $repo"
    git -C "$repo" cat-file blob "HEAD:./Tools/key-rotation.plist" | cmp -s - "$record" \
        || fail "Tools/key-rotation.plist differs from the committed one: review and commit it first"
    # Маркер x сохраняет перевод строки в конце значения: значение сверяется как есть.
    rec() {
        REPLY=$(plutil -extract "$1" raw -expect string "$record" 2>/dev/null && printf x) \
            || fail "Tools/key-rotation.plist has no string $1"
        REPLY="${REPLY%$'\n'x}"
    }
    key_ok() { [[ "$1" =~ '^[A-Za-z0-9+/]{43}=$' && "$(base64 -d <<< "$1" | base64)" == "$1" ]]; }
    rec phase
    [[ "$REPLY" == "$mode" ]] || fail "the rotation record is for phase '$REPLY', not $mode"
    rec oldPublicKey; old_key="$REPLY"
    rec newPublicKey; new_key="$REPLY"
    key_ok "$old_key" && key_ok "$new_key" || fail "the rotation record keys are not canonical Base64 of 32 bytes"
    [[ "$old_key" != "$new_key" ]] || fail "the rotation record has the same old and new key"
    rec newAccount; new_account="$REPLY"
    account_ok "$new_account" || fail "the rotation record newAccount is not an account name"
    if [[ "$mode" == transition ]]; then
        rec oldAccount; old_account="$REPLY"
        account_ok "$old_account" || fail "the rotation record oldAccount is not an account name"
        sign_account="$old_account"
    else
        sign_account="$new_account"
    fi
    rec build; record_build="$REPLY"
    [[ "$record_build" == <-> ]] || fail "the rotation record build is not a number"
    rec previousFeedSHA256; record_digest="$REPLY"
    [[ "$record_digest" =~ '^[0-9a-f]{64}$' ]] || fail "the rotation record previousFeedSHA256 is not 64 lowercase hex digits"
fi

pinned=$(plutil -extract SUPublicEDKey raw "$repo/App/Info.plist") || fail "SUPublicEDKey not found in App/Info.plist"
grep -qF "SUPublicEDKey: $pinned" "$repo/project.yml" || fail "SUPublicEDKey differs between project.yml and App/Info.plist"
if [[ -z "$mode" ]]; then
    keychain=$("$bin/generate_keys" --account "$account" -p) || fail "cannot read the public key from the keychain"
    [[ "$keychain" == "$pinned" ]] || fail "keychain key is not the app's SUPublicEDKey"
else
    # Приложение этого выпуска уже несёт новый ключ; старый аккаунт нужен только в T1.
    [[ "$pinned" == "$new_key" ]] || fail "SUPublicEDKey in App/Info.plist is not newPublicKey of the rotation record"
    if [[ "$mode" == transition ]]; then
        keychain=$("$bin/generate_keys" --account "$old_account" -p) || fail "cannot read the public key of account $old_account from the keychain"
        [[ "$keychain" == "$old_key" ]] || fail "keychain key of account $old_account is not oldPublicKey of the rotation record"
    fi
    keychain=$("$bin/generate_keys" --account "$new_account" -p) || fail "cannot read the public key of account $new_account from the keychain"
    [[ "$keychain" == "$new_key" ]] || fail "keychain key of account $new_account is not newPublicKey of the rotation record"
fi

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

# T1: открытого ключа мало — секретный ключ нового аккаунта должен подписывать.
# Одноразовый файл подписывается новым аккаунтом, проверяется им же, а старым — нет.
if [[ "$mode" == transition ]]; then
    proof="$work/possession-proof.bin"
    { print -r -- "Rubis key rotation: possession proof"; head -c 32 /dev/urandom; } > "$proof"
    proof_signature=$("$bin/sign_update" --account "$new_account" -p "$proof") || fail "cannot sign with account $new_account"
    "$bin/sign_update" --account "$new_account" --verify "$proof" "$proof_signature" >/dev/null 2>&1 \
        || fail "account $new_account does not verify its own signature: the new private key is not held"
    mismatch "$old_account" "$proof" "$proof_signature" \
        || fail "a signature of account $new_account also verifies with account $old_account"
    echo "==> Account $new_account holds the new private key: a one-off file signed and verified"
fi

# Прошлая редакция: подписываем только продолжение ленты, которую уже
# подписывали сами. Единственная неподписанная редакция, от которой можно
# начать, — выпуск 0.11.10 (41), сверенный по живой ссылке при публикации.
unsigned_origin="c2f165c159637fa5f22b358fcbc844e65086172f"
previous="$work/previous.xml"
git -C "$releases" rev-parse --is-inside-work-tree >/dev/null 2>&1 || fail "$releases is not a git repository"
git -C "$releases" rev-parse --verify -q HEAD >/dev/null || fail "$releases has no commits"
blob=$(git -C "$releases" rev-parse --verify -q "HEAD:./$name") || fail "$name is not committed in $releases"
git -C "$releases" cat-file blob "$blob" > "$previous"
if [[ "$mode" == transition ]]; then
    [[ "$(sha "$previous")" == "$record_digest" ]] || fail "the committed appcast is not the feed of the rotation record (previousFeedSHA256)"
    "$bin/sign_update" --account "$old_account" --verify "$previous" >/dev/null 2>&1 \
        || fail "the committed appcast does not pass the signature of account $old_account"
elif [[ "$mode" == cutover ]]; then
    # Старым ключом здесь не проверить — прошлая лента принимается по отпечатку из записи.
    grep -q '<!-- sparkle-signatures:' "$previous" || fail "the committed appcast is unsigned: a cutover continues a feed signed with the old key"
    [[ "$(sha "$previous")" == "$record_digest" ]] || fail "the committed appcast is not the feed of the rotation record (previousFeedSHA256)"
    mismatch "$new_account" "$previous" \
        || fail "the committed appcast already verifies with account $new_account: nothing to rotate, use the normal mode with --account $new_account"
elif grep -q '<!-- sparkle-signatures:' "$previous"; then
    "$bin/sign_update" --account "$account" --verify "$previous" >/dev/null \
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
if [[ -n "$mode" ]]; then
    (( count == previous_count + 1 )) || fail "a key rotation release adds exactly one new top item"
    [[ "$build" == "$record_build" ]] || fail "top item build $build is not the build $record_build of the rotation record"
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
    "$bin/sign_update" --account "$sign_account" --verify "$image" "$signature" >/dev/null || fail "top item signature does not match $dmg"
    # Подпись верна для байтов — но тот ли это выпуск, знает только приложение
    # внутри: старый образ под новым номером прошёл бы всё, что выше.
    hdiutil attach -nobrowse -readonly -mountpoint "$mount" "$image" >/dev/null || fail "cannot mount $dmg"
    inner="$mount/Rubis Music.app/Contents/Info.plist"
    # Sparkle wants both as strings; the marker keeps a trailing newline inside the value visible.
    inner_build=$(plutil -extract CFBundleVersion raw -expect string "$inner" && printf x) || fail "no Rubis Music.app with a string CFBundleVersion inside $dmg"
    inner_version=$(plutil -extract CFBundleShortVersionString raw -expect string "$inner" && printf x) || fail "no string CFBundleShortVersionString inside $dmg"
    inner_build="${inner_build%$'\n'x}"
    inner_version="${inner_version%$'\n'x}"
    if [[ -n "$mode" ]]; then
        inner_key=$(plutil -extract SUPublicEDKey raw -expect string "$inner" && printf x) || fail "no string SUPublicEDKey inside $dmg"
        inner_id=$(plutil -extract CFBundleIdentifier raw -expect string "$inner" && printf x) || fail "no string CFBundleIdentifier inside $dmg"
        inner_key="${inner_key%$'\n'x}"
        inner_id="${inner_id%$'\n'x}"
    fi
    hdiutil detach "$mount" -quiet || fail "cannot unmount $dmg"
    [[ "$inner_build" == "$build" && "$inner_version" == "$version" ]] \
        || fail "the app inside $(basename "$dmg") is $inner_version ($inner_build), the top item says $version ($build)"
    if [[ -n "$mode" ]]; then
        [[ "$inner_key" == "$new_key" ]] || fail "the app inside $(basename "$dmg") does not carry newPublicKey of the rotation record"
        [[ "$inner_id" == com.dikairos.escapement ]] || fail "the app inside $(basename "$dmg") is $inner_id, not com.dikairos.escapement"
        # Путь «ключ потерян» держится на проверках Apple — те же, что в
        # paranoid-tools/rubis-verify (сверены на настоящем образе). Утилита,
        # которой нет или которая не отработала, — отказ, а не пропуск.
        developer_id='anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists and certificate leaf[field.1.2.840.113635.100.6.1.13] exists and certificate leaf[subject.OU] = "TA24A89R8H"'
        /usr/bin/codesign --verify --strict -R "=$developer_id" "$image" \
            || fail "$(basename "$dmg") is not signed with the Developer ID of team TA24A89R8H"
        gatekeeper=$(/usr/sbin/spctl --assess --type open --context context:primary-signature -vv "$image" 2>&1) \
            && [[ "$gatekeeper" == *"source=Notarized Developer ID"* ]] \
            || fail "Gatekeeper does not accept $(basename "$dmg") as notarized: ${gatekeeper##*$'\n'}"
        # Только по фиксированным путям: /usr/bin/stapler — прослойка xcrun.
        stapler=""
        for candidate in /Library/Developer/CommandLineTools/usr/bin/stapler /Applications/Xcode.app/Contents/Developer/usr/bin/stapler; do
            [[ -x "$candidate" ]] && { stapler="$candidate"; break; }
        done
        [[ -n "$stapler" ]] || fail "stapler not found (Xcode command line tools): the notarization ticket cannot be checked"
        "$stapler" validate "$image" >/dev/null 2>&1 || fail "$(basename "$dmg") has no valid stapled notarization ticket"
        echo "==> $(basename "$dmg"): Developer ID of team TA24A89R8H, notarized, ticket stapled; the app carries the new key"
    fi
    echo "==> Top item $version ($build) matches $(basename "$dmg"): $length bytes, signature, app inside"
fi

"$bin/sign_update" --account "$sign_account" "$snapshot" >/dev/null || fail "sign_update failed"
"$bin/sign_update" --account "$sign_account" --verify "$snapshot" >/dev/null || fail "signature check failed"
xmllint --noout "$snapshot" || fail "signed file is not well-formed XML"
cmp -s "$work/original.xml" "$appcast" || fail "$appcast changed while it was being checked — run again"
mv -f "$snapshot" "$appcast" || fail "could not replace $appcast"
case "$mode" in
    transition)
        echo "==> appcast signed and verified with the OLD key (account $old_account); the app in the image carries the new key: $appcast"
        echo "    commit and push exactly this file; any later edit needs this script again"
        echo "    next: the normal mode cannot continue this feed. Change Tools/key-rotation.plist to the cutover record"
        echo "    (phase, the next build, SHA-256 of exactly this signed file), commit it, and release with --rotate-cutover" ;;
    cutover)
        echo "==> appcast signed and verified with the NEW key (account $new_account): $appcast"
        echo "    commit and push exactly this file; any later edit needs this script again"
        echo "    next: delete Tools/key-rotation.plist and commit that; from now on run with --account $new_account and RUBIS_RELEASE=1 RUBIS_SPARKLE_ACCOUNT=$new_account Tools/make-dmg.sh" ;;
    *)
        echo "==> appcast signed and verified with the app's key: $appcast"
        echo "    commit and push exactly this file; any later edit needs this script again" ;;
esac

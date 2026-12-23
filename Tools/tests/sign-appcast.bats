#!/usr/bin/env bats
# Tools/sign-appcast.sh: обычный режим с --account и режимы смены ключа (D-035).
# Настоящие закреплённые утилиты Sparkle и три ПОСТОЯННЫХ тестовых ключа в связке
# входа: rubis-test-old, rubis-test-new, rubis-test-other. Ключи создаёт только
# generate_keys --account, один раз, и тесты их не удаляют.
# Запись, созданную generate_keys, sign_update читает через окно связки. Поэтому
# на первом прогоне на машине владелец три раза вводит пароль связки и выбирает
# «Разрешать всегда»; дальше прогоны идут без окон, пока утилита sign_update та же
# (её хеш закреплён ниже). Убрать ключи: security delete-generic-password
# -a rubis-test-old -s https://sparkle-project.org (и так же -new, -other).
# Подставных утилит и режима «тест» в скрипте нет.
#
# Проверки Apple (Developer ID, нотаризация, билет) на этом Mac не пройти —
# образы фикстур не подписаны. Полностью верные T1 и T2 обязаны остановиться
# ровно на отказе Developer ID, то есть после всех более ранних проверок.
# Подпись ленты после ворот Apple этими тестами НЕ покрыта: её проверит
# репетиция на релизном MacBook.

bats_require_minimum_version 1.5.0

# lim <seconds> <cmd...>: всё, что трогает связку, — с таймаутом. Зависание
# скорее всего значит окно связки: тест падает, повтора нет.
lim() { perl -e 'alarm shift; exec @ARGV or die' "$@"; }

ITEM41_SIG="/6UnTNrPHnh+ERlGd0f7KO+YyvC40sNY6vUq5KmdokL1rjlwnB3jvfdlm5Jd506CERzIinf8i5vxV1QZ30T4AQ=="

setup_file() {
    local c
    BIN=""
    for c in "$HOME"/Library/Developer/Xcode/DerivedData/Escapement-*/SourcePackages/artifacts/sparkle/Sparkle/bin; do
        [[ "$(shasum -a 256 "$c/sign_update" | cut -d' ' -f1)" == bfb52400c3da18bb4c251ac4818c2c2e1e31c2e649a45b31c11109b6e57b34ad
            && "$(shasum -a 256 "$c/generate_keys" | cut -d' ' -f1)" == 2d18ed3a9c744e58150513d9b2e3c2eb76fd0b9621e3e4678d46dd972547e8fe ]] && { BIN="$c"; break; }
    done
    [[ -n "$BIN" ]]
    export BIN OLD=rubis-test-old NEW=rubis-test-new OTHER=rubis-test-other
    export FIX="$BATS_FILE_TMPDIR/fixtures"
    mkdir -p "$FIX"
    # Существующий ключ generate_keys не пересоздаёт, а только показывает.
    for c in "$OLD" "$NEW" "$OTHER"; do lim 20 "$BIN/generate_keys" --account "$c" >/dev/null; done
    # Первое чтение ключа утилитой sign_update: окно связки возможно только здесь,
    # поэтому ждём долго. После «Разрешать всегда» строка проходит мгновенно.
    echo "# keychain: if a window asks for the password, choose Always Allow (test keys rubis-test-*)" >&3
    echo warm > "$BATS_FILE_TMPDIR/warm"
    for c in "$OLD" "$NEW" "$OTHER"; do lim 600 "$BIN/sign_update" --account "$c" -p "$BATS_FILE_TMPDIR/warm" >/dev/null; done
    export OLD_PUB NEW_PUB OTHER_PUB
    OLD_PUB=$(lim 20 "$BIN/generate_keys" --account "$OLD" -p)
    NEW_PUB=$(lim 20 "$BIN/generate_keys" --account "$NEW" -p)
    OTHER_PUB=$(lim 20 "$BIN/generate_keys" --account "$OTHER" -p)
    [[ "$OLD_PUB" != "$NEW_PUB" && "$NEW_PUB" != "$OTHER_PUB" && "$OLD_PUB" != "$OTHER_PUB" ]]

    # Образы: в каждом Rubis Music.app/Contents/Info.plist выпуска 0.11.11 (42).
    mkdmg old "$OLD_PUB" com.dikairos.escapement
    mkdmg new "$NEW_PUB" com.dikairos.escapement
    mkdmg wrongid "$NEW_PUB" com.example.other
}

mkdmg() { # <name> <SUPublicEDKey> <CFBundleIdentifier>
    local src="$FIX/src-$1" contents="$FIX/src-$1/Rubis Music.app/Contents"
    mkdir -p "$contents" "$FIX/$1"
    cat > "$contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$3</string>
<key>CFBundleVersion</key><string>42</string>
<key>CFBundleShortVersionString</key><string>0.11.11</string>
<key>SUPublicEDKey</key><string>$2</string>
</dict></plist>
EOF
    hdiutil create -quiet -volname "Rubis Music 0.11.11" -srcfolder "$src" -fs HFS+ -format UDZO "$FIX/$1/RubisMusic-0.11.11.dmg"
}

git_commit() { git -C "$1" add -A && git -C "$1" -c user.name=test -c user.email=test@example.invalid commit -qm "$2"; }

item() { # <build> <version> <length> <signature>
    cat <<EOF
    <item>
      <title>$2</title>
      <pubDate>Mon, 21 Dec 2026 19:52:27 +0200</pubDate>
      <sparkle:version>$1</sparkle:version>
      <sparkle:shortVersionString>$2</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>15.0</sparkle:minimumSystemVersion>
      <description><![CDATA[<ul><li>notes $2</li></ul>]]></description>
      <enclosure url="https://github.com/Di-kairos/rubis-releases/releases/download/v$2/RubisMusic-$2.dmg" sparkle:edSignature="$4" length="$3" type="application/octet-stream"/>
    </item>
EOF
}

feed() { # <items...>
    printf '%s\n' '<?xml version="1.0" encoding="utf-8" standalone="yes"?>' \
        '<rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle" version="2.0">' \
        '  <channel>' '    <title>Rubis Music</title>'
    printf '%s' "$@"
    printf '%s\n' '  </channel>' '</rss>'
}

# scene <SUPublicEDKey of the repo> <account that signed the committed feed | unsigned>
# Черновые «Rubis» и «rubis-releases» рядом: умолчание ../rubis-releases/appcast.xml работает.
scene() {
    T="$BATS_TEST_TMPDIR"; R="$T/Rubis"; L="$T/rubis-releases"
    mkdir -p "$R/Tools" "$R/App" "$L" "$T/tmp"
    cp "$BATS_TEST_DIRNAME/../sign-appcast.sh" "$R/Tools/"
    cat > "$R/App/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>SUPublicEDKey</key><string>$1</string></dict></plist>
EOF
    printf 'targets:\n  Escapement:\n    info:\n      properties:\n        SUPublicEDKey: %s\n' "$1" > "$R/project.yml"
    git -C "$R" init -q && git_commit "$R" init
    feed "$(item 41 0.11.10 12345 "$ITEM41_SIG")" > "$L/appcast.xml"
    if [[ "$2" != unsigned ]]; then lim 20 "$BIN/sign_update" --account "$2" "$L/appcast.xml" >/dev/null; fi
    git -C "$L" init -q && git_commit "$L" "release 0.11.10"
    DIGEST=$(shasum -a 256 "$L/appcast.xml" | cut -d' ' -f1)
}

# new_release <image name> <account that signs the image | -> — новый верхний выпуск 42 в рабочей ленте.
new_release() {
    DMG="$FIX/$1/RubisMusic-0.11.11.dmg"
    local sig="$ITEM41_SIG"
    [[ "$2" == - ]] || sig=$(lim 20 "$BIN/sign_update" --account "$2" -p "$DMG")
    feed "$(item 42 0.11.11 "$(stat -f %z "$DMG")" "$sig")" "$(item 41 0.11.10 12345 "$ITEM41_SIG")" > "$L/appcast.xml"
}

# record <phase> <oldPublicKey> <newPublicKey> <oldAccount | -> <newAccount> <build> <previousFeedSHA256>
record() {
    {
        printf '%s\n' '<?xml version="1.0" encoding="UTF-8"?>' \
            '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">' \
            '<plist version="1.0"><dict>'
        printf '<key>phase</key><string>%s</string>\n<key>oldPublicKey</key><string>%s</string>\n<key>newPublicKey</key><string>%s</string>\n' "$1" "$2" "$3"
        [[ "$4" == - ]] || printf '<key>oldAccount</key><string>%s</string>\n' "$4"
        printf '<key>newAccount</key><string>%s</string>\n<key>build</key><string>%s</string>\n<key>previousFeedSHA256</key><string>%s</string>\n' "$5" "$6" "$7"
        printf '%s\n' '</dict></plist>'
    } > "$R/Tools/key-rotation.plist"
}
commit_record() { git_commit "$R" "key rotation record"; }

run_sign() {
    BEFORE=$(shasum -a 256 "$L/appcast.xml")
    run env TMPDIR="$T/tmp" perl -e 'alarm 120; exec @ARGV or die' "$R/Tools/sign-appcast.sh" "$@"
}

# Отказ: нужная причина, лента байт в байт прежняя, ни рабочего каталога, ни подключённого образа.
refused() {
    [ "$status" -ne 0 ] || { echo "$output"; return 1; }
    [[ "$output" == *"APPCAST NOT SIGNED: $1"* ]] || { echo "$output"; return 1; }
    [ "$(shasum -a 256 "$L/appcast.xml")" == "$BEFORE" ]
    no_leftovers
}
no_leftovers() {
    local left mounts
    if compgen -G "$L/.sign-appcast.*" >/dev/null; then echo "work directory left"; return 1; fi
    left=$(ls -A "$T/tmp") || return 1
    [ -z "$left" ] || { echo "left in tmp: $left"; return 1; }
    mounts=$(hdiutil info) || return 1
    if grep -qF "$T/" <<< "$mounts"; then echo "image left mounted"; return 1; fi
}

# Стандартные сцены смены: ключ в репозитории — новый, прошлая лента подписана старым.
t1_scene() { scene "$NEW_PUB" "$OLD"; record transition "$OLD_PUB" "$NEW_PUB" "$OLD" "$NEW" 42 "$DIGEST"; commit_record; new_release new "$OLD"; }
t2_scene() { scene "$NEW_PUB" "$OLD"; record cutover "$OLD_PUB" "$NEW_PUB" - "$NEW" 42 "$DIGEST"; commit_record; new_release new "$NEW"; }

# ---------------------------------------------------------------- обычный режим

@test "normal: a new release is signed with --account and verifies" {
    scene "$OLD_PUB" "$OLD"; new_release old "$OLD"
    run_sign --account "$OLD" "$L/appcast.xml" "$DMG"
    [ "$status" -eq 0 ] || { echo "$output"; false; }
    [[ "$output" == *"appcast signed and verified with the app's key"* ]]
    lim 20 "$BIN/sign_update" --account "$OLD" --verify "$L/appcast.xml"
    # Чужой ключ: именно несовпадение, а не таймаут и не сбой связки.
    run -1 lim 20 "$BIN/sign_update" --account "$OTHER" --verify "$L/appcast.xml"
    [[ "$output" == *"failed to pass signing verification"* ]]
    no_leftovers
}

@test "normal: a text-only edit is signed" {
    scene "$OLD_PUB" "$OLD"
    feed "$(item 41 0.11.10 12345 "$ITEM41_SIG" | sed 's|<title>0.11.10</title>|<title>Rubis 0.11.10</title>|')" > "$L/appcast.xml"
    run_sign --account "$OLD" "$L/appcast.xml"
    [ "$status" -eq 0 ] || { echo "$output"; false; }
    lim 20 "$BIN/sign_update" --account "$OLD" --verify "$L/appcast.xml"
    grep -q 'Rubis 0.11.10' "$L/appcast.xml"
}

@test "normal: refuses a keychain key that is not SUPublicEDKey" {
    scene "$OLD_PUB" "$OLD"; new_release old "$OLD"
    run_sign --account "$NEW" "$L/appcast.xml" "$DMG"
    refused "keychain key is not the app's SUPublicEDKey"
}

@test "normal: refuses a previous feed signed by another key" {
    scene "$OLD_PUB" "$OTHER"; new_release old "$OLD"
    run_sign --account "$OLD" "$L/appcast.xml" "$DMG"
    refused "the committed appcast does not pass its own signature"
}

@test "normal: refuses a change to a published item" {
    scene "$OLD_PUB" "$OLD"
    feed "$(item 41 0.11.10 12346 "$ITEM41_SIG")" > "$L/appcast.xml"
    run_sign --account "$OLD" "$L/appcast.xml"
    refused "the feed changed outside a new top item"
}

@test "normal: refuses a new item without its DMG" {
    scene "$OLD_PUB" "$OLD"; new_release old "$OLD"
    run_sign --account "$OLD" "$L/appcast.xml"
    refused "a new release needs its DMG"
}

@test "normal: refuses while a rotation record exists" {
    scene "$OLD_PUB" "$OLD"; new_release old "$OLD"
    record transition "$OLD_PUB" "$NEW_PUB" "$OLD" "$NEW" 42 "$DIGEST"
    run_sign --account "$OLD" "$L/appcast.xml" "$DMG"
    refused "a key rotation is in progress"
}

# ---------------------------------------------------------------- флаги

@test "flags: both rotation flags are refused" {
    t1_scene
    run_sign --rotate-transition --rotate-cutover "$L/appcast.xml" "$DMG"
    refused "--rotate-transition and --rotate-cutover are mutually exclusive"
}

@test "flags: a rotation flag with --account is refused" {
    t1_scene
    run_sign --rotate-transition --account "$OLD" "$L/appcast.xml" "$DMG"
    refused "--account does not combine with a rotation flag"
}

@test "flags: an unknown flag is refused" {
    t1_scene
    run_sign --rotate "$L/appcast.xml" "$DMG"
    refused "unknown option --rotate"
}

# ---------------------------------------------------------------- T1

@test "T1: a fully correct transition stops exactly at the Developer ID check" {
    t1_scene
    run_sign --rotate-transition "$L/appcast.xml" "$DMG"
    [[ "$output" == *"holds the new private key"* ]] || { echo "$output"; false; }
    refused "RubisMusic-0.11.11.dmg is not signed with the Developer ID of team TA24A89R8H"
}

@test "T1: the DMG alone as the only argument is accepted as the image" {
    t1_scene
    run_sign --rotate-transition "$DMG"
    refused "RubisMusic-0.11.11.dmg is not signed with the Developer ID of team TA24A89R8H"
}

@test "T1: refuses a cutover record" {
    scene "$NEW_PUB" "$OLD"; record cutover "$OLD_PUB" "$NEW_PUB" "$OLD" "$NEW" 42 "$DIGEST"; commit_record; new_release new "$OLD"
    run_sign --rotate-transition "$L/appcast.xml" "$DMG"
    refused "the rotation record is for phase 'cutover', not transition"
}

@test "T1: refuses an uncommitted record" {
    scene "$NEW_PUB" "$OLD"; record transition "$OLD_PUB" "$NEW_PUB" "$OLD" "$NEW" 42 "$DIGEST"; new_release new "$OLD"
    run_sign --rotate-transition "$L/appcast.xml" "$DMG"
    refused "Tools/key-rotation.plist is not committed"
}

@test "T1: refuses a record modified after the commit" {
    t1_scene
    record transition "$OLD_PUB" "$NEW_PUB" "$OLD" "$NEW" 43 "$DIGEST"
    run_sign --rotate-transition "$L/appcast.xml" "$DMG"
    refused "Tools/key-rotation.plist differs from the committed one"
}

@test "T1: refuses equal old and new keys" {
    scene "$NEW_PUB" "$OLD"; record transition "$NEW_PUB" "$NEW_PUB" "$OLD" "$NEW" 42 "$DIGEST"; commit_record; new_release new "$OLD"
    run_sign --rotate-transition "$L/appcast.xml" "$DMG"
    refused "the rotation record has the same old and new key"
}

@test "T1: refuses a repo SUPublicEDKey that is not the new key" {
    scene "$OLD_PUB" "$OLD"; record transition "$OLD_PUB" "$NEW_PUB" "$OLD" "$NEW" 42 "$DIGEST"; commit_record; new_release new "$OLD"
    run_sign --rotate-transition "$L/appcast.xml" "$DMG"
    refused "SUPublicEDKey in App/Info.plist is not newPublicKey"
}

@test "T1: refuses an old account whose key is not oldPublicKey" {
    scene "$NEW_PUB" "$OLD"; record transition "$OLD_PUB" "$NEW_PUB" "$OTHER" "$NEW" 42 "$DIGEST"; commit_record; new_release new "$OLD"
    run_sign --rotate-transition "$L/appcast.xml" "$DMG"
    refused "keychain key of account $OTHER is not oldPublicKey"
}

@test "T1: refuses a new account whose key is not newPublicKey" {
    scene "$NEW_PUB" "$OLD"; record transition "$OLD_PUB" "$NEW_PUB" "$OLD" "$OTHER" 42 "$DIGEST"; commit_record; new_release new "$OLD"
    run_sign --rotate-transition "$L/appcast.xml" "$DMG"
    refused "keychain key of account $OTHER is not newPublicKey"
}

@test "T1: refuses a previous feed that is not the one of the record" {
    scene "$NEW_PUB" "$OLD"; record transition "$OLD_PUB" "$NEW_PUB" "$OLD" "$NEW" 42 "$(printf '0%.0s' {1..64})"; commit_record; new_release new "$OLD"
    run_sign --rotate-transition "$L/appcast.xml" "$DMG"
    refused "the committed appcast is not the feed of the rotation record"
}

@test "T1: refuses a previous feed not signed by the old key" {
    scene "$NEW_PUB" "$OTHER"; record transition "$OLD_PUB" "$NEW_PUB" "$OLD" "$NEW" 42 "$DIGEST"; commit_record; new_release new "$OLD"
    run_sign --rotate-transition "$L/appcast.xml" "$DMG"
    refused "the committed appcast does not pass the signature of account $OLD"
}

@test "T1: refuses a top build that is not the record's" {
    scene "$NEW_PUB" "$OLD"; record transition "$OLD_PUB" "$NEW_PUB" "$OLD" "$NEW" 43 "$DIGEST"; commit_record; new_release new "$OLD"
    run_sign --rotate-transition "$L/appcast.xml" "$DMG"
    refused "top item build 42 is not the build 43 of the rotation record"
}

@test "T1: refuses a text-only edit (no new item)" {
    scene "$NEW_PUB" "$OLD"; record transition "$OLD_PUB" "$NEW_PUB" "$OLD" "$NEW" 41 "$DIGEST"; commit_record
    feed "$(item 41 0.11.10 12345 "$ITEM41_SIG" | sed 's|<title>0.11.10</title>|<title>x</title>|')" > "$L/appcast.xml"
    run_sign --rotate-transition "$L/appcast.xml" "$FIX/new/RubisMusic-0.11.11.dmg"
    refused "a key rotation release adds exactly one new top item"
}

@test "T1: refuses without a DMG" {
    t1_scene
    run_sign --rotate-transition
    refused "a new release needs its DMG"
}

@test "T1: refuses an enclosure signed by the new key" {
    scene "$NEW_PUB" "$OLD"; record transition "$OLD_PUB" "$NEW_PUB" "$OLD" "$NEW" 42 "$DIGEST"; commit_record; new_release new "$NEW"
    run_sign --rotate-transition "$L/appcast.xml" "$DMG"
    refused "top item signature does not match"
}

@test "T1: refuses an app that carries the old key" {
    scene "$NEW_PUB" "$OLD"; record transition "$OLD_PUB" "$NEW_PUB" "$OLD" "$NEW" 42 "$DIGEST"; commit_record; new_release old "$OLD"
    run_sign --rotate-transition "$L/appcast.xml" "$DMG"
    refused "the app inside RubisMusic-0.11.11.dmg does not carry newPublicKey of the rotation record"
}

@test "T1: refuses a wrong bundle id" {
    scene "$NEW_PUB" "$OLD"; record transition "$OLD_PUB" "$NEW_PUB" "$OLD" "$NEW" 42 "$DIGEST"; commit_record; new_release wrongid "$OLD"
    run_sign --rotate-transition "$L/appcast.xml" "$DMG"
    refused "the app inside RubisMusic-0.11.11.dmg is com.example.other, not com.dikairos.escapement"
}

# ---------------------------------------------------------------- T2

@test "T2: a fully correct cutover (no oldAccount) stops exactly at the Developer ID check" {
    t2_scene
    run_sign --rotate-cutover "$L/appcast.xml" "$DMG"
    refused "RubisMusic-0.11.11.dmg is not signed with the Developer ID of team TA24A89R8H"
}

@test "T2: refuses a transition record" {
    scene "$NEW_PUB" "$OLD"; record transition "$OLD_PUB" "$NEW_PUB" "$OLD" "$NEW" 42 "$DIGEST"; commit_record; new_release new "$NEW"
    run_sign --rotate-cutover "$L/appcast.xml" "$DMG"
    refused "the rotation record is for phase 'transition', not cutover"
}

@test "T2: refuses an uncommitted record" {
    scene "$NEW_PUB" "$OLD"; record cutover "$OLD_PUB" "$NEW_PUB" - "$NEW" 42 "$DIGEST"; new_release new "$NEW"
    run_sign --rotate-cutover "$L/appcast.xml" "$DMG"
    refused "Tools/key-rotation.plist is not committed"
}

@test "T2: refuses a record modified after the commit" {
    t2_scene
    record cutover "$OLD_PUB" "$NEW_PUB" - "$NEW" 42 "$(printf '0%.0s' {1..64})"
    run_sign --rotate-cutover "$L/appcast.xml" "$DMG"
    refused "Tools/key-rotation.plist differs from the committed one"
}

@test "T2: refuses equal old and new keys" {
    scene "$NEW_PUB" "$OLD"; record cutover "$NEW_PUB" "$NEW_PUB" - "$NEW" 42 "$DIGEST"; commit_record; new_release new "$NEW"
    run_sign --rotate-cutover "$L/appcast.xml" "$DMG"
    refused "the rotation record has the same old and new key"
}

@test "T2: refuses a repo SUPublicEDKey that is not the new key" {
    scene "$OLD_PUB" "$OLD"; record cutover "$OLD_PUB" "$NEW_PUB" - "$NEW" 42 "$DIGEST"; commit_record; new_release new "$NEW"
    run_sign --rotate-cutover "$L/appcast.xml" "$DMG"
    refused "SUPublicEDKey in App/Info.plist is not newPublicKey"
}

@test "T2: refuses a new account whose key is not newPublicKey" {
    scene "$NEW_PUB" "$OLD"; record cutover "$OLD_PUB" "$NEW_PUB" - "$OTHER" 42 "$DIGEST"; commit_record; new_release new "$NEW"
    run_sign --rotate-cutover "$L/appcast.xml" "$DMG"
    refused "keychain key of account $OTHER is not newPublicKey"
}

@test "T2: refuses a previous feed that is not the one of the record" {
    scene "$NEW_PUB" "$OLD"; record cutover "$OLD_PUB" "$NEW_PUB" - "$NEW" 42 "$(printf '0%.0s' {1..64})"; commit_record; new_release new "$NEW"
    run_sign --rotate-cutover "$L/appcast.xml" "$DMG"
    refused "the committed appcast is not the feed of the rotation record"
}

@test "T2: refuses a previous feed that already verifies with the new key" {
    scene "$NEW_PUB" "$NEW"; record cutover "$OLD_PUB" "$NEW_PUB" - "$NEW" 42 "$DIGEST"; commit_record; new_release new "$NEW"
    run_sign --rotate-cutover "$L/appcast.xml" "$DMG"
    refused "the committed appcast already verifies with account $NEW: nothing to rotate"
}

@test "T2: refuses an unsigned previous feed" {
    scene "$NEW_PUB" unsigned; record cutover "$OLD_PUB" "$NEW_PUB" - "$NEW" 42 "$DIGEST"; commit_record; new_release new "$NEW"
    run_sign --rotate-cutover "$L/appcast.xml" "$DMG"
    refused "the committed appcast is unsigned: a cutover continues a feed signed with the old key"
}

@test "T2: refuses a top build that is not the record's" {
    scene "$NEW_PUB" "$OLD"; record cutover "$OLD_PUB" "$NEW_PUB" - "$NEW" 43 "$DIGEST"; commit_record; new_release new "$NEW"
    run_sign --rotate-cutover "$L/appcast.xml" "$DMG"
    refused "top item build 42 is not the build 43 of the rotation record"
}

@test "T2: refuses without a DMG" {
    t2_scene
    run_sign --rotate-cutover
    refused "a new release needs its DMG"
}

@test "T2: refuses an enclosure signed by the old key" {
    scene "$NEW_PUB" "$OLD"; record cutover "$OLD_PUB" "$NEW_PUB" - "$NEW" 42 "$DIGEST"; commit_record; new_release new "$OLD"
    run_sign --rotate-cutover "$L/appcast.xml" "$DMG"
    refused "top item signature does not match"
}

@test "T2: refuses an app that carries the old key" {
    scene "$NEW_PUB" "$OLD"; record cutover "$OLD_PUB" "$NEW_PUB" - "$NEW" 42 "$DIGEST"; commit_record; new_release old "$NEW"
    run_sign --rotate-cutover "$L/appcast.xml" "$DMG"
    refused "the app inside RubisMusic-0.11.11.dmg does not carry newPublicKey of the rotation record"
}

@test "T2: refuses a wrong bundle id" {
    scene "$NEW_PUB" "$OLD"; record cutover "$OLD_PUB" "$NEW_PUB" - "$NEW" 42 "$DIGEST"; commit_record; new_release wrongid "$NEW"
    run_sign --rotate-cutover "$L/appcast.xml" "$DMG"
    refused "the app inside RubisMusic-0.11.11.dmg is com.example.other, not com.dikairos.escapement"
}

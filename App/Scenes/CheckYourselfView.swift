import DesignSystem
import SwiftUI

/// «Check It Yourself»: четыре раздела — как проверить каждое обещание плеера.
/// Простые фразы видны всегда; команды, хосты, места в коде и ключ — приглушённо
/// или под раскрытием, чтобы не пугать тех, кому они не нужны.
struct CheckYourselfView: View {
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Space.xxl) {
                VStack(alignment: .leading, spacing: DS.Space.sm) {
                    DSText(String(localized: "Check It Yourself", table: "CheckYourself"), style: .display, lines: 2)
                        .accessibilityAddTraits(.isHeader)
                    paragraph(
                        String(localized: """
                            Don't take our word for it. Here is how to check what we say. Some checks need \
                            Terminal and are marked for experts.
                            """, table: "CheckYourself"),
                        color: DS.Color.textSecondary)
                }
                musicSection
                onlineSection
                promisesSection
                signedSection
            }
            .padding(DS.Space.xxl)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(DS.Color.bgBase)
    }

    // MARK: - 1 · Музыка

    private var musicSection: some View {
        section(String(localized: "1 · Does the music reach your sound device unchanged", table: "CheckYourself")) {
            paragraph(
                String(localized: """
                    While music plays, an indicator in the playback bar shows the route the sound \
                    takes: the track's bit depth and sample rate (how many times per second the sound is \
                    measured; for example 24/96), whether Rubis \
                    is the only app using your sound device (DAC) (Exclusive) or shares it with other apps (Shared), \
                    and the device's name. If the device runs at a different sample rate than \
                    the track, both are shown.
                    """, table: "CheckYourself"))
            paragraph(
                String(localized: """
                    Click the indicator. In the line “Bit-perfect”, yes means Rubis expects the \
                    sound to arrive exactly as it is stored in the file. No means Rubis can't \
                    confirm that.
                    """, table: "CheckYourself"))
            paragraph(
                String(localized: """
                    In the window that opens, choose Copy receipt to keep a report of that route, \
                    or Save… to save it as a file.
                    """, table: "CheckYourself"))
            paragraph(
                String(localized: """
                    What this doesn't prove: when it can, Rubis signs the report with a key created \
                    on this Mac. The signature lets you check that the text wasn't changed \
                    afterwards. It doesn't show that the app is the genuine Rubis (see section \
                    4), and Rubis can't see what your device does inside.
                    """, table: "CheckYourself"))
            DisclosureGroup {
                VStack(alignment: .leading, spacing: DS.Space.md) {
                    paragraph(
                        String(localized: """
                            The tool we test the player with is inside the app. It plays test files \
                            into a virtual cable (BlackHole) and compares what comes out with \
                            the original, bit for bit. In Terminal, run
                            """, table: "CheckYourself"))
                    command(CheckYourselfContent.verifyPlayerCommand)
                    CopyButton(
                        title: String(localized: "Copy Commands", table: "CheckYourself"), value: CheckYourselfContent.verifyPlayerCommand)
                    paragraph(
                        String(localized: """
                            “24/24 bit-perfect” means all 24 test files came back unchanged. A line \
                            starting with [FAIL] names the file and the reason. This test \
                            doesn't check your own DAC. macOS may ask for microphone access: \
                            the tool listens to the virtual cable, not to a microphone.
                            """, table: "CheckYourself"))
                    paragraph(String(localized: "To check a saved report, run", table: "CheckYourself"))
                    command(CheckYourselfContent.verifyReceiptCommand)
                    CopyButton(
                        title: String(localized: "Copy Receipt Command", table: "CheckYourself"),
                        value: CheckYourselfContent.verifyReceiptCommand)
                    paragraph(
                        String(localized: """
                            “OK” means the text matches the signature and the key printed in the \
                            report. “FAILED” means it doesn't match. “No signature” means the report \
                            has nothing to check, so nothing was verified; that is not a good \
                            result.
                            """, table: "CheckYourself"))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, DS.Space.sm)
            } label: {
                DSText(String(localized: "How to check the player yourself (for experts)", table: "CheckYourself"), style: .headline)
            }
            DisclosureGroup {
                VStack(alignment: .leading, spacing: DS.Space.md) {
                    ForEach(CheckYourselfContent.claims, id: \.claim) { row in
                        claimRow(row.claim, place: row.place)
                    }
                    paragraph(
                        String(localized: "The code is open (MIT): github.com/Di-kairos/Rubis", table: "CheckYourself"),
                        color: DS.Color.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, DS.Space.sm)
            } label: {
                DSText(String(localized: "Where each claim lives in the code (for experts)", table: "CheckYourself"), style: .headline)
            }
        }
    }

    // MARK: - 2 · Сеть

    private var onlineSection: some View {
        section(String(localized: "2 · Where the app goes online", table: "CheckYourself")) {
            paragraph(
                String(localized: """
                    On its own, Rubis only checks for updates and, unless you turn that off, \
                    downloads and installs them. Everything else stays off until you switch \
                    it on. Like any website, each server sees your internet address (IP \
                    address). The Terminal commands shown for experts in section 1 \
                    (brew install, git clone) download software from Homebrew and GitHub and \
                    install an audio driver; they may ask for your Mac password. Rubis does \
                    not run them; skip them unless you know Terminal.
                    """, table: "CheckYourself"))
            ForEach(CheckYourselfContent.connections, id: \.title) { connection in
                connectionRow(connection)
            }
            paragraph(
                String(localized: """
                    Settings → Network lists up to 1,000 of the latest times Rubis went online. \
                    One line may stand for several requests. The log stays on this Mac; Clear \
                    log empties it.
                    """, table: "CheckYourself"))
            Button(String(localized: "Open Network Log", table: "CheckYourself")) {
                // Settings открывается на той вкладке, что записана в настройках.
                UserDefaults.standard.set(
                    SettingsTab.network.rawValue, forKey: SettingsKey.settingsTab)
                openSettings()
            }
        }
    }

    // MARK: - 3 · Чего не обещаем

    private var promisesSection: some View {
        section(String(localized: "3 · What we don't promise", table: "CheckYourself")) {
            VStack(alignment: .leading, spacing: DS.Space.md) {
                bullet(
                    String(localized: "We answer for the sound only up to your sound device (DAC). Rubis can't check what the device or the amplifier does with it.", table: "CheckYourself")
                )
                bullet(
                    String(localized: "If your device can't play a track at its own sample rate (how many times per second the sound is measured), Rubis either converts the sound to a rate the device can play or refuses to play the track, as you chose in Settings → Audio. If it refuses, the reason shows under the track's title.", table: "CheckYourself")
                )
                bullet(
                    String(localized: "Album notes come from Wikipedia or an AI model. They can be wrong or made up.", table: "CheckYourself"))
                bullet(
                    String(localized: "Rubis doesn't back up your music or its library. If a file disappears, its line in the library is dimmed; Rubis can't bring the file back.", table: "CheckYourself")
                )
                bullet(
                    String(localized: "Rubis doesn't edit track information (tags), copy CDs to your Mac or convert files.", table: "CheckYourself")
                )
                bullet(
                    String(localized: "The network log shows only what Rubis itself recorded. It doesn't block connections.", table: "CheckYourself")
                )
                bullet(
                    String(localized: "Access keys for album notes and your server password are kept in your Mac's protected storage (Keychain). Rubis deletes them from there when you clear the key or remove the server. It doesn't copy them to other devices or back them up.", table: "CheckYourself")
                )
            }
        }
    }

    // MARK: - 4 · Подпись

    private var signedSection: some View {
        section(String(localized: "4 · Who signed the app", table: "CheckYourself")) {
            paragraph(
                String(localized: """
                    Apple knows who we are (Developer ID), and we submit our releases to Apple to be \
                    checked for known harmful software (notarization). We also sign every update \
                    and the list of updates with our own key; Rubis checks those signatures \
                    before updating.
                    """, table: "CheckYourself"))
            paragraph(
                String(localized: """
                    The check for experts below examines the copy of Rubis Music installed on this \
                    Mac. It shows who signed that copy and whether Apple accepts it. It prints \
                    the version number but compares it with nothing, so it does not show that \
                    this is the newest version.
                    """, table: "CheckYourself"))
            paragraph(
                String(localized: """
                    The update key is kept on one of our Macs. If we lose it, automatic updates \
                    may pause; the expert section below says what then.
                    """, table: "CheckYourself"))
            paragraph(
                String(localized: """
                    A signature only shows that whoever holds the update key signed the update. If \
                    the key were stolen, a bad update signed with it would still pass Rubis's \
                    check, and unless you turn off automatic installing in Settings → General \
                    → Updates, Rubis would install it by itself. Rubis can't yet cancel a \
                    stolen key on its own, and we haven't published a procedure for that \
                    case yet.
                    """, table: "CheckYourself"))
            paragraph(
                String(localized: """
                    Nothing on this screen can show whether your copy is the newest release. That \
                    alone is not a sign of trouble. To see whether a newer version exists, \
                    use Check now in Settings → General → Updates. A check that says it could not run, or \
                    “No signature”, is not a good result: it shows nothing either way.
                    """, table: "CheckYourself"))
            paragraph(
                String(localized: """
                    If a check could not download something, check your internet connection and \
                    try once more. Do not keep repeating a failed check until it passes. \
                    What a failure means depends on the check.
                    """, table: "CheckYourself"))
            paragraph(
                String(localized: """
                    If the report check says FAILED, the report's text does not match its \
                    signature: do not rely on that report. If the player test prints a line \
                    starting with [FAIL], the player did not pass that test on this Mac. \
                    Neither of these, on its own, shows that the app was replaced.
                    """, table: "CheckYourself"))
            paragraph(
                String(localized: """
                    If the check of the app's signature (for experts) prints an error other than \
                    “No such file”, this copy did not pass: do not install anything from the \
                    place you got it.
                    """, table: "CheckYourself"))
            paragraph(
                String(localized: """
                    To report it, open github.com/Di-kairos/Rubis, choose Issues, and describe \
                    what happened. It may take us a while to reply.
                    """, table: "CheckYourself"))
            paragraph(
                String(localized: """
                    There is no simple way yet for you to check a downloaded Rubis installer against this \
                    key. We plan to add one.
                    """, table: "CheckYourself"))
            VStack(alignment: .leading, spacing: DS.Space.sm) {
                paragraph(
                    String(localized: """
                        Public key for checking updates (for experts). It is read from the app that is \
                        running now, and a fake app could show a different key, so it can't prove \
                        the app is genuine:
                        """, table: "CheckYourself"), color: DS.Color.textSecondary)
                DSText(
                    CheckYourselfContent.updateKey, style: .numeric, color: DS.Color.textSecondary,
                    lines: 3
                )
                .textSelection(.enabled)
                CopyButton(title: String(localized: "Copy Key", table: "CheckYourself"), value: CheckYourselfContent.updateKey)
                    .disabled(!CheckYourselfContent.hasUpdateKey)
            }
            .accessibilityElement(children: .contain)
            DisclosureGroup {
                VStack(alignment: .leading, spacing: DS.Space.md) {
                    command(CheckYourselfContent.verifyAppCommand)
                    CopyButton(
                        title: String(localized: "Copy Check Command", table: "CheckYourself"), value: CheckYourselfContent.verifyAppCommand)
                    paragraph(
                        String(localized: """
                            If the app isn't in Applications, change the path after A=. “No such \
                            file” means the app wasn't found, so nothing was checked; that is \
                            not a good result, but it doesn't mean the app is fake. Any other \
                            error means this copy did not pass.
                            """, table: "CheckYourself"))
                    paragraph(
                        String(localized: """
                            If Rubis can't verify the signature of the update list for 20 days \
                            after the first failure, it may offer an update for you to \
                            approve by hand. The update itself still has to pass \
                            verification: normally the key built into this copy; if that key \
                            was lost, the same team's Developer ID and a new key.
                            """, table: "CheckYourself"))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, DS.Space.sm)
            } label: {
                DSText(String(localized: "How to check the app's signature (for experts)", table: "CheckYourself"), style: .headline)
            }
        }
    }

    // MARK: - Кирпичики

    private func section<Content: View>(
        _ title: String, @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.lg) {
            DSText(title, style: .title, lines: 3)
                .accessibilityAddTraits(.isHeader)
            content()
        }
    }

    /// Обычная фраза: переносится, не обрезается.
    private func paragraph(_ text: String, color: SwiftUI.Color = DS.Color.textPrimary)
        -> some View
    {
        DSText(text, style: .body, color: color, lines: 30)
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: DS.Space.sm) {
            DSText("—", color: DS.Color.textMuted).accessibilityHidden(true)
            paragraph(text)
        }
        .accessibilityElement(children: .combine)
    }

    /// Команда: моноширинная, выделяемая, приглушённая.
    private func command(_ text: String) -> some View {
        DSText(text, style: .numeric, color: DS.Color.textSecondary, lines: 30)
            .textSelection(.enabled)
            .padding(DS.Space.sm)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DS.Color.bgRaised)
            .clipShape(RoundedRectangle(cornerRadius: DS.Radius.small))
    }

    /// Соединение: понятное пояснение — основным цветом, хосты — приглушённо.
    private func connectionRow(_ connection: AppConnection) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.xs) {
            DSText(connection.title, style: .headline)
                .accessibilityAddTraits(.isHeader)
            paragraph(connection.when)
            if !connection.hosts.isEmpty {
                DSText(
                    connection.hosts.joined(separator: ", "), style: .numeric,
                    color: DS.Color.textSecondary, lines: 6
                )
                .textSelection(.enabled)
            }
            if let note = connection.hostsNote {
                paragraph(note, color: DS.Color.textSecondary)
            }
        }
    }

    private func claimRow(_ claim: String, place: String) -> some View {
        HStack(alignment: .top, spacing: DS.Space.lg) {
            paragraph(claim).frame(maxWidth: .infinity, alignment: .leading)
            DSText(place, style: .numeric, color: DS.Color.textMuted, lines: 6)
                .textSelection(.enabled)
                // ASSUMPTION: ширина колонки «место в коде» — под самую длинную
                // строку таблицы; токена ширины колонок в DesignSystem нет.
                .frame(width: 256, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview("CheckYourselfView — dark") {
    CheckYourselfView()
        .frame(width: 580, height: 720)
        .preferredColorScheme(.dark)
}

#Preview("CheckYourselfView — light") {
    CheckYourselfView()
        .frame(width: 580, height: 720)
        .preferredColorScheme(.light)
}

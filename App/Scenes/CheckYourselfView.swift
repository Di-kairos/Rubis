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
                    DSText("Check It Yourself", style: .display, lines: 2)
                        .accessibilityAddTraits(.isHeader)
                    paragraph(
                        "Don't take our word for it. Here's how to check every promise we make.",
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
        section("1 · Does the music reach your sound device unchanged") {
            paragraph(
                "While music plays, the small label in the playback bar shows the route the "
                    + "sound takes: the track's format, whether Rubis has your sound device (DAC) "
                    + "to itself (Exclusive) or shares it with other apps (Shared), and the "
                    + "device's name. If the device plays at a different sample rate than the "
                    + "track, both are shown.")
            paragraph(
                "The label lights up only when nothing changes the sound on the way. Click it: "
                    + "the line “Bit-perfect” says yes or no. Bit-perfect means the sound arrives "
                    + "exactly as it is stored in the file.")
            paragraph(
                "Click the label, then Copy receipt or Save… to keep a record of that route.")
            paragraph(
                "What this doesn't prove: the record carries a digital seal made on this Mac. "
                    + "The seal shows the record wasn't changed after it was saved. It doesn't "
                    + "show that the app is the genuine Rubis (see section 4), and Rubis can't "
                    + "see what your device does inside.")
            DisclosureGroup {
                VStack(alignment: .leading, spacing: DS.Space.md) {
                    paragraph(
                        "The tool we test the player with is inside the app. It plays test files "
                            + "into a virtual cable (BlackHole) and compares what comes out with "
                            + "the original, bit for bit. In Terminal, run")
                    command(CheckYourselfContent.verifyPlayerCommand)
                    CopyButton(
                        title: "Copy Commands", value: CheckYourselfContent.verifyPlayerCommand)
                    paragraph(
                        "A pass ends with “24/24 bit-perfect”. A line starting with FAIL means "
                            + "the player changed the sound of that file. macOS may ask for "
                            + "microphone access: the tool listens to the virtual cable, not to a "
                            + "microphone.")
                    paragraph("To check a saved receipt, run")
                    command(CheckYourselfContent.verifyReceiptCommand)
                    CopyButton(
                        title: "Copy Receipt Command",
                        value: CheckYourselfContent.verifyReceiptCommand)
                    paragraph(
                        "“OK” means the text wasn't edited after it was signed. “FAILED” means "
                            + "it was edited, or it isn't a receipt.")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, DS.Space.sm)
            } label: {
                DSText("How to check the player yourself (for experts)", style: .headline)
            }
            DisclosureGroup {
                VStack(alignment: .leading, spacing: DS.Space.md) {
                    ForEach(CheckYourselfContent.claims, id: \.claim) { row in
                        claimRow(row.claim, place: row.place)
                    }
                    paragraph(
                        "The code is open (MIT): github.com/Di-kairos/Rubis",
                        color: DS.Color.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, DS.Space.sm)
            } label: {
                DSText("Where each claim lives in the code (for experts)", style: .headline)
            }
        }
    }

    // MARK: - 2 · Сеть

    private var onlineSection: some View {
        section("2 · Where the app goes online") {
            paragraph(
                "On its own, only to check for updates. Everything else stays off until you "
                    + "switch it on. Nothing about your Mac or your music library is sent. Like "
                    + "any website, each server sees your internet address (IP address).")
            ForEach(CheckYourselfContent.connections, id: \.title) { connection in
                connectionRow(connection)
            }
            paragraph(
                "Settings → Network keeps a list of the last 1,000 times Rubis went online, as "
                    + "far as Rubis recorded them. The list stays on this Mac; Clear log "
                    + "empties it.")
            Button("Open Network Log") {
                // Settings открывается на той вкладке, что записана в настройках.
                UserDefaults.standard.set(
                    SettingsTab.network.rawValue, forKey: SettingsKey.settingsTab)
                openSettings()
            }
        }
    }

    // MARK: - 3 · Чего не обещаем

    private var promisesSection: some View {
        section("3 · What we don't promise") {
            VStack(alignment: .leading, spacing: DS.Space.md) {
                bullet(
                    "We answer for the sound only up to your sound device (DAC). What the device and the amplifier do after that is up to them."
                )
                bullet(
                    "If your device can't play a track's sample rate, Rubis does what you chose in Settings → Audio: uses the nearest rate, converts the sound, or doesn't play the track. The label shows which."
                )
                bullet(
                    "Album notes come from Wikipedia or an AI model. They can be wrong or made up.")
                bullet(
                    "Rubis doesn't back up your music or its library. A file that disappears is greyed out, not restored."
                )
                bullet("Rubis doesn't edit tags, rip CDs or convert files.")
                bullet(
                    "The network log shows only what Rubis itself recorded. It isn't a firewall.")
                bullet(
                    "Access keys for album notes and your server password are kept in your Mac's protected storage (Keychain). Removing them in Settings deletes them. Rubis doesn't sync them or back them up."
                )
            }
        }
    }

    // MARK: - 4 · Подпись

    private var signedSection: some View {
        section("4 · Who signed the app") {
            paragraph(
                "Apple has checked Rubis and confirms it comes from us (Developer ID, "
                    + "notarization). Every update also carries our own digital seal, and Rubis "
                    + "refuses an update, or a list of updates, without it.")
            paragraph(
                "The seal's key is kept on one Mac. If we lose it, updates pause for about 20 "
                    + "days; after that Rubis offers the next version and you confirm it "
                    + "yourself. If it is stolen, we will say so on the Rubis releases page.")
            paragraph(
                "There is no simple way yet to check a downloaded Rubis installer against this "
                    + "key. We plan to add one.")
            VStack(alignment: .leading, spacing: DS.Space.sm) {
                paragraph(
                    "The public key of our seal (for experts):", color: DS.Color.textSecondary)
                DSText(
                    CheckYourselfContent.updateKey, style: .numeric, color: DS.Color.textSecondary,
                    lines: 3
                )
                .textSelection(.enabled)
                CopyButton(title: "Copy Key", value: CheckYourselfContent.updateKey)
            }
            .accessibilityElement(children: .contain)
            DisclosureGroup {
                VStack(alignment: .leading, spacing: DS.Space.md) {
                    command(CheckYourselfContent.verifyAppCommand)
                    CopyButton(
                        title: "Copy Check Command", value: CheckYourselfContent.verifyAppCommand)
                    paragraph(
                        "If the app isn't in Applications, change the path after A=. “No such "
                            + "file” means the app wasn't found, not that it's fake; any other "
                            + "error means the check failed.")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, DS.Space.sm)
            } label: {
                DSText("How to check the app's signature (for experts)", style: .headline)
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
        .accessibilityElement(children: .combine)
    }

    private func claimRow(_ claim: String, place: String) -> some View {
        HStack(alignment: .top, spacing: DS.Space.lg) {
            paragraph(claim).frame(maxWidth: .infinity, alignment: .leading)
            DSText(place, style: .numeric, color: DS.Color.textMuted, lines: 6)
                .textSelection(.enabled)
                // ASSUMPTION: ширина колонки «место в коде» — под самую длинную
                // строку таблицы; токена ширины колонок в DesignSystem нет.
                .frame(width: 210, alignment: .leading)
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

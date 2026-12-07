import SwiftUI
import AppKit
import AssetrackerCore

/// The Settings window (⌘,). Native tabs and grouped forms give it the system Liquid Glass look.
struct SettingsView: View {
    let portfolioURL: URL
    let cacheURL: URL

    var body: some View {
        TabView {
            Tab("General", systemImage: "gearshape") {
                GeneralSettings()
            }
            Tab("Data", systemImage: "externaldrive") {
                DataSettings(portfolioURL: portfolioURL, cacheURL: cacheURL)
            }
        }
        .frame(width: 500)
    }
}

private struct GeneralSettings: View {
    @AppStorage(SettingsKey.autoRefreshMinutes) private var autoRefresh = RefreshInterval.default
    @AppStorage(SettingsKey.refreshTradingHoursOnly) private var tradingHoursOnly = true
    @AppStorage(SettingsKey.upColor) private var upColor = UpColor.default
    @AppStorage(SettingsKey.hideAmounts) private var hideAmounts = false

    var body: some View {
        Form {
            Section {
                Picker("Auto refresh", selection: $autoRefresh) {
                    ForEach(RefreshInterval.allCases) { Text($0.title).tag($0) }
                }
                .accessibilityIdentifier("autoRefresh")
                Toggle("Only during trading hours", isOn: $tradingHoursOnly)
                    .disabled(autoRefresh == .off)
                    .accessibilityIdentifier("tradingHoursOnly")
            } header: {
                Text("Prices")
            } footer: {
                Text("Trading hours are Monday to Friday, 9:15–11:30 and 13:00–15:05 Beijing time. Prices also refresh on launch, when holdings change, and with ⌘R.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("Appearance") {
                Picker("Gain / loss colors", selection: $upColor) {
                    ForEach(UpColor.allCases) { c in
                        HStack(spacing: 8) {
                            Text(c.title)
                            ColorChip(text: "+1.23%", color: c == .red ? .red : .green)
                            ColorChip(text: "−1.23%", color: c == .red ? .green : .red)
                        }
                        .tag(c)
                    }
                }
                .pickerStyle(.radioGroup)
                .accessibilityIdentifier("upColor")
            }

            Section {
                Toggle("Hide amounts", isOn: $hideAmounts)
                    .accessibilityIdentifier("hideAmountsSetting")
            } header: {
                Text("Privacy")
            } footer: {
                Text("Blurs money amounts and quantities. Percentages, prices and colors stay visible. Also in the toolbar and with ⇧⌘H.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct ColorChip: View {
    let text: String
    let color: Color
    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(color.opacity(0.14), in: Capsule())
    }
}

private struct DataSettings: View {
    let portfolioURL: URL
    let cacheURL: URL

    var body: some View {
        Form {
            Section {
                FileRow(title: "Portfolio", url: portfolioURL, id: "portfolioFile")
            } footer: {
                Text("Your holdings, purchases and DCA plans. Back up this file to keep your data.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Section {
                FileRow(title: "Market data cache", url: cacheURL, id: "cacheFile")
            } footer: {
                Text("Cached quotes and daily prices. Safe to delete while the app is closed; it is rebuilt on demand.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct FileRow: View {
    let title: String
    let url: URL
    let id: String

    var body: some View {
        LabeledContent {
            Button("Show in Finder") { reveal() }
                .accessibilityIdentifier(id + "Reveal")
        } label: {
            Text(title)
            Text(url.path(percentEncoded: false).replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                .font(.caption.monospaced())
                .textSelection(.enabled)
                .lineLimit(2)
                .truncationMode(.middle)
                .accessibilityIdentifier(id + "Path")
        }
    }

    private func reveal() {
        if FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            NSWorkspace.shared.open(url.deletingLastPathComponent())
        }
    }
}

import LinkMedicKit
import SwiftUI

struct OutageTimelineView: View {
    @Bindable var store: WatchdogStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        List {
            if store.isSimulatedData {
                Section {
                    SampleDataNotice(detail: "Turn off the simulator under Hardware to see real outages.")
                }
                .listRowBackground(TelemetryTheme.signalBackup.opacity(0.12))
            }

            Section {
                HStack(spacing: 16) {
                    statBlock(title: "Freezes", value: "\(store.outages.count)", tint: .primary)
                    Divider()
                    statBlock(
                        title: "Downtime",
                        value: String(format: "%.1f min", store.currentDossier.totalDowntimeMinutes),
                        tint: TelemetryTheme.signalFreeze
                    )
                    Divider()
                    statBlock(
                        title: "Auto-cycled",
                        value: "\(store.currentDossier.autoRecoveredCount)",
                        tint: TelemetryTheme.signalCobalt
                    )
                }
                .padding(.vertical, 8)
            } header: {
                Text("Summary")
                    .foregroundStyle(TelemetryTheme.textSecondary)
            }
            .listRowBackground(TelemetryTheme.surface)

            Section {
                if store.outages.isEmpty {
                    ContentUnavailableView(
                        "No freezes logged yet",
                        systemImage: "checkmark.shield",
                        description: Text("When LinkMedic detects a silent bridge-mode freeze, every UTC timestamp, carrier reading, and recovery proof appears here.")
                    )
                } else {
                    ForEach(store.outages) { outage in
                        VStack(alignment: .leading, spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(alignment: .firstTextBaseline) {
                                    Text(outage.startedAt.formatted(date: .abbreviated, time: .shortened))
                                        .font(.headline.monospacedDigit())
                                    Spacer(minLength: 8)
                                    Text(outage.durationFormatted)
                                        .font(.headline.monospacedDigit())
                                        .foregroundStyle(TelemetryTheme.signalFreeze)
                                }
                                Text(outage.id)
                                    .font(.footnote.monospacedDigit())
                                    .foregroundStyle(TelemetryTheme.textSecondary)
                            }

                            HStack(spacing: 12) {
                                proofLabel(
                                    text: outage.carrierStayedUp ? "Carrier up" : "Carrier down",
                                    color: TelemetryTheme.textSecondary
                                )
                                proofLabel(
                                    text: outage.dnsStayedGreen ? "DNS green" : "DNS failed",
                                    color: outage.dnsStayedGreen ? TelemetryTheme.signalOK : TelemetryTheme.textSecondary
                                )
                                if outage.backupHeldTraffic {
                                    proofLabel(text: "\(outage.backupLabel) held", color: TelemetryTheme.signalBackup)
                                }
                                if outage.plugCycled {
                                    proofLabel(text: (outage.plugDryRun ?? false) ? "Dry run" : "Plug cycled", color: TelemetryTheme.signalCobalt)
                                }
                            }

                            Text(outage.recoveryNote)
                                .font(.subheadline)
                                .foregroundStyle(TelemetryTheme.textSecondary)
                        }
                        .padding(.vertical, 8)
                    }
                }
            } header: {
                Text("Incidents")
                    .foregroundStyle(TelemetryTheme.textSecondary)
            }
            .listRowBackground(TelemetryTheme.surface)
        }
        .animation(reduceMotion ? nil : .snappy, value: store.outages.count)
        .scrollContentBackground(.hidden)
        .background(TelemetryTheme.ground)
        .navigationTitle("Outages")
    }

    private func statBlock(title: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.footnote)
                .foregroundStyle(TelemetryTheme.textSecondary)
            Text(value)
                .font(.title3.weight(.semibold).monospacedDigit())
                .foregroundStyle(tint)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func proofLabel(text: String, color: Color) -> some View {
        Text(text)
            .font(.footnote.weight(.medium))
            .foregroundStyle(color)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
    }
}

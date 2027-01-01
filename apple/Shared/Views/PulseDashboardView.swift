import LinkMedicKit
import SwiftUI

struct PulseDashboardView: View {
    @Bindable var store: WatchdogStore
    @State private var showCycleConfirm = false
    @State private var cycleAlertMessage: String?
    @State private var showCycleAlert = false

    private var accentColor: Color {
        TelemetryTheme.color(for: store.state)
    }

    private var isRecoveringOnBackup: Bool {
        store.snapshot.activeWAN == "backup" && !store.snapshot.primaryCarrierUp
    }

    private var activeRouteValue: String {
        if store.snapshot.activeWAN == "backup" {
            return store.profile.isp.backupLabel
        }
        if !store.snapshot.tcpHealthy {
            return "\(store.profile.isp.provider) · no traffic"
        }
        return store.profile.isp.provider
    }

    private var activeRouteTint: Color {
        if store.snapshot.activeWAN == "backup" {
            return TelemetryTheme.signalBackup
        }
        return store.snapshot.tcpHealthy ? TelemetryTheme.signalOK : TelemetryTheme.signalFreeze
    }

    private var passedEndpointCount: Int {
        store.snapshot.endpoints.filter(\.ok).count
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if store.isSyncStale {
                    HStack(spacing: 12) {
                        Image(systemName: "clock.badge.exclamationmark")
                            .foregroundStyle(TelemetryTheme.signalBackup)
                            .accessibilityHidden(true)
                        Text("Waiting for the daemon. This is the last reading.")
                            .font(.footnote)
                            .foregroundStyle(TelemetryTheme.textSecondary)
                        Spacer(minLength: 0)
                        Button("Sync") {
                            Task { _ = await store.syncFromLiveDaemon() }
                        }
                        .font(.subheadline.weight(.semibold))
                        .frame(minWidth: 44, minHeight: 44)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 4)
                    .background(TelemetryTheme.signalBackup.opacity(0.12), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }

                if store.isSimulatedData {
                    SampleDataNotice(detail: "Not your connection. Turn off the simulator under Hardware to see real readings.")
                        .padding(16)
                        .background(TelemetryTheme.signalBackup.opacity(0.12), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }

                heroPulseCard
                dualWANMatrix
                guardedRelayCard
                if store.profile.useOfflineSimulator {
                    simulatorTray
                }
            }
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
            .padding(16)
        }
        .background(TelemetryTheme.ground)
        .navigationTitle("LinkMedic")
        .sensoryFeedback(trigger: store.state) { _, new in
            switch new {
            case .healthy, .cooldownLocked: .success
            case .silentFreeze, .circuitOpen: .error
            case .degraded, .cyclingPlug, .recovering: .warning
            }
        }
        .confirmationDialog(
            "Power-cycle the modem?",
            isPresented: $showCycleConfirm,
            titleVisibility: .visible
        ) {
            Button("Turn off for \(store.profile.hysteresis.plugOffSeconds) seconds", role: .destructive) {
                Task {
                    do {
                        try await store.performGuardedCycle(confirm: true, reason: "Operator manual cycle from LinkMedic app")
                    } catch {
                        cycleAlertMessage = error.localizedDescription
                        showCycleAlert = true
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(store.profile.dryRun ? "Dry run: no real relay will switch. " : "")\(store.profile.plugDriver.displayName) cuts power to \(store.profile.isp.modemModel), and your gateway fails over to \(store.profile.isp.backupLabel).")
        }
        .alert("Safety guard active", isPresented: $showCycleAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(cycleAlertMessage ?? "")
        }
    }

    private var heroPulseCard: some View {
        InstrumentPanel(border: store.state == .healthy ? TelemetryTheme.hairline : accentColor) {
            heroPulse
        }
    }

    private var heroPulse: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(store.profile.siteName)\(store.isSimulatedData ? " · Simulator" : "")")
                        .font(.subheadline)
                        .foregroundStyle(TelemetryTheme.textSecondary)
                    Text(store.state.displayTitle)
                        .font(.title2.weight(.bold))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 12)
                Image(systemName: TelemetryTheme.symbol(for: store.state))
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(accentColor)
                    .frame(width: 48, height: 48)
                    .background(accentColor.opacity(0.12), in: Circle())
                    .accessibilityHidden(true)
            }

            // Live Dual-WAN Heartbeat Waveform
            TelemetryWaveformView(samples: store.samples, state: store.state)
                .frame(height: 72)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(waveformAccessibilitySummary)

            Text(store.lastActionBanner)
                .font(.footnote)
                .foregroundStyle(TelemetryTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            Divider()

            HStack(alignment: .top, spacing: 16) {
                metricCell(
                    label: "Active route",
                    value: activeRouteValue,
                    tint: activeRouteTint
                )
                metricCell(
                    label: store.snapshot.activeWAN == "backup" ? "Via \(store.profile.isp.backupLabel)" : "Probes passed",
                    value: "\(passedEndpointCount)/\(store.snapshot.endpoints.count)",
                    tint: passedEndpointCount > 0
                        ? (store.snapshot.activeWAN == "backup" ? TelemetryTheme.signalBackup : TelemetryTheme.signalOK)
                        : TelemetryTheme.signalFreeze
                )
                metricCell(
                    label: "Cycles in 24h",
                    value: "\(store.cyclesInLast24h)/\(store.profile.hysteresis.maxCyclesPer24h)",
                    tint: .primary
                )
            }
        }
    }

    private var waveformAccessibilitySummary: String {
        if store.snapshot.activeWAN == "backup" {
            return "Backup route active via \(store.profile.isp.backupLabel) at \(store.snapshot.backupLatencyMS) milliseconds while primary modem boots."
        }
        if !store.snapshot.tcpHealthy {
            return "Silent freeze alert: \(passedEndpointCount) of \(store.snapshot.endpoints.count) TCP/TLS checks passed while Ethernet carrier stays up."
        }
        return "Primary WAN healthy at \(store.snapshot.avgLatencyMS) milliseconds, \(passedEndpointCount) of \(store.snapshot.endpoints.count) checks passing."
    }

    private func metricCell(label: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.footnote)
                .foregroundStyle(TelemetryTheme.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(value)
                .font(.headline.monospacedDigit())
                .foregroundStyle(tint)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var dualWANMatrix: some View {
        InstrumentPanel {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Connections")
                        .font(.headline)
                    Spacer()
                    if store.snapshot.isSilentFreeze {
                        Text("Link up, no traffic")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(TelemetryTheme.signalFreeze)
                    } else if isRecoveringOnBackup {
                        Text("Modem booting")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(TelemetryTheme.signalBackup)
                    }
                }

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) {
                        primaryRailCard
                        backupRailCard
                    }
                    VStack(spacing: 12) {
                        primaryRailCard
                        backupRailCard
                    }
                }

                Divider()

                // Individual TCP+TLS endpoint probe rows
                VStack(spacing: 12) {
                    ForEach(store.snapshot.endpoints) { ep in
                        HStack(spacing: 8) {
                            Circle()
                                .fill(ep.ok ? (store.snapshot.activeWAN == "backup" ? TelemetryTheme.signalBackup : TelemetryTheme.signalOK) : TelemetryTheme.signalFreeze)
                                .frame(width: 8, height: 8)
                                .accessibilityHidden(true)
                            Text(ep.endpoint)
                                .font(.subheadline.monospacedDigit())
                            Spacer()
                            if ep.ok {
                                Text(store.snapshot.activeWAN == "backup"
                                    ? "\(store.profile.isp.backupLabel) · \(ep.latencyMS) ms"
                                    : "TLS OK · \(ep.latencyMS) ms")
                                    .font(.subheadline.monospacedDigit())
                                    .foregroundStyle(store.snapshot.activeWAN == "backup" ? TelemetryTheme.signalBackup : TelemetryTheme.signalOK)
                            } else {
                                Text(ep.error ?? "Timeout")
                                    .font(.subheadline)
                                    .foregroundStyle(TelemetryTheme.signalFreeze)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    private var primaryRailCard: some View {
        let tcpLabel: String = if isRecoveringOnBackup {
            "Booting"
        } else if store.snapshot.tcpHealthy {
            "TCP \(store.snapshot.avgLatencyMS) ms"
        } else {
            "No TCP traffic"
        }
        return wanRailCard(
            title: store.profile.isp.provider,
            subtitle: "\(store.profile.isp.primaryIface) · \(store.profile.isp.modemModel)",
            carrierText: store.snapshot.primaryCarrierUp ? "Carrier up" : "Carrier down",
            dnsText: isRecoveringOnBackup ? "Power cycled" : (store.snapshot.primaryDNSOK ? "DNS \(store.snapshot.primaryDNSMS) ms" : "DNS failed"),
            tcpText: tcpLabel,
            isHealthy: store.snapshot.tcpHealthy && store.snapshot.activeWAN == "primary",
            isSilentFreeze: store.snapshot.isSilentFreeze && !isRecoveringOnBackup
        )
    }

    private var backupRailCard: some View {
        wanRailCard(
            title: store.profile.isp.backupLabel,
            subtitle: "\(store.profile.isp.backupIface) · " + (store.snapshot.activeWAN == "backup" ? "Carrying traffic" : "Hot standby"),
            carrierText: store.snapshot.backupHealthy ? "Link ready" : "Offline",
            dnsText: "Latency \(store.snapshot.backupLatencyMS) ms",
            tcpText: store.snapshot.activeWAN == "backup" ? "Failover active" : "Ready",
            isHealthy: store.snapshot.backupHealthy && store.snapshot.activeWAN != "backup",
            isSilentFreeze: false
        )
    }

    private func wanRailCard(
        title: String,
        subtitle: String,
        carrierText: String,
        dnsText: String,
        tcpText: String,
        isHealthy: Bool,
        isSilentFreeze: Bool
    ) -> some View {
        let tint: Color = isSilentFreeze ? TelemetryTheme.signalFreeze : (isHealthy ? TelemetryTheme.signalOK : TelemetryTheme.signalBackup)
        return VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                    Spacer(minLength: 0)
                    Circle().fill(tint).frame(width: 8, height: 8).accessibilityHidden(true)
                }
                Text(subtitle)
                    .font(.footnote)
                    .foregroundStyle(TelemetryTheme.textSecondary)
                    .truncationMode(.middle)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(carrierText).foregroundStyle(TelemetryTheme.textSecondary)
                Text(dnsText).foregroundStyle(TelemetryTheme.textSecondary)
                Text(tcpText).fontWeight(.semibold).foregroundStyle(tint)
            }
            .font(.footnote.monospacedDigit())
        }
        .lineLimit(1)
        .minimumScaleFactor(0.85)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(TelemetryTheme.inset, in: RoundedRectangle(cornerRadius: TelemetryRadius.inner, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private var guardedRelayCard: some View {
        InstrumentPanel {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Auto-cycle \(store.profile.armed ? "armed" : "off")")
                            .font(.headline)
                        Text("\(store.profile.plugName) · \(store.profile.dryRun ? "Dry run" : "Live")")
                            .font(.subheadline)
                            .foregroundStyle(TelemetryTheme.textSecondary)
                    }
                    Spacer()
                    Toggle("Auto-cycle", isOn: Binding(
                        get: { store.profile.armed },
                        set: { newVal in
                            Task { await store.setArmedRemote(newVal) }
                        }
                    ))
                    .labelsHidden()
                    .disabled(store.isActionPending)
                    .tint(TelemetryTheme.actionFill)
                    .accessibilityLabel("Auto-cycle")
                }

                HStack(spacing: 8) {
                    safetyBadge(title: "Threshold", value: "\(store.profile.hysteresis.stuckThreshold) fails")
                    safetyBadge(title: "Hold-down", value: "\(store.profile.hysteresis.backupHoldDownMins) min")
                    safetyBadge(title: "Cooldown", value: "\(store.profile.hysteresis.cycleCooldownMins) min")
                }

                Button {
                    showCycleConfirm = true
                } label: {
                    HStack(spacing: 8) {
                        if store.isActionPending {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: "power.circle.fill")
                        }
                        Text(store.isActionPending ? "Sending…" : "Power-Cycle Modem")
                            .fontWeight(.semibold)
                    }
                    .frame(maxWidth: .infinity)
                }
                .disabled(store.isActionPending)
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .tint(TelemetryTheme.actionFill)
            }
        }
    }

    private func safetyBadge(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.footnote)
                .foregroundStyle(TelemetryTheme.textSecondary)
            Text(value)
                .font(.subheadline.weight(.semibold).monospacedDigit())
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(TelemetryTheme.inset, in: RoundedRectangle(cornerRadius: TelemetryRadius.inner, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private var simulatorTray: some View {
        InstrumentPanel {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Simulator")
                        .font(.headline)
                    Text("Rehearse a silent freeze, the failover and the recovery. No real plug is called.")
                        .font(.subheadline)
                        .foregroundStyle(TelemetryTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(spacing: 8) {
                    simulatorButtons
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }
        }
    }

    @ViewBuilder
    private var simulatorButtons: some View {
        simulatorButton("Freeze") { store.triggerSilentFreezeDemoStep() }
            .tint(TelemetryTheme.signalFreeze)
        simulatorButton("Recover") { store.completeRecoveryDemo() }
            .tint(TelemetryTheme.signalOK)
        simulatorButton("Reset") { store.resetToHealthy() }
    }

    private func simulatorButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.snappy, action)
        } label: {
            Text(title)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
        }
    }
}

struct TelemetryWaveformView: View {
    let samples: [TelemetrySample]
    let state: WatchdogState

    var body: some View {
        Canvas { ctx, size in
            guard samples.count > 1 else { return }
            let insetX: CGFloat = 6
            let plotW = max(1, size.width - insetX * 2)

            // Chart-recorder paper: square grid, legible in both color schemes
            let cell: CGFloat = 11
            var grid = Path()
            for x in stride(from: cell, to: size.width, by: cell) {
                grid.move(to: CGPoint(x: x, y: 0))
                grid.addLine(to: CGPoint(x: x, y: size.height))
            }
            for y in stride(from: cell, to: size.height, by: cell) {
                grid.move(to: CGPoint(x: 0, y: y))
                grid.addLine(to: CGPoint(x: size.width, y: y))
            }
            ctx.stroke(grid, with: .color(TelemetryTheme.chartGrid), lineWidth: 0.5)

            let stepX = plotW / CGFloat(samples.count - 1)
            for i in 1..<samples.count {
                let prev = samples[i - 1]
                let curr = samples[i]
                let x1 = insetX + CGFloat(i - 1) * stepX
                let x2 = insetX + CGFloat(i) * stepX
                let y1 = yPos(for: prev, height: size.height)
                let y2 = yPos(for: curr, height: size.height)

                var seg = Path()
                seg.move(to: CGPoint(x: x1, y: y1))
                seg.addLine(to: CGPoint(x: x2, y: y2))

                let isFreezeSeg = !curr.primaryOK && !curr.onBackup
                let segColor: Color = if curr.onBackup {
                    TelemetryTheme.signalBackup
                } else if isFreezeSeg {
                    TelemetryTheme.signalFreeze
                } else {
                    TelemetryTheme.signalOK
                }
                // Dash freeze segments so freeze vs backup differs by pattern as well as hue.
                let style = StrokeStyle(
                    lineWidth: 2.6,
                    lineCap: .round,
                    lineJoin: .round,
                    dash: isFreezeSeg ? [6, 5] : []
                )
                ctx.stroke(seg, with: .color(segColor), style: style)
            }

            // Terminal pulse dot inset inside plot bounds so it never clips
            if let last = samples.last {
                let pt = CGPoint(x: size.width - insetX, y: yPos(for: last, height: size.height))
                let dotColor = TelemetryTheme.color(for: state)
                ctx.fill(Path(ellipseIn: CGRect(x: pt.x - 4.5, y: pt.y - 4.5, width: 9, height: 9)), with: .color(dotColor))
            }
        }
    }

    private func yPos(for sample: TelemetrySample, height: CGFloat) -> CGFloat {
        if !sample.primaryOK && !sample.onBackup {
            return height * 0.88
        }
        let ms = sample.onBackup ? sample.backupLatencyMS : sample.primaryLatencyMS
        let clamped = min(max(Double(ms), 5), 50)
        let norm = (clamped - 5) / 45.0
        return height * (0.22 + norm * 0.48)
    }
}

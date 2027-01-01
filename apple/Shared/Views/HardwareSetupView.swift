import LinkMedicKit
import SwiftUI

struct HardwareSetupView: View {
    @Bindable var store: WatchdogStore
    let pro: ProStore
    @State private var dryRunOutput: String?
    @AppStorage(AppAppearance.storageKey) private var appearance = AppAppearance.light

    var body: some View {
        Form {
            Group {
                Section("Appearance") {
                    Picker("Appearance", selection: $appearance) {
                        ForEach(AppAppearance.allCases) { mode in
                            Text(mode.label).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }

                Section {
                    Picker("Driver", selection: $store.profile.plugDriver) {
                        ForEach(SmartPlugDriverKind.allCases) { kind in
                            Text(kind.displayName).tag(kind)
                        }
                    }
                    labeledField("Host or IP", text: $store.profile.plugHost, isURL: true)
                    labeledField("Flow or switch ID", text: $store.profile.plugTargetID, technical: true)
                    labeledField("Name", text: $store.profile.plugName)
                } header: {
                    Text("Smart plug")
                } footer: {
                    Text(store.profile.plugDriver.subtitle)
                }

                Section {
                    Toggle("Dry run", isOn: $store.profile.dryRun)
                        .tint(TelemetryTheme.okFill)
                    Toggle("Auto-cycle on a silent freeze", isOn: Binding(
                        get: { store.profile.armed },
                        set: { newVal in Task { await store.setArmedRemote(newVal) } }
                    ))
                    .tint(TelemetryTheme.actionFill)

                    Button("Test the relay in dry run") {
                        dryRunOutput = store.runDryRunPlugTest()
                    }
                    .tint(TelemetryTheme.signalCobalt)
                } header: {
                    Text("Recovery")
                } footer: {
                    Text(dryRunOutput ?? "A dry run never switches the real relay.")
                }

                Section {
                    guardStepper(
                        "Stuck threshold", "\(store.profile.hysteresis.stuckThreshold) ticks",
                        value: $store.profile.hysteresis.stuckThreshold,
                        in: 2...8
                    )
                    guardStepper(
                        "Backup hold-down", "\(store.profile.hysteresis.backupHoldDownMins) min",
                        value: $store.profile.hysteresis.backupHoldDownMins,
                        in: 10...60,
                        step: 5
                    )
                    guardStepper(
                        "Cycle cooldown", "\(store.profile.hysteresis.cycleCooldownMins) min",
                        value: $store.profile.hysteresis.cycleCooldownMins,
                        in: 30...360,
                        step: 15
                    )
                    guardStepper(
                        "Cycles in 24h", "\(store.profile.hysteresis.maxCyclesPer24h)",
                        value: $store.profile.hysteresis.maxCyclesPer24h,
                        in: 1...6
                    )
                    guardStepper(
                        "Power off for", "\(store.profile.hysteresis.plugOffSeconds) s",
                        value: $store.profile.hysteresis.plugOffSeconds,
                        in: 15...90,
                        step: 5
                    )
                } header: {
                    Text("Safety guards")
                } footer: {
                    Text("These limits stop the modem from being restarted in a loop.")
                }

                Section {
                    labeledField("Provider", text: $store.profile.isp.provider)
                    labeledField("Modem model", text: $store.profile.isp.modemModel, technical: true)
                    labeledField("Modem MAC", text: $store.profile.isp.modemMAC, technical: true)
                    labeledField("Account reference", text: $store.profile.isp.accountRef, technical: true)
                    LabeledContent("Monthly fee (EUR)") {
                        TextField("68.50", value: $store.profile.isp.monthlyFeeEUR, format: .number.precision(.fractionLength(2)))
                            .multilineTextAlignment(.trailing)
                            #if os(iOS)
                            .keyboardType(.decimalPad)
                            #endif
                    }
                    Toggle("Bridge mode", isOn: $store.profile.isp.bridgeMode)
                    labeledField("Primary interface", text: $store.profile.isp.primaryIface, technical: true)
                    labeledField("Backup name", text: $store.profile.isp.backupLabel)
                    labeledField("Gateway host", text: $store.profile.unifiGatewayHost, technical: true)
                } header: {
                    Text("Provider and connections")
                } footer: {
                    Text("These details go into the PDF dossier.")
                }

                Section {
                    Toggle("Use the simulator", isOn: $store.profile.useOfflineSimulator)
                    labeledField("linkmedicd URL", text: $store.profile.daemonURL, isURL: true)
                    LabeledContent("API token") {
                        SecureField("Optional on loopback", text: $store.daemonBearerToken)
                            .multilineTextAlignment(.trailing)
                    }
                    Button("Sync now") {
                        Task {
                            _ = await store.syncFromLiveDaemon()
                        }
                    }
                    .tint(TelemetryTheme.signalCobalt)
                } header: {
                    Text("Daemon")
                } footer: {
                    Text(store.liveConnectionStatus)
                }

                ProSettingsSection(
                    name: "LinkMedic",
                    site: URL(string: "https://linkmedic.ichimlabs.com/#pro")!,
                    store: pro
                )
            }
            .listRowBackground(TelemetryTheme.surface)
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background(TelemetryTheme.ground)
        #if os(iOS)
        .scrollDismissesKeyboard(.interactively)
        #endif
        .sensoryFeedback(.selection, trigger: appearance)
        .sensoryFeedback(.success, trigger: dryRunOutput) { $1 != nil }
        .navigationTitle("Hardware")
    }

    private func guardStepper(_ label: String, _ value: String, value binding: Binding<Int>, in range: ClosedRange<Int>, step: Int = 1) -> some View {
        Stepper(value: binding, in: range, step: step) {
            LabeledContent(label) {
                Text(value).monospacedDigit()
            }
        }
    }

    @ViewBuilder
    private func labeledField(_ label: String, text: Binding<String>, isURL: Bool = false, technical: Bool = false) -> some View {
        LabeledContent(label) {
            TextField(label, text: text)
                .multilineTextAlignment(.trailing)
                .autocorrectionDisabled(isURL || technical)
                #if os(iOS)
                .textInputAutocapitalization((isURL || technical) ? .never : .words)
                .keyboardType(isURL ? .URL : .default)
                #endif
        }
    }
}

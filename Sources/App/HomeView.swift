import SwiftUI
import VitalCore

struct HomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(PurchaseStore.self) private var purchases
    @State private var showingUnlock = false

    var body: some View {
        NavigationStack {
            List {
                statusSection
                sendingSection
                Section("Setup") {
                    NavigationLink {
                        DestinationView()
                    } label: {
                        LabeledContent {
                            Text(destinationSummary)
                        } label: {
                            Label("Destination", systemImage: "server.rack")
                        }
                    }
                    NavigationLink {
                        DataTypesView()
                    } label: {
                        LabeledContent {
                            Text("\(model.settings.enabledMetrics.count) of \(HealthCatalog.all.count)")
                        } label: {
                            Label("Health Data", systemImage: "heart.text.square")
                        }
                    }
                    NavigationLink {
                        PreviewView()
                    } label: {
                        Label("Preview What Will Be Sent", systemImage: "eye")
                    }
                }
                Section {
                    NavigationLink {
                        ActivityLogView()
                    } label: {
                        Label("Activity Log", systemImage: "list.bullet.rectangle")
                    }
                    NavigationLink {
                        AboutView()
                    } label: {
                        Label("About Vitalwire", systemImage: "info.circle")
                    }
                }
            }
            .navigationTitle("Vitalwire")
            .refreshable { await model.send(trigger: .manual) }
            .sheet(isPresented: $showingUnlock) {
                NavigationStack { UnlockView(showsClose: true) }
            }
            .fullScreenCover(isPresented: Binding(get: { !model.settings.onboarded }, set: { _ in })) {
                OnboardingView()
            }
        }
    }

    private var destinationSummary: String {
        guard model.settings.destination.isConfigured else { return String(localized: "Not set") }
        return (try? model.settings.destination.validatedURL().host) ?? String(localized: "Check the address")
    }

    private var statusSection: some View {
        Section {
            if !model.settings.destination.isConfigured {
                Label("Set a destination to start sending.", systemImage: "arrow.up.forward.app")
                    .foregroundStyle(.secondary)
            } else {
                LabeledContent("Last Sent") {
                    if let date = model.state.lastSuccess {
                        Text(date, format: .relative(presentation: .named))
                    } else {
                        Text("Not yet")
                    }
                }
                if let problem = model.state.lastProblem {
                    Label(problem, systemImage: "exclamationmark.triangle")
                        .font(.callout)
                        .foregroundStyle(.orange)
                } else if let message = model.message {
                    Text(message)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
        } footer: {
            Text("Health data can't be read while your iPhone is locked, so anything recorded then is sent after you unlock it.")
        }
    }

    private var sendingSection: some View {
        Section {
            Button {
                Task { await model.send(trigger: .manual) }
            } label: {
                HStack {
                    Label("Send Now", systemImage: "paperplane")
                    Spacer()
                    if model.isSending { ProgressView() }
                }
            }
            .disabled(model.isSending || !model.settings.destination.isConfigured)

            Toggle(isOn: Binding(
                get: { purchases.isUnlocked && model.settings.automaticSending },
                set: { on in
                    if on && !purchases.isUnlocked {
                        showingUnlock = true
                    } else {
                        model.settings.automaticSending = on
                    }
                }
            )) {
                Label("Send Automatically", systemImage: "arrow.triangle.2.circlepath")
            }

            Picker(selection: Binding(
                get: { Entitlement.effectiveHistoryDays(model.settings) },
                set: { days in
                    if days > Entitlement.freeHistoryDays && !purchases.isUnlocked {
                        showingUnlock = true
                    } else {
                        model.settings.historyDays = days
                    }
                }
            )) {
                ForEach(Entitlement.historyChoices, id: \.self) { days in
                    Text("^[\(days) day](inflect: true)").tag(days)
                }
            } label: {
                Label("History to Send", systemImage: "clock.arrow.circlepath")
            }
        } footer: {
            if purchases.isUnlocked {
                Text("Vitalwire sends new data in the background as Health updates. Data that hasn't been sent yet is sent back to the chosen number of days.")
            } else {
                Text("The free version sends when you open the app or tap Send Now. Sending automatically and more history come with Automatic Sending.")
            }
        }
    }
}

struct OnboardingView: View {
    @Environment(AppModel.self) private var model
    @State private var asking = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Image(systemName: "heart.text.square.fill")
                    .font(.system(size: 56))
                    .foregroundStyle(.red)
                Text("Send Apple Health to Your Own Server")
                    .font(.largeTitle.bold())
                Text("Vitalwire reads the Health data you choose and sends it as OpenTelemetry (OTLP) metrics to the address you enter, such as an OpenTelemetry Collector, Prometheus or Grafana Cloud.")
                VStack(alignment: .leading, spacing: 12) {
                    Label("Sent only to the destination you set up. Nothing is sent to the developer or anyone else.", systemImage: "lock.shield")
                    Label("Nothing is sent until you enter a destination.", systemImage: "hand.raised")
                    Label("You choose which Health data Vitalwire can read, and can change it in the Health app.", systemImage: "checklist")
                }
                .font(.callout)
                Text("Next, iOS asks which Health data to allow.")
                    .foregroundStyle(.secondary)
            }
            .padding(24)
        }
        .safeAreaInset(edge: .bottom) {
            Button {
                Task {
                    asking = true
                    await model.requestHealthAccess()
                    asking = false
                    model.settings.onboarded = true
                }
            } label: {
                Text("Continue")
                    .bold()
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(asking || !HealthReader.isAvailable)
            .padding(24)
        }
        .interactiveDismissDisabled()
    }
}

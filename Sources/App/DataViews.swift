import SwiftUI
import VitalCore

struct DataTypesView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        List {
            ForEach(HealthGroup.allCases, id: \.self) { group in
                Section(LocalizedStringKey(group.title)) {
                    ForEach(HealthCatalog.all.filter { $0.group == group }) { metric in
                        Toggle(isOn: Binding(
                            get: { model.settings.enabledMetrics.contains(metric.id) },
                            set: { model.setEnabled(metric.id, $0) }
                        )) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(LocalizedStringKey(metric.title))
                                Text(verbatim: metric.metricName)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            Section {
                Toggle("Include the Source", isOn: $model.settings.includeSource)
            } footer: {
                Text("Adds the device or app that recorded each value (such as Apple Watch) as the health.source attribute. Daily totals have no source, because Health combines them.")
            }
            Section {
            } footer: {
                Text("iOS doesn't tell apps which data you allowed. If a type sends nothing, check Settings > Health > Data Access & Devices > Vitalwire.")
            }
        }
        .navigationTitle("Health Data")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct PreviewView: View {
    @State private var items: [SyncEngine.PreviewItem]?
    @State private var problem: String?

    var body: some View {
        List {
            if let problem {
                Label(problem, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            }
            if let items {
                if items.allSatisfy({ $0.points.isEmpty }) {
                    Text("Nothing new to send.")
                        .foregroundStyle(.secondary)
                }
                ForEach(items.filter { !$0.points.isEmpty }) { item in
                    Section {
                        ForEach(Array(item.points.suffix(5).reversed().enumerated()), id: \.offset) { _, point in
                            PointRow(point: point, unit: item.metric.unit)
                        }
                    } header: {
                        HStack {
                            Text(verbatim: item.metric.metricName)
                                .textCase(nil)
                            Spacer()
                            Text("^[\(item.points.count) point](inflect: true)")
                        }
                    } footer: {
                        if item.points.count > 5 {
                            Text("Showing the latest 5.")
                        }
                    }
                }
            } else if problem == nil {
                ProgressView()
            }
        }
        .navigationTitle("Preview")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .refreshable { await load() }
        .safeAreaInset(edge: .bottom) {
            Text("This is what the next send includes, as OTLP metrics. Nothing is sent from this screen.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding()
                .frame(maxWidth: .infinity)
                .background(.bar)
        }
    }

    private func load() async {
        do {
            items = try await SyncEngine.shared.preview()
            problem = nil
        } catch {
            problem = HealthReader.isLockedError(error)
                ? String(localized: "The iPhone is locked. Health data is sent after it's unlocked.")
                : error.localizedDescription
        }
    }
}

private struct PointRow: View {
    let point: DataPoint
    let unit: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(point.time, format: .dateTime.month().day().hour().minute())
                Spacer()
                Text(verbatim: "\(point.value.formatted(.number.precision(.significantDigits(1...6)))) \(unit)")
                    .monospacedDigit()
            }
            if !point.attributes.isEmpty {
                Text(verbatim: point.attributes.map { "\($0.key)=\(display($0.value))" }.joined(separator: " "))
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func display(_ value: AttributeValue) -> String {
        switch value {
        case .string(let s): return s
        case .bool(let b): return String(b)
        case .int(let i): return String(i)
        case .double(let d): return String(d)
        }
    }
}

struct ActivityLogView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        List {
            if model.state.log.isEmpty {
                Text("Nothing yet.")
                    .foregroundStyle(.secondary)
            }
            ForEach(model.state.log) { entry in
                VStack(alignment: .leading, spacing: 4) {
                    Text(entry.date, format: .dateTime.month().day().hour().minute())
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(entry.message)
                        .foregroundStyle(entry.isProblem ? Color.orange : Color.primary)
                }
            }
        }
        .navigationTitle("Activity Log")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct AboutView: View {
    var body: some View {
        List {
            Section {
                Text("Vitalwire sends the Health data you choose only to the destination you set up. The developer collects nothing: no analytics, no ads, no crash reports. Your destination's password, token and headers are kept in the Keychain on this iPhone.")
            } header: {
                Text("Privacy")
            }
            Section {
                NavigationLink("Automatic Sending") {
                    UnlockView()
                }
                Link("Privacy Policy", destination: URL(string: "https://privacy.web-apps.tech/en/")!)
                Link("Send Feedback", destination: Feedback.url)
            }
            Section {
                LabeledContent("Version", value: version)
            }
        }
        .navigationTitle("About Vitalwire")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var version: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "?") (\(info?["CFBundleVersion"] as? String ?? "?"))"
    }
}

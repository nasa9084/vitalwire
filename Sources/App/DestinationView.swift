import SwiftUI
import VitalCore

struct DestinationView: View {
    @Environment(AppModel.self) private var model
    @State private var testing = false
    @State private var testResult: String?
    @State private var testSucceeded = false

    var body: some View {
        @Bindable var model = model
        Form {
            Section {
                Picker("Kind", selection: $model.settings.destination.kind) {
                    ForEach(DestinationKind.allCases, id: \.self) { kind in
                        Text(LocalizedStringKey(kind.title)).tag(kind)
                    }
                }
                .onChange(of: model.settings.destination.kind) { _, kind in
                    if !model.settings.destination.isConfigured {
                        model.settings.destination.auth = kind.suggestedAuth
                    }
                }
                TextField("Address", text: $model.settings.destination.url, prompt: Text(verbatim: model.settings.destination.kind.exampleURL))
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            } header: {
                Text("OTLP Endpoint")
            } footer: {
                Text(hint(for: model.settings.destination.kind))
            }

            Section("Authentication") {
                Picker("Method", selection: $model.settings.destination.auth) {
                    Text("None").tag(AuthMethod.none)
                    Text("Basic").tag(AuthMethod.basic)
                    Text("Bearer Token").tag(AuthMethod.bearer)
                }
                switch model.settings.destination.auth {
                case .none:
                    EmptyView()
                case .basic:
                    LabeledContent("Username") {
                        TextField("Username", text: $model.settings.destination.username)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .multilineTextAlignment(.trailing)
                    }
                    LabeledContent("Password") {
                        SecureField("Password", text: $model.secrets.password)
                            .multilineTextAlignment(.trailing)
                    }
                case .bearer:
                    LabeledContent("Token") {
                        SecureField("Token", text: $model.secrets.token)
                            .multilineTextAlignment(.trailing)
                    }
                }
            }

            Section {
                ForEach(model.settings.destination.headerNames.indices, id: \.self) { index in
                    HStack {
                        TextField("Name", text: headerName(at: index))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        SecureField("Value", text: headerValue(at: index))
                    }
                }
                .onDelete { offsets in
                    for index in offsets {
                        model.secrets.headerValues[model.settings.destination.headerNames[index]] = nil
                    }
                    model.settings.destination.headerNames.remove(atOffsets: offsets)
                }
                Button("Add Header") {
                    model.settings.destination.headerNames.append("")
                }
            } header: {
                Text("Extra Headers")
            } footer: {
                Text("For example X-Scope-OrgID for Mimir, or a service token for Cloudflare Access. Values are kept in the Keychain on this iPhone.")
            }

            Section {
                Button {
                    Task { await test() }
                } label: {
                    HStack {
                        Text("Test Connection")
                        Spacer()
                        if testing { ProgressView() }
                    }
                }
                .disabled(testing || !model.settings.destination.isConfigured)
                if let testResult {
                    Label(testResult, systemImage: testSucceeded ? "checkmark.circle" : "exclamationmark.triangle")
                        .foregroundStyle(testSucceeded ? .green : .orange)
                        .font(.callout)
                }
            } footer: {
                Text("Sends a request with no data points, to check the address and the credentials.")
            }

            Section {
                LabeledContent("service.name") {
                    TextField(text: $model.settings.serviceName, prompt: Text(verbatim: "apple-health")) { Text(verbatim: "service.name") }
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .multilineTextAlignment(.trailing)
                }
                ForEach($model.settings.resourceAttributes) { $attribute in
                    HStack {
                        TextField("Key", text: $attribute.key)
                        TextField("Value", text: $attribute.value)
                    }
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                }
                .onDelete { model.settings.resourceAttributes.remove(atOffsets: $0) }
                Button("Add Attribute") {
                    model.settings.resourceAttributes.append(AppSettings.ResourceAttribute())
                }
            } header: {
                Text("Resource Attributes")
            } footer: {
                Text("Added to every request. For example user=alice when several people send to the same server.")
            }
        }
        .navigationTitle("Destination")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// Renaming a header keeps its value
    private func headerName(at index: Int) -> Binding<String> {
        Binding(
            get: { model.settings.destination.headerNames[safe: index] ?? "" },
            set: { name in
                guard let old = model.settings.destination.headerNames[safe: index] else { return }
                let value = model.secrets.headerValues.removeValue(forKey: old)
                model.settings.destination.headerNames[index] = name
                if let value { model.secrets.headerValues[name] = value }
            }
        )
    }

    private func headerValue(at index: Int) -> Binding<String> {
        Binding(
            get: {
                let name = model.settings.destination.headerNames[safe: index] ?? ""
                return model.secrets.headerValues[name] ?? ""
            },
            set: { value in
                guard let name = model.settings.destination.headerNames[safe: index] else { return }
                model.secrets.headerValues[name] = value
            }
        )
    }

    private func hint(for kind: DestinationKind) -> String {
        switch kind {
        case .collector:
            return String(localized: "Use the collector's OTLP/HTTP receiver (port 4318 by default), with /v1/metrics at the end.")
        case .prometheus:
            return String(localized: "Start Prometheus with --web.enable-otlp-receiver. Data recorded while the iPhone was locked arrives hours later, so also set storage.tsdb.out_of_order_time_window (for example 7d).")
        case .grafanaCloud:
            return String(localized: "In your Grafana Cloud stack, open the OpenTelemetry (OTLP) settings. Use the endpoint with /v1/metrics at the end, the instance ID as the username and a token as the password.")
        case .other:
            return String(localized: "Vitalwire sends OTLP/HTTP with protobuf encoding to this address.")
        }
    }

    private func test() async {
        testing = true
        defer { testing = false }
        switch await SyncEngine.shared.testConnection(settings: model.settings, secrets: model.secrets) {
        case .success(let status):
            testSucceeded = (200..<300).contains(status)
            testResult = testSucceeded
                ? String(localized: "Connected (HTTP \(status)).")
                : String(localized: "The server answered HTTP \(status).")
        case .failure(let error):
            testSucceeded = false
            testResult = AppText.describe(error)
        }
    }
}

extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

enum AppText {
    /// VitalCore's errors are in English; look their text up in the app's strings
    static func describe(_ error: Error) -> String {
        if let error = error as? DestinationError, let text = error.errorDescription {
            return String(localized: String.LocalizationValue(text))
        }
        return error.localizedDescription
    }
}

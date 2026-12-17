import SwiftUI

struct SettingsView: View {
    @Environment(AppStore.self) private var store
    @State private var portText = ""

    var body: some View {
        Form {
            Section {
                LabeledContent("Port") {
                    HStack {
                        TextField("", text: $portText)
                            .frame(width: 80)
                            .onSubmit(apply)
                        Button("Apply", action: apply)
                            .disabled(UInt16(portText) == nil || UInt16(portText) == store.port)
                    }
                }
                LabeledContent("Status", value: store.serverState.label)
            } header: {
                Text("IPP Server")
            } footer: {
                Text("The server only listens on 127.0.0.1. After changing the port, printers already added to macOS must be updated.")
                    .foregroundStyle(.secondary)
            }

            Section("Data") {
                LabeledContent("Storage") {
                    Button("Show in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([store.jobsDirectory])
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .onAppear { portText = String(store.port) }
    }

    private func apply() {
        guard let p = UInt16(portText), p >= 1024 else { return }
        store.changePort(p)
    }
}

import SwiftUI

@main
struct PrinterSimulatorApp: App {
    @State private var store = AppStore()

    var body: some Scene {
        Window("Printer Simulator", id: "main") {
            ContentView()
                .environment(store)
                .frame(minWidth: 1050, minHeight: 620)
        }
        .commands {
            AppCommands()
        }

        Window("About Printer Simulator", id: "about") {
            AboutView()
        }
        .windowResizability(.contentSize)
        .windowStyle(.hiddenTitleBar)
        .defaultPosition(.center)

        Settings {
            SettingsView()
                .environment(store)
        }

        MenuBarExtra {
            MenuBarContent()
                .environment(store)
        } label: {
            Image(systemName: "printer.dotmatrix")
        }
    }
}

extension Notification.Name {
    static let newPrinterRequested = Notification.Name("newPrinterRequested")
}

private struct AppCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("About Printer Simulator") { openWindow(id: "about") }
        }
        CommandGroup(replacing: .newItem) {
            Button("New Simulated Printer …") {
                NotificationCenter.default.post(name: .newPrinterRequested, object: nil)
            }
            .keyboardShortcut("n")
        }
        CommandGroup(replacing: .help) {
            Link("Printer Simulator on GitHub", destination: AppInfo.repositoryURL)
            Link("Report an Issue", destination: AppInfo.issuesURL)
        }
    }
}

private struct MenuBarContent: View {
    @Environment(AppStore.self) private var store
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Text(store.serverState.label)
        Text("\(store.printers.count) printers · \(store.jobs.count) jobs")
        Divider()
        Button("Open Window") {
            openWindow(id: "main")
            NSApp.activate(ignoringOtherApps: true)
        }
        Button("About Printer Simulator") {
            openWindow(id: "about")
            NSApp.activate(ignoringOtherApps: true)
        }
        Divider()
        Button("Quit") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}

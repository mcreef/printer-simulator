import SwiftUI

enum AppInfo {
    static let repositoryURL = URL(string: "https://github.com/mcreef/printer-simulator")!
    static let issuesURL = URL(string: "https://github.com/mcreef/printer-simulator/issues")!
    static let licenseURL = URL(string: "https://github.com/mcreef/printer-simulator/blob/main/LICENSE")!
    static let companyURL = URL(string: "https://rebe.solutions/")!
    static let claudeCodeURL = URL(string: "https://claude.com/claude-code")!
    static let company = "REBE Solutions UG (haftungsbeschränkt)"

    static var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }
}

struct AboutView: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 112, height: 112)
                .padding(.top, 8)

            VStack(spacing: 4) {
                Text("Printer Simulator")
                    .font(.title.bold())
                Text("Version \(AppInfo.version)")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }

            Text("Virtual IPP printers for macOS. Add them to the system, print from any app and inspect every job – paper size, tray, duplex, color and all raw IPP attributes. No paper, no hardware.")
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 380)

            Divider().frame(maxWidth: 380)

            VStack(spacing: 6) {
                Text(verbatim: "© 2026 \(AppInfo.company)")
                    .font(.callout)
                Link("rebe.solutions", destination: AppInfo.companyURL)
                    .font(.callout)
                Text("Free and open source under the GNU General Public License v3.0.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .foregroundStyle(.orange)
                Text("Built with [Claude Code](https://claude.com/claude-code) by Anthropic.")
                    .font(.caption)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(.orange.opacity(0.1), in: Capsule())

            HStack(spacing: 10) {
                Button { openURL(AppInfo.repositoryURL) } label: {
                    Label("Source Code", systemImage: "chevron.left.forwardslash.chevron.right")
                }
                Button { openURL(AppInfo.issuesURL) } label: {
                    Label("Report an Issue", systemImage: "exclamationmark.bubble")
                }
                Button { openURL(AppInfo.licenseURL) } label: {
                    Label("License", systemImage: "doc.text")
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .padding(.bottom, 6)
        }
        .padding(24)
        .frame(width: 460)
    }
}

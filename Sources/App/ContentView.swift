import SwiftUI

struct ContentView: View {
    var body: some View {
        NavigationSplitView {
            List {
                Section("Devices") {
                    Label("No devices yet", systemImage: "iphone")
                        .foregroundStyle(.secondary)
                }
            }
            .navigationSplitViewColumnWidth(min: 220, ideal: 260)
        } detail: {
            VStack(spacing: 16) {
                Image(systemName: "antenna.radiowaves.left.and.right")
                    .font(.system(size: 56, weight: .regular))
                    .foregroundStyle(.tint)
                Text(AppInfo.appName)
                    .font(.largeTitle.weight(.semibold))
                Text("Project scaffold ready. Device discovery and pairing arrive in upcoming tasks.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 420)
                HStack(spacing: 12) {
                    Label("Protocol v\(AppInfo.protocolVersion)", systemImage: "lock.shield")
                    Label("Port \(AppInfo.defaultTCPPort)", systemImage: "network")
                }
                .font(.callout)
                .foregroundStyle(.secondary)
            }
            .padding(32)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear {
            AppLog.app.info("Main window appeared")
        }
    }
}

#Preview {
    ContentView()
        .frame(width: 900, height: 600)
}

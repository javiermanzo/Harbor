import SwiftUI

struct HomeView: View {
    @StateObject private var settings = HarborSettings()
    @State private var isSettingsPresented = false

    var body: some View {
        NavigationView {
            List {
                Section("Libraries") {
                    library("Harbor", "REST requests, caching and authentication", "network", .blue) {
                        RESTExamples()
                    }
                    library("HarborJRPC", "Ethereum calls and batches", "curlybraces", .purple) {
                        ExampleScreen(subtitle: "Read live Ethereum data with JSON-RPC 2.0.") {
                            JSONRPCSection()
                        }
                    }
                    library("HarborWebSocket", "Connect, send and receive messages", "bolt.horizontal", .orange) {
                        ExampleScreen(subtitle: "Connect to the echo server, send a message and watch for the reply.") {
                            WebSocketSection()
                        }
                    }
                    library("HarborImage", "Load, process and cache images", "photo", .teal) {
                        ImageExamples()
                    }
                }
            }
            .task { await ExampleSetup.configureOnce() }
            .navigationTitle("Harbor Examples")
            .toolbar {
                Button { isSettingsPresented = true } label: {
                    Label("Settings", systemImage: "gear")
                }
            }
            .sheet(isPresented: $isSettingsPresented) {
                SettingsView(settings: settings)
            }
        }
        .navigationViewStyle(.stack)
    }

    private func library<Destination: View>(
        _ name: String, _ summary: String, _ icon: String, _ color: Color,
        @ViewBuilder destination: () -> Destination
    ) -> some View {
        NavigationLink {
            destination().navigationTitle(name).navigationBarTitleDisplayMode(.inline)
        } label: {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.title3)
                    .foregroundColor(.white)
                    .frame(width: 40, height: 40)
                    .background(color, in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(name).font(.headline)
                    Text(summary).font(.subheadline).foregroundColor(.secondary)
                }
            }
            .padding(.vertical, 8)
        }
        .accessibilityIdentifier(name)
    }
}

#Preview {
    HomeView()
}

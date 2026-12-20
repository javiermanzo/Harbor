import SwiftUI

struct RESTExamples: View {
    var body: some View {
        List {
            Section("HTTP requests") {
                example("GET · Path and query parameters") { BasicRequestsSection() }
                example("POST · JSON and multipart uploads") { PostRequestsSection() }
                example("PUT and PATCH · Update a resource") { PutPatchSection() }
                example("DELETE · Remove a resource") { DeleteSection() }
            }
            Section("Data") {
                example("Caching and ETags") { CachingSection() }
                example("Streaming cached and remote results") { StreamingSection() }
                example("Pagination") { PaginationSection() }
            }
            Section("Configuration") {
                example("Authentication and token refresh") { AuthenticationSection() }
                example("Custom headers") { CustomHeadersSection() }
                example("Retry policies") { RetrySection() }
                example("mTLS and SSL pinning") { SecuritySection() }
            }
            Section("Development") {
                example("Mock responses") { MockingSection() }
                example("Debug logging") { DebugSection() }
            }
        }
    }

    private func example<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        NavigationLink(title) {
            ExampleScreen(content: content)
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
        }
    }
}

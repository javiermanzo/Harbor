import SwiftUI
import HarborImage

struct ImagesView<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ExampleScreen {
            ImageDemoContent(content: content)
        }
    }
}

private struct ImageDemoContent<Content: View>: View {
    let content: Content
    @EnvironmentObject private var runner: ExampleRunner
    @State private var reloadID = UUID()
    @State private var mocksReady = false

    var body: some View {
        VStack {
            if mocksReady {
                content.id(reloadID)
            } else {
                ProgressView()
            }
        }
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) { cacheMenu }
        }
        .task {
            await registerMocks()
            mocksReady = true
        }
    }

    // MARK: - Cache menu

    /// Always visible, so the effect of clearing the cache can be seen on any section.
    private var cacheMenu: some View {
        Menu {
            Button { showCacheSize() } label: { Label("Cache size", systemImage: "internaldrive") }
            Button { clearCache(.memory) } label: { Label("Clear memory and reload", systemImage: "memorychip") }
            Button(role: .destructive) { clearCache(.all) } label: { Label("Clear cache and reload", systemImage: "trash") }
        } label: {
            Label("Image cache", systemImage: "internaldrive")
        }
    }

    // MARK: - Actions

    /// Registers the mocked responses (debug builds only) behind the failure demos. In a release
    /// build the URLs reach the network and fail because the host does not exist.
    private func registerMocks() async {
        await HarborImage.register(HImageMock(url: ImageDemo.brokenURL, error: .api(statusCode: 404), delay: 1))
        await HarborImage.register(HImageMock(url: ImageDemo.movedURL, error: .api(statusCode: 404)))
    }

    /// Reads the disk cache size.
    private func showCacheSize() {
        Task { @Sendable in
            let size = await HarborImage.diskCacheSize()
            let count = await HarborImage.diskCacheCount()
            await MainActor.run { runner.log("Disk cache: \(count) files, \(size / 1024) KB") }
        }
    }

    /// Clears a cache layer (memory only: the images come back from disk) and reloads the current demo.
    private func clearCache(_ scope: HImageCache.Scope) {
        Task { @Sendable in
            await HarborImage.clearCache(scope)
            await MainActor.run {
                runner.log(scope == .memory ? "Memory cache cleared" : "Cache cleared")
                reloadID = UUID()
            }
        }
    }
}

import SwiftUI

struct ImageExamples: View {
    var body: some View {
        List {
            Section("Loading") {
                example("Placeholders and phases") { PlaceholderSection() }
                example("Transitions") { TransitionsSection() }
                example("Formats and animation") { FormatsSection() }
                example("Progress and callbacks") { CallbacksSection() }
                example("Direct calls and compression") { DirectCallsSection() }
            }
            Section("Processing") {
                example("Resize, crop and rotate") { GeometryProcessorsSection() }
                example("Shape and color") { ShapeAndColorProcessorsSection() }
                example("Custom masks") { CustomMaskSection() }
                example("Overlays and custom processors") { OverlayAndCustomProcessorsSection() }
            }
            Section("Performance") {
                example("Downsampling and prefetching") { DownsamplingSection() }
                example("Cache policies and fallback") { CachePolicySection() }
            }
        }
    }

    private func example<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        NavigationLink(title) {
            ImagesView(content: content)
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
        }
    }
}

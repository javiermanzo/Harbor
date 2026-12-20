//
//  ExampleScreen.swift
//  HarborExample
//
//  Scrolling content with the sticky console below it
//

import SwiftUI

struct ExampleScreen<Content: View>: View {
    @StateObject private var runner = ExampleRunner()

    var subtitle: String?
    @ViewBuilder let content: Content

    var body: some View {
        ZStack {
            Color(UIColor.systemGroupedBackground)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        if let subtitle {
                            Text(subtitle)
                                .font(.footnote)
                                .foregroundColor(.secondary)
                                .padding(.horizontal, 4)
                        }
                        content
                    }
                    .padding()
                }

                ResultsConsoleView(results: runner.results) {
                    withAnimation { runner.clear() }
                }
            }
        }
        .environmentObject(runner)
        .overlay {
            if runner.isLoading { LoadingOverlay() }
        }
    }
}

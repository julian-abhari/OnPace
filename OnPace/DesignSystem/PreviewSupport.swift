//
//  PreviewSupport.swift
//  OnPace
//
//  Helpers for #Preview blocks. Every component ships three previews: light, dark, accessibility5.
//

import SwiftUI

/// Scrollable gallery on the app canvas, used by component previews.
struct ComponentGallery<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.lg) { content }
                .padding(Spacing.screenMargin)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .screenBackground()
    }
}

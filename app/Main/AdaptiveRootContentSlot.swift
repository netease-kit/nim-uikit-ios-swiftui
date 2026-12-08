// Copyright (c) 2026 NetEase, Inc. All rights reserved.

import NEBaseUIKitSwiftUI
import SwiftUI

/// Presentation-only lazy lifetime. The caller owns selection and geometry.
/// A never-presented slot does not evaluate its builder or create business data.
struct AdaptiveRootContentSlot<Content: View>: View {
    let isPresented: Bool
    private let content: () -> Content
    @State private var hasActivated = false
    @State private var occurrenceID = UUID()

    init(isPresented: Bool, @ViewBuilder content: @escaping () -> Content) {
        self.isPresented = isPresented
        self.content = content
        _hasActivated = State(initialValue: isPresented)
    }

    var body: some View {
        ZStack {
            if hasActivated {
                content()
                    .neAdaptivePageLifecycleScope(.init(occurrenceID: occurrenceID,
                                                        isPresented: isPresented))
                    .opacity(isPresented ? 1 : 0)
                    .allowsHitTesting(isPresented)
                    .accessibilityHidden(!isPresented)
            }
        }
        .accessibilityElement(children: .contain)
        .allowsHitTesting(isPresented)
        .accessibilityHidden(!isPresented)
        .onChange(of: isPresented) { newValue in
            if newValue { hasActivated = true }
        }
    }
}

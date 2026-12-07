// Copyright (c) 2026 NetEase. All rights reserved.

/// Demo page presentation only; profile data and all business state remain in
/// DemoMineRootContent and the destination's existing owners.
@MainActor
struct DemoMinePresentationActions {
    let openProfile: () -> Void
    let openSettings: () -> Void
    let openCollection: () -> Void
    let openAbout: () -> Void
}

enum DemoMineDestination: Equatable { case profile, settings, collection, about }

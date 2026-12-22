//
//  CoachStatusChip.swift
//  OnPace
//

import SwiftUI

/// Small status chip for the coach connection (SCREENS A.3). Icon + label, never colour alone.
struct CoachStatusChip: View {
    enum State: Equatable {
        case connected, offline, notSetUp, notChecked

        /// Maps the coach client's status to what the user sees. Errors read as offline; `.unknown`
        /// (configured, nothing sent yet) is neither connected nor offline.
        init(_ status: CoachConnectionStatus) {
            switch status {
            case .connected: self = .connected
            case .offline, .error: self = .offline
            case .notConfigured: self = .notSetUp
            case .unknown: self = .notChecked
            }
        }

        var label: String {
            switch self {
            case .connected: Strings.CoachStatus.connected
            case .offline: Strings.CoachStatus.offline
            case .notSetUp: Strings.CoachStatus.notSetUp
            case .notChecked: Strings.CoachStatus.checking
            }
        }

        var symbolName: String {
            switch self {
            case .connected: "checkmark.circle.fill"
            case .offline: "wifi.slash"
            case .notSetUp: "plus.circle"
            case .notChecked: "questionmark.circle"
            }
        }

        var tint: Color {
            switch self {
            case .connected: ThemeColors.success
            case .offline, .notChecked: ThemeColors.textSecondary
            case .notSetUp: ThemeColors.textSecondary
            }
        }

        /// Help text shown when the chip is tapped and there is no navigation target.
        var hint: String? {
            switch self {
            case .offline: Strings.CoachStatus.offlineHint
            case .notChecked: Strings.CoachStatus.checkNowHint
            case .connected, .notSetUp: nil
            }
        }
    }

    let state: State
    /// Called when the chip is tapped in `.notSetUp` (open Coach Connection).
    var onSetUp: (() -> Void)?
    /// False inside another button (a Settings row): the chip is then a plain label and the row handles the tap.
    var isTappable = true

    @SwiftUI.State private var showHelp = false
    @Environment(DependencyContainer.self) private var deps: DependencyContainer?

    init(status: CoachConnectionStatus, isTappable: Bool = true, onSetUp: (() -> Void)? = nil) {
        self.state = State(status)
        self.onSetUp = onSetUp
        self.isTappable = isTappable
    }

    init(state: State, isTappable: Bool = true, onSetUp: (() -> Void)? = nil) {
        self.state = state
        self.onSetUp = onSetUp
        self.isTappable = isTappable
    }

    /// Never a dead button: "Not set up" is only a button when there is somewhere to go.
    private var isInteractive: Bool {
        guard isTappable else { return false }
        return (state == .notSetUp && onSetUp != nil) || state.hint != nil
    }

    var body: some View {
        let chip = Label(state.label, systemImage: state.symbolName)
            .font(AppFont.caption.weight(.semibold))
            .foregroundStyle(state.tint)
            .padding(.horizontal, Spacing.sm + Spacing.xs)
            .frame(minHeight: 32)
            .background(state.tint.opacity(0.12), in: Capsule())

        if isInteractive {
            Button {
                if state == .notSetUp { onSetUp?() } else {
                    showHelp = true
                    // Tapping a stale chip re-checks right away; the popover explains what is happening.
                    if state == .notChecked || state == .offline, let deps { Task { await deps.refreshCoachStatus() } }
                }
            } label: {
                chip.frame(minHeight: Spacing.minTap)
            }
            .buttonStyle(.plain)
            .popover(isPresented: $showHelp) {
                Text(state.hint ?? "")
                    .font(AppFont.callout)
                    .padding(Spacing.md)
                    .presentationCompactAdaptation(.popover)
            }
            .accessibilityLabel(Strings.CoachStatus.accessibility(state.label))
            .accessibilityHint(state == .notSetUp ? Strings.CoachStatus.notSetUpHint : (state.hint ?? ""))
        } else {
            chip.accessibilityElement(children: .ignore)
                .accessibilityLabel(Strings.CoachStatus.accessibility(state.label))
        }
    }
}

#Preview("Light") { CoachChipGallery() }
#Preview("Dark") { CoachChipGallery().preferredColorScheme(.dark) }
#Preview("AX5") { CoachChipGallery().dynamicTypeSize(.accessibility5) }

private struct CoachChipGallery: View {
    var body: some View {
        ComponentGallery {
            CoachStatusChip(status: .connected(latencyMs: 120))
            CoachStatusChip(status: .offline(reason: "Timed out"))
            CoachStatusChip(status: .notConfigured)
            CoachStatusChip(status: .unknown)
        }
    }
}

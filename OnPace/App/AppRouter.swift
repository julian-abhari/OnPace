//
//  AppRouter.swift
//  OnPace
//
//  Tabs, typed push routes, typed sheet routes, onboarding gate, global toast and confirmation.
//  Screens never build navigation themselves: they call `router.push(...)`, `router.present(...)`, etc.
//

import SwiftUI
import Observation

// MARK: - Routes

/// Wraps a generated workout so it can travel in a hashable route.
struct GeneratedWorkoutDraft: Hashable {
    let id = UUID()
    let spec: WorkoutSpec
    /// Where the workout came from; the preview labels it ("From your coach" / "From your plan templates").
    var source: Source = .template
    var rationale: String?
    var effortHint: String?

    enum Source: Hashable { case coach, template }
    static func == (l: Self, r: Self) -> Bool { l.id == r.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// Pushed screens. Each belongs to a home tab; `AppRouter.open(_:)` switches to it.
enum Route: Hashable {
    case workoutDetail(id: UUID)
    case runDetail(id: UUID)
    case weeklyReview
    case coachConnection
    case healthAndWatch
    case profileAndGoals
    case generatedWorkoutPreview(GeneratedWorkoutDraft)

    /// The tab this route lives in when opened from outside a stack (deep link, notification, shortcut).
    var homeTab: AppRouter.Tab {
        switch self {
        case .workoutDetail: .today
        case .runDetail: .progress
        case .weeklyReview, .generatedWorkoutPreview: .coach
        case .coachConnection, .healthAndWatch, .profileAndGoals: .settings
        }
    }
}

/// Modal sheets. Presented with `router.present(_:)`; the shell wraps each in a NavigationStack.
enum SheetRoute: Hashable, Identifiable {
    case planAdjust
    case missedRun(workoutID: UUID)
    case watchExport(workoutID: UUID)
    case permissionExplainer(PermissionKind)
    case planBuilder

    var id: String {
        switch self {
        case .planAdjust: "planAdjust"
        case .missedRun(let id): "missedRun-\(id)"
        case .watchExport(let id): "watchExport-\(id)"
        case .permissionExplainer(let kind): "permission-\(kind)"
        case .planBuilder: "planBuilder"
        }
    }
}

// MARK: - Router

@MainActor @Observable
final class AppRouter {
    enum Tab: Int, CaseIterable, Hashable, Identifiable {
        case today, plan, coach, progress, settings
        var id: Int { rawValue }

        var title: String {
            switch self {
            case .today: Strings.Tab.today
            case .plan: Strings.Tab.plan
            case .coach: Strings.Tab.coach
            case .progress: Strings.Tab.progress
            case .settings: Strings.Tab.settings
            }
        }

        var symbolName: String {
            switch self {
            case .today: "figure.run"
            case .plan: "calendar"
            case .coach: "bubble.left.and.text.bubble.right"
            case .progress: "chart.line.uptrend.xyaxis"
            case .settings: "gearshape"
            }
        }
    }

    // MARK: State

    var selectedTab: Tab = .today
    private(set) var paths: [Tab: [Route]] = [:]
    var sheet: SheetRoute?
    /// Set to show a destructive confirmation dialog.
    var confirm: ConfirmRequest?
    /// Set to show a 2-second toast.
    var toast: ToastMessage?
    var isOnboardingPresented = false
    private var onboardingDeferred = false

    // MARK: Navigation

    func path(for tab: Tab) -> [Route] { paths[tab] ?? [] }

    func setPath(_ path: [Route], for tab: Tab) { paths[tab] = path }

    /// Pushes onto a tab's stack (default: the selected tab).
    func push(_ route: Route, in tab: Tab? = nil) {
        let target = tab ?? selectedTab
        paths[target, default: []].append(route)
    }

    /// Switches to the route's home tab, resets that stack and shows the route.
    func open(_ route: Route) {
        selectedTab = route.homeTab
        paths[route.homeTab] = [route]
    }

    func pop(in tab: Tab? = nil) {
        let target = tab ?? selectedTab
        guard var path = paths[target], !path.isEmpty else { return }
        path.removeLast()
        paths[target] = path
    }

    func popToRoot(_ tab: Tab? = nil) { paths[tab ?? selectedTab] = [] }

    func present(_ sheet: SheetRoute) { self.sheet = sheet }

    func dismissSheet() { sheet = nil }

    // MARK: Feedback

    func showToast(_ message: ToastMessage) { toast = message }

    func confirmDestructive(_ request: ConfirmRequest) { confirm = request }

    // MARK: Onboarding gate

    /// Call whenever the plan state is known or changes. Presents onboarding when there is no active plan
    /// (unless the user chose to look around first this session); dismisses it once a plan exists.
    func syncOnboarding(hasActivePlan: Bool) {
        if hasActivePlan {
            isOnboardingPresented = false
            onboardingDeferred = false
        } else if !onboardingDeferred {
            isOnboardingPresented = true
        }
    }

    /// "Look around first": hides onboarding until the user asks for it from an empty state.
    func deferOnboarding() {
        onboardingDeferred = true
        isOnboardingPresented = false
    }

    /// Empty-state call to action.
    func startOnboarding() {
        onboardingDeferred = false
        isOnboardingPresented = true
    }
}

extension TrainingPlan {
    /// A plan that should keep the user out of onboarding.
    var keepsUserPastOnboarding: Bool { status == .active || status == .paused }
}

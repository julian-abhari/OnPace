//
//  ProgressRootView.swift
//  OnPace
//
//  Progress tab root: Training | Body segments (SCREENS G). Each segment is its own screen with its own view model.
//  DEBUG launch args (screenshots/UI tests): -ui-progress-segment body, -ui-open-run (pushes the latest run's detail).
//

import SwiftUI
import SwiftData

struct ProgressRootView: View {
    enum Segment: String, CaseIterable, Identifiable {
        case training, body
        var id: String { rawValue }
        var title: String { self == .training ? Strings.Progress.training : Strings.Progress.body }
    }

    @State private var segment: Segment = ProgressRootView.initialSegment
    @AppStorage(ChartScrubHaptics.storageKey) private var scrubHaptics = false
    @Query(sort: \CompletedRun.startDate, order: .reverse) private var runs: [CompletedRun]
    @Environment(AppRouter.self) private var router
    @Environment(DependencyContainer.self) private var deps

    private static var initialSegment: Segment {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if let index = args.firstIndex(of: "-ui-progress-segment"), args.indices.contains(index + 1), args[index + 1] == "body" { return .body }
        #endif
        return .training
    }

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.lg) {
                Picker(Strings.ProgressUI.segmentLabel, selection: $segment) {
                    ForEach(Segment.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                switch segment {
                case .training: TrainingProgressView()
                case .body: BodyProgressView()
                }
            }
            .padding(.horizontal, Spacing.screenMargin)
            .padding(.vertical, Spacing.md)
            .frame(maxWidth: .infinity)
        }
        .task { await debugScroll(proxy) }
        .refreshable { await deps.syncCoordinator?.run(.pullToRefresh) }
        .screenBackground()
        .navigationTitle(Strings.Tab.progress)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Toggle(Strings.ProgressUI.chartHaptics, isOn: $scrubHaptics)
                } label: {
                    Image(systemName: "ellipsis.circle").frame(minWidth: Spacing.minTap, minHeight: Spacing.minTap)
                }
                .accessibilityLabel(Strings.ProgressUI.moreMenu)
            }
        }
        .task { openRunIfRequested() }
        }
    }

    private func debugScroll(_ proxy: ScrollViewProxy) async {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: "-ui-progress-scroll"), args.indices.contains(index + 1) else { return }
        try? await Task.sleep(for: .milliseconds(800))
        proxy.scrollTo(args[index + 1], anchor: .top)
        #endif
    }

    private func openRunIfRequested() {
        #if DEBUG
        guard ProcessInfo.processInfo.arguments.contains("-ui-open-run"), let run = runs.first, router.path(for: .progress).isEmpty else { return }
        router.push(.runDetail(id: run.id), in: .progress)
        #endif
    }
}

#Preview("Progress") { NavigationStack { ProgressRootView() }.previewEnvironment() }
#Preview("Progress, dark") { NavigationStack { ProgressRootView() }.previewEnvironment().preferredColorScheme(.dark) }

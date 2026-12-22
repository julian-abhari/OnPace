//
//  CoachChatView.swift
//  OnPace
//
//  Coach tab F1. Thin view over CoachChatViewModel.
//

import SwiftUI
import SwiftData
import UIKit

struct CoachChatScreen: View {
    @Environment(DependencyContainer.self) private var deps
    @Environment(\.modelContext) private var modelContext

    var body: some View { CoachChatContent(deps: deps, context: modelContext) }
}

private struct CoachChatContent: View {
    @State private var model: CoachChatViewModel
    @Environment(AppRouter.self) private var router
    @Environment(DependencyContainer.self) private var deps
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var composerFocused: Bool

    init(deps: DependencyContainer, context: ModelContext) {
        let loader = CoachContextLoader(context: context, clock: deps.clock, missDetector: deps.missDetector)
        _model = State(initialValue: CoachChatViewModel(
            serviceProvider: { deps.coachService },
            status: { deps.llmClient.connectionStatus },
            snapshot: { loader.snapshotJSON() },
            templateDraft: { loader.templateDraft() },
            todayRationale: { loader.todayRationale() },
            recheck: {
                _ = await deps.llmClient.testConnection()
                deps.coachStatusDidChange()
            },
            context: context, clock: deps.clock, budget: { deps.llmConfig.tokenBudget }))
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: Spacing.md) {
                        header
                        if model.availability == .offline { offlineBanner }
                        if model.isEmpty { emptyContent }
                        ForEach(model.items) { item in
                            MessageRow(item: item, onCopy: { copy(item) }, onUse: { draft in router.push(.generatedWorkoutPreview(draft)) },
                                       onRetry: { model.retry() })
                                .id(item.id)
                        }
                        if model.didSummarize {
                            Text(Strings.CoachUI.summarizedNote).font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary)
                        }
                        Color.clear.frame(height: 1).id("bottom")
                    }
                    .padding(.horizontal, Spacing.screenMargin)
                    .padding(.top, Spacing.sm)
                    .padding(.bottom, Spacing.md)
                    .frame(maxWidth: 720).frame(maxWidth: .infinity)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: model.items.count) { _, _ in scrollToBottom(proxy) }
                .onChange(of: model.items.last?.text) { _, _ in scrollToBottom(proxy, animated: false) }
            }
            composerArea
        }
        .screenBackground()
        .navigationTitle(Strings.Tab.coach)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            #if DEBUG
            if let prompt = LaunchOptions.current.chatPrompt, model.isEmpty {
                if let chip = model.chips.first(where: { $0.kind.rawValue == prompt }) { _ = model.tap(chip) }
                else { model.draft = prompt; model.send() }
            }
            #endif
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { Task { await model.newChat() } } label: { Label(Strings.CoachUI.newChat, systemImage: "square.and.pencil") }
                    .disabled(model.isEmpty && !model.isBusy)
            }
        }
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy, animated: Bool = true) {
        if animated && !reduceMotion { withAnimation(Motion.standard) { proxy.scrollTo("bottom", anchor: .bottom) } }
        else { proxy.scrollTo("bottom", anchor: .bottom) }
    }

    private func copy(_ item: ChatItem) {
        UIPasteboard.general.string = item.displayText
        router.showToast(.success(Strings.CoachUI.copied))
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            HStack {
                CoachStatusChip(status: deps.llmClient.connectionStatus) { router.push(.coachConnection) }
                Spacer(minLength: 0)
            }
            if model.tokenFraction > 0.05 {
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    ProgressView(value: model.tokenFraction).tint(model.tokenFraction > 0.7 ? ThemeColors.warn : ThemeColors.accent)
                    Text(Strings.CoachUI.tokenMeter(percent: model.tokenPercent)).font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(Strings.CoachUI.tokenMeterLabel)
                .accessibilityValue(Strings.CoachUI.tokenMeter(percent: model.tokenPercent))
            }
        }
    }

    private var offlineBanner: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            Label(Strings.CoachUI.offlineBanner, systemImage: "wifi.slash").font(AppFont.headline)
            Text(Strings.CoachUI.offlineBannerHint).font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary)
            Button(Strings.CoachUI.checkAgain) { Task { await model.recheckConnection() } }
                .font(AppFont.label).frame(minHeight: Spacing.minTap)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Spacing.md)
        .background(ThemeColors.surfaceMuted, in: RoundedRectangle(cornerRadius: Radius.card - 4, style: .continuous))
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var emptyContent: some View {
        switch model.availability {
        case .notSetUp:
            EmptyState(symbol: "bubble.left.and.text.bubble.right", title: Strings.CoachUI.notSetUpTitle, message: Strings.CoachUI.notSetUpMessage,
                       actionTitle: Strings.CoachUI.setUp, action: { router.push(.coachConnection) }, footnote: Strings.Shell.coachWorksWithout)
        case .offline:
            EmptyView()
        case .ready:
            EmptyState(symbol: "sparkles", title: Strings.CoachUI.emptyTitle, message: Strings.CoachUI.emptyMessage)
        }
    }

    // MARK: Composer

    private var composerArea: some View {
        VStack(spacing: Spacing.sm) {
            chipRow
            HStack(alignment: .bottom, spacing: Spacing.sm) {
                TextField(placeholder, text: $model.draft, axis: .vertical)
                    .lineLimit(1...5)
                    .font(AppFont.body)
                    .focused($composerFocused)
                    .padding(.horizontal, Spacing.md).padding(.vertical, Spacing.sm + Spacing.xs)
                    .frame(minHeight: Spacing.minTap)
                    .background(ThemeColors.surface, in: RoundedRectangle(cornerRadius: Radius.large, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Radius.large, style: .continuous).strokeBorder(ThemeColors.separator))
                    .disabled(model.availability != .ready)
                    .opacity(model.availability == .ready ? 1 : 0.55)
                sendOrStop
            }
        }
        .padding(.horizontal, Spacing.screenMargin)
        .padding(.top, Spacing.sm)
        .padding(.bottom, Spacing.sm)
        .background(.bar)
    }

    private var placeholder: String {
        switch model.availability {
        case .ready: Strings.CoachUI.composerPlaceholder
        case .offline: Strings.CoachUI.composerOfflinePlaceholder
        case .notSetUp: Strings.CoachUI.composerNotSetUpPlaceholder
        }
    }

    @ViewBuilder private var sendOrStop: some View {
        if model.isStreaming {
            Button { model.stop() } label: {
                Image(systemName: "stop.fill").font(.headline).foregroundStyle(ThemeColors.onAccent)
                    .frame(width: Spacing.minTap, height: Spacing.minTap).background(ThemeColors.accent, in: Circle())
            }
            .accessibilityLabel(Strings.CoachUI.stopLabel)
        } else {
            Button { composerFocused = false; model.send() } label: {
                Image(systemName: "arrow.up").font(.headline.weight(.bold)).foregroundStyle(ThemeColors.onAccent)
                    .frame(width: Spacing.minTap, height: Spacing.minTap)
                    .background(model.canSend ? ThemeColors.accent : ThemeColors.accent.opacity(0.35), in: Circle())
            }
            .disabled(!model.canSend)
            .accessibilityLabel(Strings.CoachUI.sendLabel)
        }
    }

    private var chipRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Spacing.sm) {
                ForEach(model.chips) { chip in
                    Button {
                        composerFocused = false
                        switch model.tap(chip) {
                        case .none: break
                        case .navigate(let route): router.push(route)
                        case .present(let sheet): router.present(sheet)
                        }
                    } label: {
                        Label(chip.title, systemImage: chip.symbol)
                            .font(AppFont.label).lineLimit(1)
                            .padding(.horizontal, Spacing.md).frame(minHeight: Spacing.minTap)
                            .background(ThemeColors.accent.opacity(0.12), in: Capsule())
                            .foregroundStyle(ThemeColors.accent)
                    }
                    .disabled(!model.isEnabled(chip))
                    .opacity(model.isEnabled(chip) ? 1 : 0.4)
                    .accessibilityHint(chip.needsCoach && model.availability != .ready ? Strings.CoachUI.chipNeedsCoach : "")
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                }
            }
        }
        .accessibilityLabel(Strings.CoachUI.chipsLabel)
    }
}

// MARK: - Message row

private struct MessageRow: View {
    let item: ChatItem
    let onCopy: () -> Void
    let onUse: (GeneratedWorkoutDraft) -> Void
    let onRetry: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if item.role == .user { userBubble } else { coachBubble }
    }

    private var userBubble: some View {
        HStack {
            Spacer(minLength: Spacing.xl)
            Text(item.text)
                .font(AppFont.body).foregroundStyle(ThemeColors.onAccent)
                .padding(.horizontal, Spacing.md).padding(.vertical, Spacing.sm + Spacing.xs)
                .background(ThemeColors.accent, in: RoundedRectangle(cornerRadius: Radius.card - 4, style: .continuous))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Strings.CoachUI.a11yYourMessage(item.text))
    }

    private var coachBubble: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            Label(item.role == .rules ? Strings.CoachUI.previewRulesTitle : Strings.CoachUI.coachLabel,
                  systemImage: item.role == .rules ? "list.bullet.rectangle" : "sparkles")
                .font(AppFont.caption.weight(.semibold)).foregroundStyle(ThemeColors.textSecondary)

            switch item.state {
            case .streaming where item.displayText.isEmpty:
                Label { Text(Strings.CoachUI.thinking) } icon: {
                    Image(systemName: "ellipsis").symbolEffect(.variableColor.iterative, isActive: !reduceMotion)
                }
                .font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary)
            case .failed(let message):
                VStack(alignment: .leading, spacing: Spacing.sm) {
                    Label(message, systemImage: "exclamationmark.circle.fill").font(AppFont.callout).foregroundStyle(ThemeColors.textPrimary)
                    Button(Strings.CoachUI.retry, action: onRetry).font(AppFont.label).frame(minHeight: Spacing.minTap)
                }
            default:
                RichText(text: item.displayText)
                if item.state == .stopped {
                    Label(Strings.CoachUI.stopped, systemImage: "stop.circle").font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary)
                }
            }

            if item.state == .complete || item.state == .stopped, !item.displayText.isEmpty {
                HStack(spacing: Spacing.sm) {
                    if let draft = item.draft {
                        Button { onUse(draft) } label: { Label(Strings.CoachUI.useThisWorkout, systemImage: "figure.run") }
                            .buttonStyle(.primary)
                    }
                }
                if item.draft == nil {
                    Button(action: onCopy) { Label(Strings.CoachUI.copy, systemImage: "doc.on.doc") }
                        .font(AppFont.label).frame(minHeight: Spacing.minTap)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Spacing.md)
        .card()
        .animation(reduceMotion ? nil : Motion.quick, value: item.state)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Strings.CoachUI.a11yCoachMessage(item.displayText))
        .accessibilityAddTraits(item.state == .streaming ? .updatesFrequently : [])
    }
}

private struct RichText: View {
    let text: String
    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            ForEach(Array(MarkdownLite.blocks(from: text).enumerated()), id: \.offset) { _, block in
                switch block {
                case .paragraph(let t): Text(MarkdownLite.inline(t)).font(AppFont.body)
                case .heading(let t): Text(MarkdownLite.inline(t)).font(AppFont.headline).accessibilityAddTraits(.isHeader)
                case .bullet(let t):
                    HStack(alignment: .firstTextBaseline, spacing: Spacing.sm) {
                        Text("•").accessibilityHidden(true)
                        Text(MarkdownLite.inline(t)).font(AppFont.body)
                    }
                case .numbered(let n, let t):
                    HStack(alignment: .firstTextBaseline, spacing: Spacing.sm) {
                        Text("\(n).").numeral(.body, weight: .medium).foregroundStyle(ThemeColors.textSecondary)
                        Text(MarkdownLite.inline(t)).font(AppFont.body)
                    }
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
    }
}

#Preview("Chat, not set up") { NavigationStack { CoachChatScreen() }.previewEnvironment(coach: .notConfigured) }
#Preview("Chat, offline, dark") { NavigationStack { CoachChatScreen() }.previewEnvironment(coach: .offline(reason: "x")).preferredColorScheme(.dark) }
#Preview("Chat, connected AX5") { NavigationStack { CoachChatScreen() }.previewEnvironment().dynamicTypeSize(.accessibility5) }

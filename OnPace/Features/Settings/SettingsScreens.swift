//
//  SettingsScreens.swift
//  OnPace
//
//  Settings tab root, Health & Watch, and Profile & goals. Thin views over their view models.
//

import SwiftUI
import SwiftData
import UIKit

// MARK: - Shared scaffold

private struct SettingsScaffold<Content: View>: View {
    let title: String
    var inline = false
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.lg) { content }
                .padding(.horizontal, Spacing.screenMargin)
                .padding(.top, Spacing.md)
                .padding(.bottom, Spacing.xxl + Spacing.xl)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .screenBackground()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(inline ? .inline : .large)
    }
}

private struct NavRow: View {
    let symbol: String
    let title: String
    var detail: String?
    var trailing: AnyView?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Spacing.md) {
                Image(systemName: symbol).font(.title3).foregroundStyle(ThemeColors.accent).frame(width: 32).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    Text(title).font(AppFont.body).foregroundStyle(ThemeColors.textPrimary).multilineTextAlignment(.leading)
                    if let detail { Text(detail).font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary).multilineTextAlignment(.leading) }
                    if let trailing { trailing }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(AppFont.caption.weight(.semibold)).foregroundStyle(ThemeColors.textTertiary).accessibilityHidden(true)
            }
            .padding(Spacing.md)
            .frame(minHeight: Spacing.minTap)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Root

struct SettingsRootScreen: View {
    @Environment(DependencyContainer.self) private var deps
    @Environment(\.modelContext) private var modelContext

    var body: some View {
        SettingsRootContent(data: LocalDataService(
            context: modelContext, keyStorage: deps.apiKeyStorage, configStore: deps.llmConfigStore, watch: deps.watchExporter, clock: deps.clock,
            resetInMemoryState: { [deps] in
                deps.applyCoachConfig(LLMConfig())   // back to "not set up": new client, empty chat, no saved endpoint in memory
                deps.coachStatusDidChange()
            }))
    }
}

private struct SettingsRootContent: View {
    @State private var model: SettingsViewModel
    @State private var shareItem: ShareItem?
    @Environment(AppRouter.self) private var router
    @Environment(DependencyContainer.self) private var deps

    private struct ShareItem: Identifiable { let url: URL; var id: URL { url } }

    init(data: LocalDataManaging) { _model = State(initialValue: SettingsViewModel(data: data)) }

    var body: some View {
        SettingsScaffold(title: Strings.Tab.settings) {
            SettingsGroup(title: Strings.SettingsUI.sectionCoach) {
                NavRow(symbol: "bubble.left.and.text.bubble.right", title: Strings.Shell.settingsCoach, detail: nil,
                       trailing: AnyView(CoachStatusChip(status: deps.llmClient.connectionStatus, isTappable: false))) { router.push(.coachConnection) }
            }
            SettingsGroup(title: Strings.SettingsUI.sectionPlanning) {
                NavRow(symbol: "person.crop.circle", title: Strings.Shell.settingsProfileAndGoals, detail: Strings.Shell.settingsProfileAndGoalsDetail) { router.push(.profileAndGoals) }
                SettingsDivider()
                NavRow(symbol: "heart.text.square", title: Strings.Shell.settingsHealthAndWatch, detail: Strings.Shell.settingsHealthAndWatchDetail) { router.push(.healthAndWatch) }
            }
            dataGroup
            aboutGroup
        }
        .sheet(item: $shareItem, onDismiss: { model.clearExport() }) { item in ActivityView(items: [item.url]).ignoresSafeArea() }
    }

    private var dataGroup: some View {
        SettingsGroup(title: Strings.SettingsUI.sectionData, footer: model.errorMessage) {
            Button {
                model.prepareExport()
                if let url = model.exportURL { shareItem = ShareItem(url: url) }
            } label: {
                Label(Strings.SettingsUI.export, systemImage: "square.and.arrow.up").settingsRowChrome()
            }
            Text(Strings.SettingsUI.exportHelp).font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary)
                .padding(.horizontal, Spacing.md).padding(.bottom, Spacing.sm).fixedSize(horizontal: false, vertical: true)
            SettingsDivider()
            Button(role: .destructive) {
                router.confirmDestructive(.deleteAllData {
                    Task {
                        guard let outcome = await model.deleteAll() else { return }
                        if outcome.watchWorkoutsRemain {
                            router.showToast(.info(Strings.SettingsUI.deletedWatchRemains, symbol: "exclamationmark.triangle.fill"))
                        } else {
                            router.showToast(.success(Strings.SettingsUI.deleted))
                        }
                    }
                })
            } label: {
                Label(Strings.SettingsUI.deleteAll, systemImage: "trash").settingsRowChrome()
            }
            .disabled(model.isDeleting)
            Text(Strings.SettingsUI.deleteHelp).font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary)
                .padding(.horizontal, Spacing.md).padding(.bottom, Spacing.sm).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var aboutGroup: some View {
        let version = SettingsViewModel.appVersion()
        return SettingsGroup(title: Strings.SettingsUI.sectionAbout) {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text(Strings.SettingsUI.aboutName).font(AppFont.title)
                Text(Strings.SettingsUI.aboutTagline).font(AppFont.callout).foregroundStyle(ThemeColors.accent)
                Text(Strings.SettingsUI.aboutVersion(version.version, build: version.build)).font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary)
            }
            .settingsRowChrome()
            .accessibilityElement(children: .combine)
            SettingsDivider()
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Label(Strings.SettingsUI.disclaimerTitle, systemImage: "cross.case").font(AppFont.headline)
                Text(Strings.SettingsUI.disclaimer).font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary).fixedSize(horizontal: false, vertical: true)
            }
            .settingsRowChrome()
            .accessibilityElement(children: .combine)
        }
    }
}

struct ActivityView: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: items, applicationActivities: nil) }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

// MARK: - Health & Watch

struct HealthWatchScreen: View {
    @Environment(DependencyContainer.self) private var deps
    @Environment(\.modelContext) private var modelContext

    var body: some View { HealthWatchContent(deps: deps, context: modelContext) }
}

private struct HealthWatchContent: View {
    @State private var model: HealthWatchViewModel
    @Environment(AppRouter.self) private var router
    @Environment(\.openURL) private var openURL

    init(deps: DependencyContainer, context: ModelContext) {
        _model = State(initialValue: HealthWatchViewModel(health: deps.healthDataSource, watch: deps.watchExporter,
                                                          store: deps.watchSettingsStore, context: context, clock: deps.clock,
                                                          sync: deps.syncCoordinator))
    }

    var body: some View {
        SettingsScaffold(title: Strings.Settings.healthAndWatch, inline: true) {
            healthGroup
            watchGroup
        }
        .task { await model.refresh() }
    }

    private var healthGroup: some View {
        let status = model.healthStatus
        return SettingsGroup(title: Strings.SettingsUI.healthSection) {
            ValueRow(title: Strings.SettingsUI.healthStatus, value: status.title, symbol: status.symbol, detail: status.detail.isEmpty ? nil : status.detail)
            SettingsDivider()
            Button {
                Task { await model.recheckPermissions() }
            } label: {
                HStack {
                    Label(Strings.SettingsUI.recheck, systemImage: "arrow.clockwise")
                    Spacer(minLength: 0)
                    if model.isBusy { ProgressView() }
                }
                .settingsRowChrome()
            }
            SettingsDivider()
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            } label: { Label(Strings.Common.openSettings, systemImage: "gearshape").settingsRowChrome() }
            if !model.intakeSources.isEmpty {
                SettingsDivider()
                intakeMenu
            }
        }
    }

    private var intakeMenu: some View {
        Menu {
            Button { model.setPreferredIntakeSource(nil) } label: {
                Label(Strings.SettingsUI.intakeSourceAuto, systemImage: model.preferredIntakeSource == nil ? "checkmark" : "")
            }
            ForEach(model.intakeSources, id: \.self) { source in
                Button { model.setPreferredIntakeSource(source) } label: {
                    Label(source, systemImage: model.preferredIntakeSource == source ? "checkmark" : "")
                }
            }
        } label: {
            ValueRow(title: Strings.SettingsUI.intakeSource, value: model.preferredIntakeSource ?? Strings.SettingsUI.intakeSourceAuto, symbol: "fork.knife")
        }
        .foregroundStyle(ThemeColors.textPrimary)
    }

    private var watchGroup: some View {
        SettingsGroup(title: Strings.SettingsUI.watchSection, footer: model.lastSyncMessage) {
            ToggleRow(title: Strings.SettingsUI.keepSevenDays, detail: Strings.SettingsUI.keepSevenDaysHelp, isOn: Binding(
                get: { model.settings.keepNext7Days },
                set: { on in Task { await model.setKeepNext7Days(on) } }))
            SettingsDivider()
            ToggleRow(title: Strings.SettingsUI.paceGuard, detail: Strings.SettingsUI.paceGuardHelp, isOn: Binding(
                get: { model.settings.easyPaceGuard }, set: { model.setEasyPaceGuard($0) }))
            SettingsDivider()
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Button(role: .destructive) {
                    router.confirmDestructive(.resetWatchWorkouts {
                        Task {
                            switch await model.resetWatchWorkouts() {
                            case .done: router.showToast(.success(Strings.SettingsUI.watchResetDone))
                            case .failed: router.showToast(.info(Strings.SettingsUI.watchResetFailed, symbol: "exclamationmark.triangle.fill"))
                            }
                        }
                    })
                } label: { Label(Strings.SettingsUI.resetWatch, systemImage: "applewatch.slash") }
                .disabled(model.isBusy)
                Text(Strings.SettingsUI.resetWatchHelp).font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary).fixedSize(horizontal: false, vertical: true)
            }
            .settingsRowChrome()
        }
    }
}

// MARK: - Profile & goals

struct ProfileGoalsScreen: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(DependencyContainer.self) private var deps
    var body: some View { ProfileGoalsContent(context: modelContext, clock: deps.clock) }
}

private struct ProfileGoalsContent: View {
    @State private var model: ProfileGoalsViewModel
    @Environment(AppRouter.self) private var router
    @FocusState private var focus: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    init(context: ModelContext, clock: Clock) { _model = State(initialValue: ProfileGoalsViewModel(context: context, clock: clock)) }

    var body: some View {
        SettingsScaffold(title: Strings.Settings.profileAndGoals, inline: true) {
            if model.hasProfile {
                unitsGroup
                paceGroup
                scheduleGroup
                goalsGroup
                Button(Strings.SettingsUI.save) {
                    focus = false
                    if model.save() { router.showToast(.success(Strings.SettingsUI.profileSaved)) }
                }
                .buttonStyle(.primary)
                .disabled(!model.canSave)
            } else {
                EmptyState(symbol: "person.crop.circle", title: Strings.Settings.profileAndGoals, message: Strings.SettingsUI.noProfile,
                           actionTitle: Strings.Shell.buildPlan) { router.startOnboarding() }
            }
        }
    }

    private var unitsGroup: some View {
        SettingsGroup(title: Strings.SettingsUI.units) {
            Picker(Strings.SettingsUI.units, selection: Binding(get: { model.units }, set: { model.changeUnits(to: $0) })) {
                Text(Strings.SettingsUI.unitsImperial).tag(UnitSystem.imperial)
                Text(Strings.SettingsUI.unitsMetric).tag(UnitSystem.metric)
            }
            .pickerStyle(.segmented)
            .padding(Spacing.md)
        }
    }

    private var paceGroup: some View {
        SettingsGroup {
            FieldRow(title: "\(Strings.SettingsUI.easyPace) (\(model.units == .imperial ? Strings.Units.minutesPerMi : Strings.Units.minutesPerKm))",
                     error: model.easyPaceError, hint: Strings.SettingsUI.easyPaceHelp) {
                TextField(Strings.SettingsUI.easyPaceNotSet, text: $model.easyPaceText).keyboardType(.numbersAndPunctuation).focused($focus)
            }
        }
    }

    private var scheduleGroup: some View {
        SettingsGroup(title: Strings.SettingsUI.daysPerWeek, footer: model.scheduleError ?? Strings.SettingsUI.schedulePlanNote) {
            Stepper(value: $model.daysPerWeek, in: ProfileGoalsViewModel.runDaysRange) {
                Text(Strings.SettingsUI.daysPerWeekValue(model.daysPerWeek)).numeral(.title3, weight: .semibold)
            }
            .settingsRowChrome()
            .accessibilityLabel(Strings.SettingsUI.daysPerWeek)
            .accessibilityValue(Strings.SettingsUI.daysPerWeekValue(model.daysPerWeek))
            SettingsDivider()
            HStack {
                Text(Strings.SettingsUI.longRunDay).font(AppFont.body)
                Spacer(minLength: Spacing.sm)
                Picker(Strings.SettingsUI.longRunDay, selection: $model.longRunWeekday) {
                    Text(Strings.SettingsUI.anyDay).tag(Int?.none)
                    ForEach(1...7, id: \.self) { Text(Strings.SettingsUI.weekdays[$0 - 1]).tag(Int?.some($0)) }
                }
                .labelsHidden()
            }
            .settingsRowChrome()
            SettingsDivider()
            VStack(alignment: .leading, spacing: Spacing.sm) {
                Text(Strings.SettingsUI.blockedDays).font(AppFont.body)
                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xs)) : AnyLayout(HStackLayout(spacing: Spacing.xs))
                layout {
                    ForEach(1...7, id: \.self) { day in
                        let blocked = model.blockedWeekdays.contains(day)
                        Button {
                            if blocked { model.blockedWeekdays.remove(day) } else { model.blockedWeekdays.insert(day) }
                        } label: {
                            Text(typeSize.isAccessibilitySize ? Strings.SettingsUI.weekdays[day - 1] : Strings.SettingsUI.weekdaysShort[day - 1])
                                .font(AppFont.label)
                                .frame(maxWidth: .infinity, minHeight: Spacing.minTap)
                                .foregroundStyle(blocked ? ThemeColors.onAccent : ThemeColors.textPrimary)
                                .background(blocked ? ThemeColors.accent : ThemeColors.surfaceMuted, in: RoundedRectangle(cornerRadius: Radius.small, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Strings.SettingsUI.weekdays[day - 1])
                        .accessibilityValue(blocked ? Strings.SettingsUI.cantRun : Strings.SettingsUI.canRun)
                        .accessibilityAddTraits(blocked ? .isSelected : [])
                    }
                }
            }
            .settingsRowChrome()
        }
    }

    private var goalsGroup: some View {
        SettingsGroup(title: Strings.SettingsUI.goalsSection, footer: Strings.SettingsUI.editGoalsHelp) {
            if model.goals.isEmpty {
                Text(Strings.SettingsUI.noGoals).font(AppFont.body).foregroundStyle(ThemeColors.textSecondary).settingsRowChrome()
            }
            ForEach(Array(model.goals.enumerated()), id: \.element.id) { index, goal in
                if index > 0 { SettingsDivider() }
                ValueRow(title: goal.title, value: goal.detail ?? (goal.isPrimary ? Strings.SettingsUI.primaryGoal : ""),
                         symbol: goal.isPrimary ? "star.fill" : "circle", detail: goal.isPrimary && goal.detail != nil ? Strings.SettingsUI.primaryGoal : nil)
            }
            SettingsDivider()
            ValueRow(title: Strings.SettingsUI.currentWeight, value: model.currentWeightText ?? "", symbol: "scalemass",
                     detail: model.currentWeightText == nil ? Strings.SettingsUI.currentWeightNone : nil)
            if model.hasWeightGoal {
                SettingsDivider()
                FieldRow(title: "\(Strings.SettingsUI.targetWeight) (\(model.units == .imperial ? Strings.Units.pounds : Strings.Units.kilograms))", error: model.targetWeightError) {
                    TextField("", text: $model.targetWeightText).keyboardType(.decimalPad).focused($focus)
                }
            }
            SettingsDivider()
            Button { router.present(.planBuilder) } label: {
                Label(Strings.SettingsUI.editGoalsViaPlan, systemImage: "target").settingsRowChrome()
            }
        }
    }
}

#Preview("Settings") { NavigationStack { SettingsRootScreen() }.previewEnvironment() }
#Preview("Settings, AX5, dark") { NavigationStack { SettingsRootScreen() }.previewEnvironment().dynamicTypeSize(.accessibility5).preferredColorScheme(.dark) }
#Preview("Health & Watch") { NavigationStack { HealthWatchScreen() }.previewEnvironment() }
#Preview("Profile") { NavigationStack { ProfileGoalsScreen() }.previewEnvironment() }

//
//  CoachConnectionView.swift
//  OnPace
//
//  Settings H1. Thin view over CoachConnectionViewModel.
//

import SwiftUI

/// Probe used when no live coach client is wired (previews, UI-test scenarios): answers from the injected mock status.
struct PreviewCoachProbe: CoachConnectionProbing {
    let status: CoachConnectionStatus

    func test(config: LLMConfig, apiKey: String?) async -> CoachConnectionReport {
        try? await Task.sleep(for: .milliseconds(600))
        switch status {
        case .connected(let ms):
            return CoachConnectionReport(success: true, latencyMs: ms, modelFound: true, jsonMode: .jsonSchema, errorMessage: nil)
        default:
            return CoachConnectionReport(success: false, latencyMs: nil, modelFound: nil, jsonMode: nil, errorMessage: "The Internet connection appears to be offline.")
        }
    }

    func fetchModels(config: LLMConfig, apiKey: String?) async throws -> [String] {
        if case .connected = status { return ["llama-3.3-70b-instruct", "qwen3-32b"] }
        throw LLMError.unreachable("offline")
    }
}

struct CoachConnectionScreen: View {
    @Environment(DependencyContainer.self) private var deps

    var body: some View { CoachConnectionContent(deps: deps) }
}

private struct CoachConnectionContent: View {
    @State private var model: CoachConnectionViewModel
    @Environment(AppRouter.self) private var router
    @FocusState private var focus: Field?

    private enum Field: Hashable { case url, key, model, context, extra }

    init(deps: DependencyContainer) {
        let probe: CoachConnectionProbing = deps.usesLiveCoachClient ? LiveCoachConnectionProbe() : PreviewCoachProbe(status: deps.llmClient.connectionStatus)
        _model = State(initialValue: CoachConnectionViewModel(
            store: deps.llmConfigStore,
            keyStorage: deps.apiKeyStorage,
            probe: probe,
            onApply: { deps.applyCoachConfig($0) },
            onStatusChange: { deps.coachStatusDidChange() }))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.lg) {
                Text(Strings.SettingsUI.connectionIntro).font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary)
                connectionGroup
                modelGroup
                optionsGroup
                testSection
                helpGroup
                actions
            }
            .padding(.horizontal, Spacing.screenMargin)
            .padding(.top, Spacing.md)
            .padding(.bottom, Spacing.xxl + Spacing.xl)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .screenBackground()
        .navigationTitle(Strings.Settings.coachConnection)
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: Groups

    private var connectionGroup: some View {
        SettingsGroup(footer: model.urlWarning) {
            FieldRow(title: Strings.SettingsUI.baseURL, error: model.baseURL.isEmpty ? nil : model.urlError) {
                TextField(Strings.SettingsUI.baseURLPlaceholder, text: $model.baseURL)
                    .keyboardType(.URL).textContentType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .focused($focus, equals: .url)
            }
            SettingsDivider()
            FieldRow(title: Strings.SettingsUI.apiKey, hint: keyHint) {
                SecureField(model.hasSavedKey && !model.keyMarkedForRemoval ? "••••••••" : Strings.SettingsUI.apiKeyPlaceholder, text: $model.apiKey)
                    .textContentType(.password).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .focused($focus, equals: .key)
            }
            if model.hasSavedKey && !model.keyMarkedForRemoval {
                SettingsDivider()
                Button(role: .destructive) { model.removeSavedKey() } label: {
                    Text(Strings.SettingsUI.removeKey).settingsRowChrome()
                }
            }
        }
    }

    private var keyHint: String {
        if model.keyMarkedForRemoval { return Strings.SettingsUI.keyRemoved }
        return model.hasSavedKey ? Strings.SettingsUI.apiKeySaved : Strings.SettingsUI.helpOptional
    }

    private var modelGroup: some View {
        SettingsGroup {
            FieldRow(title: Strings.SettingsUI.modelName, error: nil) {
                TextField(Strings.SettingsUI.modelPlaceholder, text: $model.modelName)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .focused($focus, equals: .model)
            }
            SettingsDivider()
            Button {
                focus = nil
                Task { await model.fetchModels() }
            } label: {
                HStack {
                    Label(model.modelsState == .loading ? Strings.SettingsUI.fetchingModels : Strings.SettingsUI.fetchModels, systemImage: "arrow.down.circle")
                    Spacer(minLength: 0)
                    if model.modelsState == .loading { ProgressView() }
                }
                .settingsRowChrome()
            }
            .disabled(model.urlError != nil || model.modelsState == .loading)
            modelsList
        }
    }

    @ViewBuilder private var modelsList: some View {
        switch model.modelsState {
        case .loaded(let names):
            SettingsDivider()
            if names.isEmpty {
                Text(Strings.SettingsUI.noModels).font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary).settingsRowChrome()
            } else {
                ForEach(names, id: \.self) { name in
                    Button { model.modelName = name } label: {
                        HStack {
                            Text(name).font(AppFont.body).foregroundStyle(ThemeColors.textPrimary).multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                            if name == model.modelName { Image(systemName: "checkmark").foregroundStyle(ThemeColors.accent).accessibilityLabel(Strings.SettingsUI.selected) }
                        }
                        .settingsRowChrome()
                    }
                }
            }
        case .failed(let message):
            SettingsDivider()
            Label(message, systemImage: "exclamationmark.circle.fill").font(AppFont.caption).foregroundStyle(ThemeColors.danger).settingsRowChrome()
        case .idle, .loading:
            EmptyView()
        }
    }

    private var optionsGroup: some View {
        SettingsGroup(title: Strings.SettingsUI.advanced) {
            ToggleRow(title: Strings.SettingsUI.jsonSchemaMode, isOn: $model.useJSONSchemaMode)
            SettingsDivider()
            ToggleRow(title: Strings.SettingsUI.stripThinking, isOn: $model.stripThinking)
            SettingsDivider()
            ToggleRow(title: Strings.SettingsUI.streamResponses, isOn: $model.streamChat)
            SettingsDivider()
            FieldRow(title: Strings.SettingsUI.contextSize, error: model.contextError) {
                TextField("131072", text: $model.contextSizeText).keyboardType(.numberPad).focused($focus, equals: .context)
            }
            SettingsDivider()
            VStack(alignment: .leading, spacing: Spacing.xs) {
                HStack {
                    Text(Strings.SettingsUI.temperature).font(AppFont.body)
                    Spacer(minLength: 0)
                    Text(String(format: "%.1f", model.temperature)).numeral(.body, weight: .medium).foregroundStyle(ThemeColors.textSecondary)
                }
                Slider(value: $model.temperature, in: 0...1, step: 0.1)
                    .accessibilityLabel(Strings.SettingsUI.temperature)
                    .accessibilityValue(String(format: "%.1f", model.temperature))
            }
            .settingsRowChrome()
            SettingsDivider()
            FieldRow(title: Strings.SettingsUI.extraBody, error: model.extraBodyError, hint: Strings.SettingsUI.extraBodyHint) {
                TextField("{\"chat_template_kwargs\": {\"enable_thinking\": false}}", text: $model.extraBodyText, axis: .vertical)
                    .lineLimit(1...4).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .font(.system(.callout, design: .monospaced)).focused($focus, equals: .extra)
            }
        }
    }

    @ViewBuilder private var testSection: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            Button {
                focus = nil
                Task { await model.testConnection() }
            } label: {
                HStack(spacing: Spacing.sm) {
                    if model.testState == .running { ProgressView().tint(ThemeColors.accent) }
                    Text(model.testState == .running ? Strings.SettingsUI.testing : Strings.SettingsUI.testConnection)
                }
            }
            .buttonStyle(.secondary)
            .disabled(!model.canTest || model.testState == .running)

            if let result = model.resultPresentation {
                StatusBanner(kind: result.success ? .success : .error, title: result.title,
                             lines: result.lines.map { ($0.symbol, $0.text) })
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .motion(value: model.resultPresentation)
        .accessibilityElement(children: .contain)
    }

    private var helpGroup: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            Label(Strings.SettingsUI.helpTitle, systemImage: "network").font(AppFont.headline)
            ForEach([Strings.SettingsUI.helpTailscale, Strings.SettingsUI.helpHTTPS, Strings.SettingsUI.helpHTTP], id: \.self) { line in
                Text(line).font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Spacing.md)
        .background(ThemeColors.surfaceMuted, in: RoundedRectangle(cornerRadius: Radius.card - 4, style: .continuous))
    }

    private var actions: some View {
        VStack(spacing: Spacing.sm) {
            if let error = model.saveError {
                Label(error, systemImage: "exclamationmark.circle.fill").font(AppFont.callout).foregroundStyle(ThemeColors.danger)
            }
            Button(Strings.SettingsUI.save) {
                focus = nil
                if model.save() { router.showToast(.success(Strings.SettingsUI.saved)) }
            }
            .buttonStyle(.primary)
            .disabled(!model.canSave || !model.hasUnsavedChanges)
            if model.hasUnsavedChanges {
                Text(Strings.SettingsUI.unsavedChanges).font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary)
            }
            Button(Strings.SettingsUI.resetDefaults, role: .destructive) { model.resetToDefaults() }
                .font(AppFont.label).frame(minHeight: Spacing.minTap)
        }
    }
}

#Preview("Connected") { NavigationStack { CoachConnectionScreen() }.previewEnvironment(coach: .connected(latencyMs: 180)) }
#Preview("Offline, dark") { NavigationStack { CoachConnectionScreen() }.previewEnvironment(coach: .offline(reason: "x")).preferredColorScheme(.dark) }
#Preview("AX5") { NavigationStack { CoachConnectionScreen() }.previewEnvironment().dynamicTypeSize(.accessibility5) }

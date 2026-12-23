//
//  OnboardingCoachConnection.swift
//  OnPace
//
//  B4 coach step: URL, key, model, Test connection. Collapsed by default and entirely skippable: the app works
//  the same without a coach. Reuses the Settings view model, so validation, Keychain storage and the probe are
//  the same code as Coach Connection (H1).
//

import SwiftUI

struct OnboardingCoachConnection: View {
    let deps: DependencyContainer
    @State private var model: CoachConnectionViewModel
    @State private var expanded = false
    @State private var saved = false
    @FocusState private var focused: Bool

    init(deps: DependencyContainer) {
        self.deps = deps
        let probe: CoachConnectionProbing = deps.usesLiveCoachClient ? LiveCoachConnectionProbe() : PreviewCoachProbe(status: deps.llmClient.connectionStatus)
        _model = State(initialValue: CoachConnectionViewModel(
            store: deps.llmConfigStore, keyStorage: deps.apiKeyStorage, probe: probe,
            onApply: { deps.applyCoachConfig($0) }, onStatusChange: { deps.coachStatusDidChange() }))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            if !expanded {
                Button(Strings.Setup.coachSetUp) { expanded = true }.buttonStyle(.secondary)
            } else {
                SettingsGroup(footer: model.urlWarning) {
                    FieldRow(title: Strings.SettingsUI.baseURL, error: model.baseURL.isEmpty ? nil : model.urlError) {
                        TextField(Strings.SettingsUI.baseURLPlaceholder, text: $model.baseURL)
                            .keyboardType(.URL).textContentType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                            .focused($focused)
                    }
                    SettingsDivider()
                    FieldRow(title: Strings.SettingsUI.apiKey, hint: Strings.SettingsUI.helpOptional) {
                        SecureField(Strings.SettingsUI.apiKeyPlaceholder, text: $model.apiKey)
                            .textContentType(.password).textInputAutocapitalization(.never).autocorrectionDisabled()
                    }
                    SettingsDivider()
                    FieldRow(title: Strings.SettingsUI.modelName) {
                        TextField(Strings.SettingsUI.modelPlaceholder, text: $model.modelName)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                    }
                }
                Button {
                    focused = false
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
                    Label(result.title, systemImage: result.success ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .font(AppFont.label).foregroundStyle(result.success ? ThemeColors.success : ThemeColors.danger)
                    ForEach(result.lines) { line in
                        Label(line.text, systemImage: line.symbol).font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary)
                    }
                }
                Button(Strings.Setup.coachSaveUse) { saved = model.save() }
                    .buttonStyle(.primary).disabled(!model.canSave || !model.hasUnsavedChanges)
                if saved {
                    Label(Strings.Setup.coachSaved, systemImage: "checkmark.circle.fill").font(AppFont.label).foregroundStyle(ThemeColors.success)
                }
                if let error = model.saveError { Text(error).font(AppFont.caption).foregroundStyle(ThemeColors.danger) }
                Button(Strings.Setup.coachHide) { expanded = false }.font(AppFont.label).frame(minHeight: Spacing.minTap)
            }
        }
    }
}

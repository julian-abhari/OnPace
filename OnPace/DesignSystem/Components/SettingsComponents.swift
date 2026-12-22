//
//  SettingsComponents.swift
//  OnPace
//
//  Building blocks for settings-style screens: a titled card of rows, field and toggle rows, a status banner.
//

import SwiftUI

/// A titled group of rows on a card. Rows are separated by hairlines.
struct SettingsGroup<Content: View>: View {
    var title: String?
    var footer: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            if let title {
                Text(title).font(AppFont.label).foregroundStyle(ThemeColors.textSecondary)
                    .textCase(nil).padding(.horizontal, Spacing.xs)
                    .accessibilityAddTraits(.isHeader)
            }
            VStack(spacing: 0) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
                .card()
            if let footer {
                Text(footer).font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary)
                    .padding(.horizontal, Spacing.xs).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Row padding + minimum tap height shared by the row types below.
private struct RowChrome: ViewModifier {
    func body(content: Content) -> some View {
        content.padding(.horizontal, Spacing.md).padding(.vertical, Spacing.sm + Spacing.xs)
            .frame(maxWidth: .infinity, minHeight: Spacing.minTap, alignment: .leading)
    }
}

extension View {
    func settingsRowChrome() -> some View { modifier(RowChrome()) }
}

struct SettingsDivider: View {
    var body: some View { Divider().padding(.leading, Spacing.md) }
}

/// Caption above a text field, with an optional inline error underneath.
struct FieldRow<Field: View>: View {
    let title: String
    var error: String?
    var hint: String?
    @ViewBuilder var field: Field

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text(title).font(AppFont.caption.weight(.semibold)).foregroundStyle(ThemeColors.textSecondary)
            field.font(AppFont.body).frame(minHeight: Spacing.minTap - Spacing.md)
            if let error {
                Label(error, systemImage: "exclamationmark.circle.fill")
                    .font(AppFont.caption).foregroundStyle(ThemeColors.danger)
                    .fixedSize(horizontal: false, vertical: true)
            } else if let hint {
                Text(hint).font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .settingsRowChrome()
        .accessibilityElement(children: .contain)
    }
}

/// Toggle with an optional explanation underneath.
struct ToggleRow: View {
    let title: String
    var detail: String?
    @Binding var isOn: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Toggle(title, isOn: $isOn).font(AppFont.body).tint(ThemeColors.accent)
            if let detail {
                Text(detail).font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .settingsRowChrome()
    }
}

/// Label/value row, optionally tappable.
struct ValueRow: View {
    let title: String
    let value: String
    var symbol: String?
    var detail: String?

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xs)) : AnyLayout(HStackLayout(spacing: Spacing.md))
        VStack(alignment: .leading, spacing: Spacing.xs) {
            layout {
                if let symbol { Image(systemName: symbol).foregroundStyle(ThemeColors.accent).frame(width: 28).accessibilityHidden(true) }
                Text(title).font(AppFont.body)
                if !typeSize.isAccessibilitySize { Spacer(minLength: Spacing.sm) }
                Text(value).font(AppFont.body).foregroundStyle(ThemeColors.textSecondary).multilineTextAlignment(.trailing)
            }
            if let detail {
                Text(detail).font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .settingsRowChrome()
        .accessibilityElement(children: .combine)
    }
}

/// Inline banner: icon + text, tinted. Never colour alone.
struct StatusBanner: View {
    enum Kind { case success, warning, error, info
        var symbol: String {
            switch self {
            case .success: "checkmark.circle.fill"
            case .warning: "exclamationmark.triangle.fill"
            case .error: "xmark.octagon.fill"
            case .info: "info.circle.fill"
            }
        }
        var tint: Color {
            switch self {
            case .success: ThemeColors.success
            case .warning: ThemeColors.warn
            case .error: ThemeColors.danger
            case .info: ThemeColors.info
            }
        }
    }

    let kind: Kind
    let title: String
    var lines: [(symbol: String, text: String)] = []

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            Label(title, systemImage: kind.symbol).font(AppFont.headline).foregroundStyle(kind.tint)
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                Label { Text(line.text).fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: line.symbol).frame(width: 22) }
                    .font(AppFont.callout).foregroundStyle(ThemeColors.textPrimary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Spacing.md)
        .background(kind.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: Radius.card - 4, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

#Preview("Light") { SettingsGallery() }
#Preview("Dark") { SettingsGallery().preferredColorScheme(.dark) }
#Preview("AX5") { SettingsGallery().dynamicTypeSize(.accessibility5) }

private struct SettingsGallery: View {
    @State private var on = true
    @State private var text = ""
    var body: some View {
        ComponentGallery {
            SettingsGroup(title: "Coach", footer: "Footer text explains the group.") {
                FieldRow(title: "Base URL", error: "Enter your server's base URL.") { TextField("https://", text: $text) }
                SettingsDivider()
                ToggleRow(title: "Stream responses", detail: "Show the reply as it is written.", isOn: $on)
                SettingsDivider()
                ValueRow(title: "Units", value: "Miles", symbol: "ruler")
            }
            StatusBanner(kind: .success, title: "Connected", lines: [("bolt.fill", "Answered in 180 ms")])
            StatusBanner(kind: .error, title: "Not connected", lines: [("xmark.circle", "Can't reach your coach. Is Tailscale on?")])
        }
    }
}

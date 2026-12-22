//
//  SelectableDiffRow.swift
//  OnPace
//

import SwiftUI

/// A `DiffRow` with a checkbox, for "Apply some". Whole row is the tap target (>= 44 pt); state is a symbol
/// plus the VoiceOver value, never colour alone.
struct SelectableDiffRow: View {
    let label: String
    let before: String
    let after: String
    @Binding var isSelected: Bool
    var isEnabled = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button {
            withMotion(Motion.quick, reduceMotion: reduceMotion) { isSelected.toggle() }
        } label: {
            HStack(alignment: .center, spacing: Spacing.md) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? ThemeColors.accent : ThemeColors.textTertiary)
                    .accessibilityHidden(true)
                DiffRow(label: label, before: before, after: after)
                    .opacity(isSelected ? 1 : 0.55)
            }
            .frame(minHeight: Spacing.minTap)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Strings.Components.diffAccessibility(label: label, before: before, after: after))
        .accessibilityValue(isSelected ? Strings.Common.selected : Strings.Common.notSelected)
        .accessibilityHint(Strings.PlanAdjust.diffSelect(label))
        .accessibilityAddTraits(.isButton)
    }
}

#Preview("Light") { SelectableDiffGallery() }
#Preview("Dark") { SelectableDiffGallery().preferredColorScheme(.dark) }
#Preview("AX5") { SelectableDiffGallery().dynamicTypeSize(.accessibility5) }

private struct SelectableDiffGallery: View {
    @State private var a = true
    @State private var b = false
    var body: some View {
        ComponentGallery {
            SelectableDiffRow(label: "Wed", before: "Tempo 3.7 mi", after: "Easy 3.0 mi", isSelected: $a)
            SelectableDiffRow(label: "Mon", before: "Easy 3.1 mi", after: "Easy 2.5 mi", isSelected: $b)
        }
    }
}

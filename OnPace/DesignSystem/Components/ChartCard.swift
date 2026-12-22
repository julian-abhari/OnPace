//
//  ChartCard.swift
//  OnPace
//
//  Card shell for a chart: title, optional one-line takeaway, the chart, and a "Show data table" fallback so every
//  chart is readable without seeing it (VoiceOver users also get an audio graph through ChartAudioDescriptor).
//

import SwiftUI

/// A plain table of chart values. Cells that are `noDataText` render muted so absence is visible, not hidden or zero.
struct ChartDataTable: View {
    let columns: [String]
    let rows: [[String]]
    var noDataText: String = Strings.ProgressUI.noDataCell

    var body: some View {
        VStack(spacing: 0) {
            row(columns, header: true)
            ForEach(Array(rows.enumerated()), id: \.offset) { _, cells in
                Divider()
                row(cells, header: false)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func row(_ cells: [String], header: Bool) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.sm) { cellViews(cells, header: header) }
            VStack(alignment: .leading, spacing: Spacing.xxs) { cellViews(cells, header: header) }
        }
        .padding(.vertical, Spacing.sm)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(header ? .isHeader : [])
    }

    @ViewBuilder private func cellViews(_ cells: [String], header: Bool) -> some View {
        ForEach(Array(cells.enumerated()), id: \.offset) { index, cell in
            Text(cell)
                .font(header ? AppFont.caption.weight(.semibold) : AppFont.numeral(.footnote, weight: .regular))
                .foregroundStyle(header || cell != noDataText ? ThemeColors.textSecondary : ThemeColors.textTertiary)
                .frame(maxWidth: .infinity, alignment: index == 0 ? .leading : .trailing)
        }
    }
}

struct ChartCard<Content: View>: View {
    let title: String
    var subtitle: String?
    var takeaway: String?
    var tableColumns: [String] = []
    var tableRows: [[String]] = []
    @ViewBuilder var content: Content

    @State private var showsTable = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(title).font(AppFont.headline).accessibilityAddTraits(.isHeader)
                if let subtitle { Text(subtitle).font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary) }
            }
            if let takeaway {
                Text(takeaway).font(AppFont.callout).foregroundStyle(ThemeColors.textPrimary).fixedSize(horizontal: false, vertical: true)
            }
            content
            if !tableRows.isEmpty {
                Button {
                    withMotion(reduceMotion: reduceMotion) { showsTable.toggle() }
                } label: {
                    Label(showsTable ? Strings.ProgressUI.hideTable : Strings.ProgressUI.showTable,
                          systemImage: showsTable ? "chevron.up" : "tablecells")
                        .font(AppFont.label)
                        .frame(minHeight: Spacing.minTap, alignment: .leading)
                }
                .buttonStyle(.plain)
                .foregroundStyle(ThemeColors.accent)
                if showsTable { ChartDataTable(columns: tableColumns, rows: tableRows) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Spacing.md)
        .card()
    }
}

#Preview("Light") { ChartCardGallery() }
#Preview("Dark") { ChartCardGallery().preferredColorScheme(.dark) }
#Preview("AX5") { ChartCardGallery().dynamicTypeSize(.accessibility5) }

private struct ChartCardGallery: View {
    var body: some View {
        ComponentGallery {
            ChartCard(title: "Weekly volume", subtitle: "Last 4 weeks, planned vs. actual", takeaway: "12.4 mi this week",
                      tableColumns: ["Week", "Planned", "Actual"],
                      tableRows: [["12/7", "15.0 mi", "14.2 mi"], ["12/14", "18.0 mi", Strings.ProgressUI.noDataCell]]) {
                RoundedRectangle(cornerRadius: Radius.small).fill(ThemeColors.surfaceMuted).frame(height: 140)
            }
        }
    }
}

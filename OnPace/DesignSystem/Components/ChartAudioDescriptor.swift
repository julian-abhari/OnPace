//
//  ChartAudioDescriptor.swift
//  OnPace
//
//  Audio graph support (AXChartDescriptor) for the Progress charts. Missing values are passed as nil points, so the
//  audio graph says "no data" instead of playing a zero.
//

import SwiftUI
import Accessibility

struct ChartAudioDescriptor: AXChartDescriptorRepresentable {
    struct Series {
        let name: String
        let values: [Double?]
    }

    let title: String
    let summary: String
    let xTitle: String
    let yTitle: String
    let categories: [String]
    let series: [Series]
    /// Spoken form of a y value ("12.4 mi").
    let valueText: (Double) -> String

    func makeChartDescriptor() -> AXChartDescriptor {
        let all = series.flatMap(\.values).compactMap { $0 }
        let low = all.min() ?? 0
        let high = all.max() ?? 1
        let xAxis = AXCategoricalDataAxisDescriptor(title: xTitle, categoryOrder: categories)
        let yAxis = AXNumericDataAxisDescriptor(title: yTitle, range: low...(high > low ? high : low + 1),
                                                gridlinePositions: []) { valueText($0) }
        let descriptors = series.map { series in
            AXDataSeriesDescriptor(name: series.name, isContinuous: false, dataPoints: zip(categories, series.values).map { category, value in
                AXDataPoint(x: category, y: value, additionalValues: [], label: value == nil ? "\(category): \(Strings.ProgressUI.noDataCell)" : nil)
            })
        }
        return AXChartDescriptor(title: title, summary: summary, xAxis: xAxis, yAxis: yAxis, additionalAxes: [], series: descriptors)
    }
}

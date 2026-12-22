//
//  ConfirmDestructive.swift
//  OnPace
//

import SwiftUI

/// A pending destructive confirmation. Set one on the router (or any `@State`) and attach `.confirmDestructive`.
struct ConfirmRequest: Identifiable {
    let id = UUID()
    let title: String
    let message: String
    let actionTitle: String
    let perform: () -> Void

    static func replacePlan(perform: @escaping () -> Void) -> ConfirmRequest {
        ConfirmRequest(title: Strings.Confirm.replacePlanTitle, message: Strings.Confirm.replacePlanMessage,
                       actionTitle: Strings.Confirm.replacePlanAction, perform: perform)
    }
    static func deleteAllData(perform: @escaping () -> Void) -> ConfirmRequest {
        ConfirmRequest(title: Strings.Confirm.deleteDataTitle, message: Strings.Confirm.deleteDataMessage,
                       actionTitle: Strings.Confirm.deleteDataAction, perform: perform)
    }
    static func resetWatchWorkouts(perform: @escaping () -> Void) -> ConfirmRequest {
        ConfirmRequest(title: Strings.Confirm.resetWatchTitle, message: Strings.Confirm.resetWatchMessage,
                       actionTitle: Strings.Confirm.resetWatchAction, perform: perform)
    }
}

extension View {
    /// Plain confirmation dialog with a destructive action and a Cancel.
    func confirmDestructive(_ request: Binding<ConfirmRequest?>) -> some View {
        confirmationDialog(
            request.wrappedValue?.title ?? "",
            isPresented: Binding(get: { request.wrappedValue != nil }, set: { if !$0 { request.wrappedValue = nil } }),
            titleVisibility: .visible,
            presenting: request.wrappedValue
        ) { item in
            Button(item.actionTitle, role: .destructive) { item.perform() }
            Button(Strings.Common.cancel, role: .cancel) {}
        } message: { item in
            Text(item.message)
        }
    }
}

#Preview("Light") { ConfirmGallery() }
#Preview("Dark") { ConfirmGallery().preferredColorScheme(.dark) }
#Preview("AX5") { ConfirmGallery().dynamicTypeSize(.accessibility5) }

private struct ConfirmGallery: View {
    @State private var request: ConfirmRequest?
    var body: some View {
        ComponentGallery {
            Button("Replace plan") { request = .replacePlan {} }.buttonStyle(.secondary)
        }
        .confirmDestructive($request)
    }
}

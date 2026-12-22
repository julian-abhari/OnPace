//
//  SettingsViewModel.swift
//  OnPace
//
//  Settings root: Your data (export / delete) and About.
//

import Foundation
import Observation

@MainActor @Observable
final class SettingsViewModel {
    private(set) var exportURL: URL?
    private(set) var errorMessage: String?
    private(set) var isDeleting = false

    private let data: LocalDataManaging

    init(data: LocalDataManaging) { self.data = data }

    func prepareExport() {
        errorMessage = nil
        do { exportURL = try data.exportJSON() } catch {
            exportURL = nil
            errorMessage = Strings.SettingsUI.exportFailed
        }
    }

    func clearExport() { exportURL = nil }

    /// True when everything was removed.
    func deleteAll() async -> Bool {
        errorMessage = nil
        isDeleting = true
        defer { isDeleting = false }
        do { try await data.deleteAll(); return true } catch {
            errorMessage = Strings.SettingsUI.deleteFailed
            return false
        }
    }

    static func appVersion(bundle: Bundle = .main) -> (version: String, build: String) {
        (bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0",
         bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1")
    }
}

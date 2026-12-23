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

    /// Called when the share sheet closes: the exported file holds the user's runs and plan, so it does not stay in the temp folder.
    func clearExport() {
        exportURL = nil
        data.removeExportFile()
    }

    /// nil when the delete failed (see `errorMessage`); otherwise everything local is gone, and the outcome says
    /// whether Watch workouts still have to be removed by hand.
    func deleteAll() async -> DeleteAllOutcome? {
        errorMessage = nil
        isDeleting = true
        defer { isDeleting = false }
        do { return try await data.deleteAll() } catch {
            errorMessage = Strings.SettingsUI.deleteFailed
            return nil
        }
    }

    static func appVersion(bundle: Bundle = .main) -> (version: String, build: String) {
        (bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0",
         bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1")
    }
}

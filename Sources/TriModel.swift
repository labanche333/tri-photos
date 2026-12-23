import Photos
import SwiftUI

@MainActor
final class TriModel: ObservableObject {
    enum Access { case unknown, full, limited, denied }

    private enum Key {
        static let toDelete = "toDelete"
        static let kept = "kept"
        static let cleanDays = "cleanDays"
        static let sensitivity = "sensitivity"
    }

    @Published private(set) var access = Access.unknown
    @Published private(set) var queue: [PhotoGroup] = []
    @Published private(set) var scannedDays = 0
    @Published private(set) var totalDays = 0
    @Published private(set) var isScanning = false
    @Published private(set) var toDelete: [String] {
        didSet { UserDefaults.standard.set(toDelete, forKey: Key.toDelete) }
    }
    @Published private(set) var history: [PhotoGroup] = []
    @Published var errorMessage: String?
    @Published var sensitivity: Sensitivity {
        didSet {
            guard sensitivity != oldValue else { return }
            UserDefaults.standard.set(sensitivity.rawValue, forKey: Key.sensitivity)
            cleanDays = [:]
            startScan()
        }
    }

    /// Photos déjà triées et gardées : elles ne sont plus proposées.
    private var kept: Set<String> {
        didSet { UserDefaults.standard.set(Array(kept), forKey: Key.kept) }
    }
    /// Journées sans groupe à trier, avec leur nombre de photos : inutile de les réanalyser.
    private var cleanDays: [String: Int] {
        didSet { UserDefaults.standard.set(cleanDays, forKey: Key.cleanDays) }
    }
    private var scanTask: Task<Void, Never>?
    private var scanID = 0

    init() {
        let defaults = UserDefaults.standard
        toDelete = defaults.stringArray(forKey: Key.toDelete) ?? []
        kept = Set(defaults.stringArray(forKey: Key.kept) ?? [])
        cleanDays = defaults.dictionary(forKey: Key.cleanDays) as? [String: Int] ?? [:]
        sensitivity = Sensitivity(rawValue: defaults.string(forKey: Key.sensitivity) ?? "") ?? .normal
    }

    func start() async {
        guard access == .unknown else { return }
        switch await PHPhotoLibrary.requestAuthorization(for: .readWrite) {
        case .authorized: access = .full
        case .limited: access = .limited
        default: access = .denied
        }
        guard access != .denied else { return }
        toDelete = PhotoScanner.assets(withIDs: toDelete).map(\.localIdentifier)
        startScan()
    }

    func startScan() {
        guard access == .full || access == .limited else { return }
        scanTask?.cancel()
        scanID += 1
        queue = []
        history = []
        scannedDays = 0
        totalDays = 0
        isScanning = true

        let id = scanID
        let excluded = kept.union(toDelete)
        let clean = cleanDays
        let maxDistance = sensitivity.maxDistance

        scanTask = Task.detached(priority: .userInitiated) { [weak self] in
            let days = PhotoScanner.days(excluding: excluded)
                .filter { $0.assets.count > 1 && clean[$0.key] != $0.assets.count }
            await self?.scanStarted(id: id, totalDays: days.count)
            for day in days {
                if Task.isCancelled { return }
                let result = PhotoScanner.groups(in: day, maxDistance: maxDistance)
                await self?.dayScanned(id: id, day: day, result: result)
            }
            await self?.scanFinished(id: id)
        }
    }

    /// Garde les photos choisies et met les autres du groupe en attente de suppression.
    func decide(keeping ids: Set<String>) {
        guard let group = queue.first, !ids.isEmpty else { return }
        let all = group.assets.map(\.localIdentifier)
        kept.formUnion(all.filter { ids.contains($0) })
        toDelete.append(contentsOf: all.filter { !ids.contains($0) })
        history.append(group)
        queue.removeFirst()
    }

    func undo() {
        guard let group = history.popLast() else { return }
        let ids = Set(group.assets.map(\.localIdentifier))
        kept.subtract(ids)
        toDelete.removeAll { ids.contains($0) }
        queue.insert(group, at: 0)
    }

    /// Retire une photo de la liste de suppression.
    func rescue(_ id: String) {
        toDelete.removeAll { $0 == id }
        kept.insert(id)
    }

    func deletePending() async {
        let ids = toDelete
        guard !ids.isEmpty else { return }
        do {
            try await PhotoScanner.delete(ids: ids)
            let deleted = Set(ids)
            toDelete.removeAll { deleted.contains($0) }
            history = []
        } catch {
            if (error as? PHPhotosError)?.code == .userCancelled { return }
            errorMessage = "Suppression impossible : \(error.localizedDescription)"
        }
    }

    private func scanStarted(id: Int, totalDays: Int) {
        guard id == scanID else { return }
        self.totalDays = totalDays
    }

    private func dayScanned(id: Int, day: PhotoDay, result: DayResult) {
        guard id == scanID else { return }
        scannedDays += 1
        queue.append(contentsOf: result.groups)
        if result.isComplete && result.groups.isEmpty {
            cleanDays[day.key] = day.assets.count
        }
    }

    private func scanFinished(id: Int) {
        guard id == scanID else { return }
        isScanning = false
    }
}

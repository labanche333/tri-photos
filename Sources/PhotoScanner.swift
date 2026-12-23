import Photos
import UIKit
import Vision

struct PhotoDay {
    let key: String
    let date: Date
    let assets: [PHAsset]
}

struct PhotoGroup: Identifiable {
    let id: String
    let date: Date
    let assets: [PHAsset]
}

struct DayResult {
    let groups: [PhotoGroup]
    /// Faux si l'analyse a été interrompue ou si une photo n'a pas pu être lue.
    let isComplete: Bool
}

enum Sensitivity: String, CaseIterable, Identifiable {
    case strict, normal, wide

    var id: String { rawValue }

    var title: String {
        switch self {
        case .strict: return "Presque identiques"
        case .normal: return "Similaires"
        case .wide: return "Assez proches"
        }
    }

    /// Distance maximale entre deux empreintes Vision pour les dire similaires.
    /// Valeurs de départ, à ajuster selon les résultats sur de vraies photos.
    var maxDistance: Float {
        switch self {
        case .strict: return 0.35
        case .normal: return 0.5
        case .wide: return 0.65
        }
    }
}

enum PhotoScanner {
    /// Photos regroupées par journée, de la plus récente à la plus ancienne.
    static func days(excluding excluded: Set<String>) -> [PhotoDay] {
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        let result = PHAsset.fetchAssets(with: .image, options: options)

        let calendar = Calendar.current
        var days: [PhotoDay] = []
        var currentDay: Date?
        var currentAssets: [PHAsset] = []

        func closeDay() {
            if let day = currentDay, !currentAssets.isEmpty {
                days.append(PhotoDay(key: dayKey(day, calendar), date: day, assets: currentAssets))
            }
            currentAssets = []
        }

        for index in 0..<result.count {
            let asset = result.object(at: index)
            guard let created = asset.creationDate,
                  !excluded.contains(asset.localIdentifier) else { continue }
            let day = calendar.startOfDay(for: created)
            if day != currentDay {
                closeDay()
                currentDay = day
            }
            currentAssets.append(asset)
        }
        closeDay()
        return days
    }

    /// Chaque photo rejoint le groupe dont la photo de référence est la plus proche.
    static func groups(in day: PhotoDay, maxDistance: Float) -> DayResult {
        var clusters: [(reference: VNFeaturePrintObservation, assets: [PHAsset])] = []
        var isComplete = true

        for asset in day.assets {
            if Task.isCancelled { return DayResult(groups: [], isComplete: false) }
            guard let print = featurePrint(of: asset) else {
                isComplete = false
                continue
            }

            var bestIndex: Int?
            var bestDistance = maxDistance
            for (index, cluster) in clusters.enumerated() {
                var distance: Float = 0
                do {
                    try cluster.reference.computeDistance(&distance, to: print)
                } catch {
                    continue
                }
                if distance <= bestDistance {
                    bestDistance = distance
                    bestIndex = index
                }
            }

            if let bestIndex {
                clusters[bestIndex].assets.append(asset)
            } else {
                clusters.append((reference: print, assets: [asset]))
            }
        }

        let groups = clusters
            .filter { $0.assets.count > 1 }
            .map { cluster in
                PhotoGroup(
                    id: cluster.assets[0].localIdentifier,
                    date: day.date,
                    assets: Array(cluster.assets.reversed())
                )
            }
        return DayResult(groups: groups, isComplete: isComplete)
    }

    static func assets(withIDs ids: [String]) -> [PHAsset] {
        let result = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
        return (0..<result.count).map { result.object(at: $0) }
    }

    /// iOS affiche sa propre confirmation, puis place les photos dans « Supprimés récemment ».
    static func delete(ids: [String]) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            let result = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
            PHAssetChangeRequest.deleteAssets(result)
        }
    }

    private static func dayKey(_ date: Date, _ calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    private static func featurePrint(of asset: PHAsset) -> VNFeaturePrintObservation? {
        autoreleasepool { () -> VNFeaturePrintObservation? in
            // La version locale suffit : aucune photo n'est téléchargée d'iCloud pour l'analyse.
            guard let image = localImage(asset, mode: .highQualityFormat)
                    ?? localImage(asset, mode: .fastFormat) else { return nil }
            let request = VNGenerateImageFeaturePrintRequest()
            let handler = VNImageRequestHandler(cgImage: image, options: [:])
            do {
                try handler.perform([request])
            } catch {
                return nil
            }
            return request.results?.first
        }
    }

    private static func localImage(_ asset: PHAsset, mode: PHImageRequestOptionsDeliveryMode) -> CGImage? {
        let options = PHImageRequestOptions()
        options.isSynchronous = true
        options.isNetworkAccessAllowed = false
        options.deliveryMode = mode
        options.resizeMode = .fast

        var image: UIImage?
        PHImageManager.default().requestImage(
            for: asset,
            targetSize: CGSize(width: 360, height: 360),
            contentMode: .aspectFit,
            options: options
        ) { result, _ in
            image = result
        }
        return image?.cgImage
    }
}

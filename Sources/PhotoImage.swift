import Photos
import SwiftUI

/// Vignette carrée.
struct PhotoTile: View {
    let asset: PHAsset

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay { PhotoImage(asset: asset, pixels: 600, fills: true) }
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
    }
}

/// Charge une photo de la photothèque, depuis iCloud au besoin.
struct PhotoImage: View {
    let asset: PHAsset
    let pixels: CGFloat
    let fills: Bool

    @State private var image: UIImage?
    @State private var requestID: PHImageRequestID?

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: fills ? .fill : .fit)
            } else {
                ProgressView()
            }
        }
        .onAppear(perform: load)
        .onDisappear {
            if let requestID {
                PHImageManager.default().cancelImageRequest(requestID)
            }
        }
    }

    private func load() {
        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.isNetworkAccessAllowed = true
        requestID = PHImageManager.default().requestImage(
            for: asset,
            targetSize: CGSize(width: pixels, height: pixels),
            contentMode: fills ? .aspectFill : .aspectFit,
            options: options
        ) { result, _ in
            if let result { image = result }
        }
    }
}

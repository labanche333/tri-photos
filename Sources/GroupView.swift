import Photos
import SwiftUI

/// Un groupe de photos similaires : on touche celles à garder, puis on passe au suivant.
struct GroupView: View {
    @EnvironmentObject private var model: TriModel
    let group: PhotoGroup

    @State private var keeping: Set<String> = []
    @State private var zoomed: ZoomedPhoto?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                Text(group.date.formatted(
                    Date.FormatStyle(date: .complete, time: .omitted, locale: Locale(identifier: "fr_CA"))
                ))
                .font(.headline)
                Text("\(group.assets.count) photos similaires. Touche celles à garder.")
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 8)], spacing: 8) {
                ForEach(group.assets, id: \.localIdentifier) { asset in
                    tile(asset)
                }
            }
            .padding(.horizontal)
        }
        .safeAreaInset(edge: .bottom) { actions }
        .fullScreenCover(item: $zoomed) { photo in
            ZoomView(assets: group.assets, keeping: $keeping, current: photo.id)
        }
    }

    private var actions: some View {
        VStack(spacing: 8) {
            Button {
                model.decide(keeping: keeping)
            } label: {
                Text(keeping.isEmpty
                     ? "Choisis au moins une photo"
                     : "Garder \(keeping.count), retirer \(group.assets.count - keeping.count)")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(keeping.isEmpty)

            Button("Tout garder") {
                model.decide(keeping: Set(group.assets.map(\.localIdentifier)))
            }
        }
        .padding()
        .background(.bar)
    }

    private func tile(_ asset: PHAsset) -> some View {
        let id = asset.localIdentifier
        let isKept = keeping.contains(id)
        return PhotoTile(asset: asset)
            .overlay {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(isKept ? Color.green : Color.clear, lineWidth: 4)
            }
            .overlay(alignment: .topTrailing) {
                if isKept {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title2)
                        .foregroundStyle(.white, .green)
                        .padding(8)
                }
            }
            .onTapGesture {
                if isKept { keeping.remove(id) } else { keeping.insert(id) }
            }
            .accessibilityElement()
            .accessibilityLabel("Photo")
            .accessibilityAddTraits(isKept ? [.isButton, .isSelected] : .isButton)
            .overlay(alignment: .bottomTrailing) {
                Button("Agrandir", systemImage: "arrow.up.left.and.arrow.down.right") {
                    zoomed = ZoomedPhoto(id: id)
                }
                .labelStyle(.iconOnly)
                .padding(10)
                .background(.regularMaterial, in: Circle())
                .padding(6)
            }
    }
}

struct ZoomedPhoto: Identifiable {
    let id: String
}

/// Plein écran : on glisse d'une photo à l'autre pour comparer.
struct ZoomView: View {
    @Environment(\.dismiss) private var dismiss
    let assets: [PHAsset]
    @Binding var keeping: Set<String>
    @State var current: String

    var body: some View {
        NavigationStack {
            TabView(selection: $current) {
                ForEach(assets, id: \.localIdentifier) { asset in
                    PhotoImage(asset: asset, pixels: 2000, fills: false)
                        .tag(asset.localIdentifier)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .background(Color.black)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Fermer") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(keeping.contains(current) ? "Gardée ✓" : "Garder") {
                        if keeping.contains(current) {
                            keeping.remove(current)
                        } else {
                            keeping.insert(current)
                        }
                    }
                }
            }
        }
    }
}

/// Dernière vérification avant la suppression.
struct PendingView: View {
    @EnvironmentObject private var model: TriModel
    @Environment(\.dismiss) private var dismiss
    @State private var assets: [PHAsset] = []

    var body: some View {
        NavigationStack {
            ScrollView {
                Text("Touche une photo pour la garder finalement. Après la suppression, elles restent 30 jours dans « Supprimés récemment ».")
                    .foregroundStyle(.secondary)
                    .padding(.horizontal)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 6)], spacing: 6) {
                    ForEach(assets, id: \.localIdentifier) { asset in
                        PhotoTile(asset: asset)
                            .onTapGesture {
                                model.rescue(asset.localIdentifier)
                                assets.removeAll { $0.localIdentifier == asset.localIdentifier }
                            }
                    }
                }
                .padding(.horizontal)
            }
            .navigationTitle("À supprimer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Fermer") { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button(role: .destructive) {
                    Task {
                        await model.deletePending()
                        if model.toDelete.isEmpty { dismiss() }
                    }
                } label: {
                    Text("Supprimer \(model.toDelete.count) photos")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(model.toDelete.isEmpty)
                .padding()
                .background(.bar)
            }
            .alert("Erreur", isPresented: Binding(
                get: { model.errorMessage != nil },
                set: { if !$0 { model.errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(model.errorMessage ?? "")
            }
        }
        .onAppear { assets = PhotoScanner.assets(withIDs: model.toDelete) }
    }
}

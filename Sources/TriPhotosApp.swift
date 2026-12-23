import SwiftUI

@main
struct TriPhotosApp: App {
    @StateObject private var model = TriModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .task { await model.start() }
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var model: TriModel
    @State private var showsPending = false

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Tri Photos")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { toolbarItems }
        }
        .sheet(isPresented: $showsPending) { PendingView() }
    }

    @ViewBuilder
    private var content: some View {
        if model.access == .denied {
            ContentUnavailableView {
                Label("Accès aux photos refusé", systemImage: "lock")
            } description: {
                Text("Autorise l'accès à toutes les photos dans Réglages.")
            } actions: {
                SettingsButton()
            }
        } else if let group = model.queue.first {
            GroupView(group: group)
                .id(group.id)
        } else if model.isScanning || model.access == .unknown {
            ProgressView("Recherche de photos similaires…\nJournée \(model.scannedDays) sur \(model.totalDays)")
                .multilineTextAlignment(.center)
        } else {
            ContentUnavailableView {
                Label("Tout est trié", systemImage: "checkmark.circle")
            } description: {
                Text(model.access == .limited
                     ? "L'app ne voit que les photos que tu as choisies. Autorise l'accès complet dans Réglages."
                     : "Il ne reste aucun groupe de photos similaires.")
            } actions: {
                if model.access == .limited { SettingsButton() }
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbarItems: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button("Annuler le dernier choix", systemImage: "arrow.uturn.backward") {
                model.undo()
            }
            .disabled(model.history.isEmpty)
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button {
                showsPending = true
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "trash")
                    Text("\(model.toDelete.count)")
                }
            }
            .disabled(model.toDelete.isEmpty)
            .accessibilityLabel("\(model.toDelete.count) photos à supprimer")

            Menu("Options", systemImage: "slider.horizontal.3") {
                Picker("Ressemblance", selection: $model.sensitivity) {
                    ForEach(Sensitivity.allCases) { level in
                        Text(level.title).tag(level)
                    }
                }
                Button("Relancer l'analyse", systemImage: "arrow.clockwise") {
                    model.startScan()
                }
            }
        }
    }
}

struct SettingsButton: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        Button("Ouvrir Réglages") {
            if let url = URL(string: UIApplication.openSettingsURLString) {
                openURL(url)
            }
        }
        .buttonStyle(.borderedProminent)
    }
}

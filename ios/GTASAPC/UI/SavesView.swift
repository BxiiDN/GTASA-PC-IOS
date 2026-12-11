import UIKit
import SwiftUI
import UniformTypeIdentifiers

struct SavesView: View {
    let entry: GameEntry
    @State private var files: [SaveFile] = []
    @State private var showImporter = false
    @State private var message: String?
    @State private var shareURL: URL?
    @State private var pendingDelete: SaveFile?

    /// GTA SA PC save files are named GTASAsf1.b … GTASAsf8.b.
    private var importPattern: String? { entry.id == Registry.gtasa.id ? "^GTASAsf[1-8]\\.b$" : nil }

    var body: some View {
        List {
            if files.isEmpty {
                Text("Belum ada simpanan.").foregroundStyle(.secondary)
            }
            ForEach(files) { f in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(f.name).font(.body.monospaced())
                        Text("\(ByteCountFormatter.string(f.size)) · \(f.modified.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Menu {
                        Button { export(f) } label: { Label("Ekspor ke Files", systemImage: "square.and.arrow.up") }
                        Button(role: .destructive) { pendingDelete = f } label: { Label("Hapus", systemImage: "trash") }
                    } label: { Image(systemName: "ellipsis.circle").font(.title3) }
                }
            }
            if let message {
                Text(message).font(.footnote).foregroundStyle(.secondary)
            }
            Section {
                Text("Lokasi: Application Support/Games/\(entry.id)/saves. Ekspor menyalin ke Dokumen/Exports, terlihat di app Files.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Simpanan")
        .toolbar {
            if importPattern != nil {
                Button { showImporter = true } label: { Label("Impor", systemImage: "square.and.arrow.down") }
            }
        }
        .onAppear(perform: reload)
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.data], allowsMultipleSelection: true) { r in
            guard case .success(let urls) = r, let pattern = importPattern else { return }
            let res = SaveStore.importFiles(entry.id, urls: urls, pattern: pattern, maxBytes: 2 * 1024 * 1024)
            message = "Diimpor: \(res.ok.count)" + (res.rejected.isEmpty ? "" : " · ditolak: " + res.rejected.joined(separator: "; "))
            reload()
        }
        .sheet(item: Binding(get: { shareURL.map(ShareItem.init) }, set: { shareURL = $0?.url })) { item in
            ShareSheet(url: item.url)
        }
        .confirmationDialog("Hapus \(pendingDelete?.name ?? "")? Tindakan ini tidak bisa dibatalkan.",
                            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                            titleVisibility: .visible) {
            Button("Hapus", role: .destructive) {
                if let f = pendingDelete { try? SaveStore.delete(f); reload() }
                pendingDelete = nil
            }
        }
    }

    private func reload() { files = SaveStore.list(entry.id) }

    private func export(_ f: SaveFile) {
        do { shareURL = try SaveStore.exportCopy(f) } catch { message = error.localizedDescription }
    }
}

struct ShareItem: Identifiable { let url: URL; var id: URL { url } }

struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

import SwiftUI
import UniformTypeIdentifiers

struct GameDetailView: View {
    let entry: GameEntry
    @State private var installed: InstallRecord?
    @State private var showImporter = false
    @State private var showPlayer = false
    @State private var confirmRemove = false
    @State private var alert: String?
    @StateObject private var job: ImportJob

    init(entry: GameEntry) {
        self.entry = entry
        let spec = entry.data.flatMap { DataSpec.load($0.specResource) }
            ?? DataSpec(id: entry.id, title: entry.title, note: "", required_files: [], required_dirs: [],
                        excluded_extensions: [], max_total_bytes: 0, max_files: 0)
        _job = StateObject(wrappedValue: ImportJob(gameId: entry.id, spec: spec))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                playCard
                if entry.data != nil { dataCard }
                NavigationLink {
                    SavesView(entry: entry)
                } label: {
                    HStack {
                        Label("Simpanan", systemImage: "externaldrive")
                        Spacer()
                        Text("\(SaveStore.list(entry.id).count)").foregroundStyle(.secondary)
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                    .padding(16)
                    .background(Palette.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(.plain)
                SectionCard(title: "Catatan port") {
                    ForEach(entry.notes, id: \.self) { n in
                        Text(n).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(16)
        }
        .background(Color.black)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { installed = ImportJob.installed(entry.id) }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.folder]) { result in
            switch result {
            case .success(let url):
                job.start(folder: url) { ok in if ok { installed = ImportJob.installed(entry.id) } }
            case .failure(let e):
                alert = e.localizedDescription
            }
        }
        .fullScreenCover(isPresented: $showPlayer) { PlayerView(entry: entry) }
        .confirmationDialog("Hapus data game yang diimpor? Simpanan tidak ikut dihapus.", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Hapus data", role: .destructive) {
                do { try ImportJob.remove(entry.id); installed = nil } catch { alert = error.localizedDescription }
            }
        }
        .alert("Terjadi masalah", isPresented: Binding(get: { alert != nil }, set: { if !$0 { alert = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(alert ?? "") }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 16) {
            GameGlyph(entry: entry, size: 72)
            VStack(alignment: .leading, spacing: 6) {
                Text(entry.title).font(.title2.weight(.bold)).fixedSize(horizontal: false, vertical: true)
                Text(entry.subtitle).font(.subheadline).foregroundStyle(.secondary)
                StatusChip(text: entry.chip.0, color: entry.chip.1)
            }
        }
        .padding(.vertical, 6)
    }

    private var playCard: some View {
        SectionCard(title: nil) {
            Button {
                showPlayer = true
            } label: {
                Label("Main", systemImage: "play.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 50)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!entry.playable)
            .accessibilityIdentifier("play")
            if let blocker = entry.blocker {
                Label {
                    Text(blocker).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "lock.fill").foregroundStyle(Palette.blocked)
                }
            }
            Divider().overlay(Palette.hairline)
            KeyValueRow(key: "Tahap port", value: entry.status.label)
            KeyValueRow(key: "Modul native", value: entry.engine == nil ? "tidak ada di build ini" : "terhubung (AOT arm64)")
        }
    }

    private var dataCard: some View {
        SectionCard(title: "Data game") {
            if let rec = installed {
                KeyValueRow(key: "Sumber", value: rec.sourceName)
                KeyValueRow(key: "Isi", value: "\(rec.files) file · \(ByteCountFormatter.string(rec.bytes))")
                KeyValueRow(key: "Diimpor", value: rec.importedAt.formatted(date: .abbreviated, time: .shortened))
                if !rec.skippedExecutables.isEmpty {
                    KeyValueRow(key: "Dilewati (executable)", value: "\(rec.skippedExecutables.count) file")
                }
            } else {
                Text("Pilih folder instalasi PC milik Anda di Files (misalnya dari iCloud Drive atau drive USB). Hanya file data yang disalin; .exe, .dll dan .asi dilewati.")
                    .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            switch job.phase {
            case .idle, .done:
                EmptyView()
            case .failed(let msg):
                Label(msg, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote).foregroundStyle(Palette.blocked)
            default:
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView(value: job.progress)
                    Text(job.detail).font(.caption.monospaced()).foregroundStyle(.secondary).lineLimit(1)
                    Button("Batalkan", role: .cancel) { job.cancel() }.font(.footnote)
                }
            }
            HStack {
                Button {
                    showImporter = true
                } label: {
                    Label(installed == nil ? "Impor dari Files" : "Impor ulang", systemImage: "folder.badge.plus")
                }
                .buttonStyle(.bordered)
                .disabled(job.isRunning)
                Spacer()
                if installed != nil {
                    Button(role: .destructive) { confirmRemove = true } label: { Label("Hapus", systemImage: "trash") }
                        .buttonStyle(.bordered)
                        .disabled(job.isRunning)
                }
            }
        }
    }
}

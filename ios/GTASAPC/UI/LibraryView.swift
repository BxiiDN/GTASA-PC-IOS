import SwiftUI

struct LibraryView: View {
    @State private var query = ""
    @State private var refresh = UUID()

    private var games: [GameEntry] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        return Registry.all.filter { q.isEmpty || $0.title.lowercased().contains(q) || $0.subtitle.lowercased().contains(q) }
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                ForEach(games) { g in
                    NavigationLink(value: g) { GameRow(entry: g) }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("game-\(g.id)")
                }
                Text("Judul hanya bisa dimainkan jika modul terjemahan native-nya dikompilasi ke dalam aplikasi ini. File yang diimpor diperlakukan sebagai data, tidak pernah dijalankan.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.top, 8)
                    .padding(.horizontal, 4)
            }
            .padding(16)
            .id(refresh)
        }
        .background(Color.black)
        .navigationTitle("GTASA PC")
        .searchable(text: $query, prompt: "Cari judul")
        .navigationDestination(for: GameEntry.self) { GameDetailView(entry: $0) }
        .onAppear { refresh = UUID() }
    }
}

struct GameRow: View {
    let entry: GameEntry
    var body: some View {
        let installed = ImportJob.installed(entry.id)
        HStack(spacing: 14) {
            GameGlyph(entry: entry)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(entry.title).font(.headline).lineLimit(1)
                }
                Text(entry.subtitle).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                HStack(spacing: 6) {
                    StatusChip(text: entry.chip.0, color: entry.chip.1)
                    if entry.data != nil {
                        StatusChip(text: installed == nil ? "Data belum diimpor" : "Data siap",
                                   color: installed == nil ? .secondary : Palette.ok)
                    }
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .padding(14)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .contentShape(Rectangle())
    }
}

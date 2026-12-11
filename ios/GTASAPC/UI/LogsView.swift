import SwiftUI

struct LogsView: View {
    @EnvironmentObject private var logs: LogStore
    @State private var level: LogStore.Level? = nil
    @State private var exportURL: URL?

    private var filtered: [LogStore.Entry] {
        logs.entries.reversed().filter { level == nil || $0.level == level }
    }

    var body: some View {
        List {
            Picker("Level", selection: $level) {
                Text("Semua").tag(LogStore.Level?.none)
                ForEach(LogStore.Level.allCases, id: \.self) { Text($0.rawValue.capitalized).tag(Optional($0)) }
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            if filtered.isEmpty {
                Text("Belum ada entri.").foregroundStyle(.secondary)
            }
            ForEach(filtered) { e in
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Circle().fill(color(e.level)).frame(width: 6, height: 6)
                        Text(e.category).font(.caption.weight(.semibold))
                        Spacer()
                        Text(e.date.formatted(date: .omitted, time: .standard)).font(.caption2).foregroundStyle(.secondary)
                    }
                    Text(e.message).font(.caption.monospaced()).textSelection(.enabled)
                }
            }
        }
        .navigationTitle("Log diagnostik")
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if let url = exportURL {
                    ShareLink(item: url) { Image(systemName: "square.and.arrow.up") }
                } else {
                    Button { exportURL = logs.exportFile(header: Diagnostics.header()) } label: {
                        Image(systemName: "doc.badge.arrow.up")
                    }
                    .accessibilityLabel("Siapkan file log")
                }
                Button(role: .destructive) { logs.clear(); exportURL = nil } label: { Image(systemName: "trash") }
            }
        }
        .onChange(of: logs.entries.count) { _, _ in exportURL = nil }
    }

    private func color(_ l: LogStore.Level) -> Color {
        switch l {
        case .debug: return .gray
        case .info: return Palette.ok
        case .warning: return Palette.warn
        case .error: return Palette.blocked
        }
    }
}

struct DiagnosticsView: View {
    @State private var rows = Diagnostics.summaryLines()
    var body: some View {
        List {
            Section("Perangkat dan build") {
                ForEach(rows, id: \.0) { KeyValueRow(key: $0.0, value: $0.1) }
            }
            Section {
                Text("Data di sini membantu membuat laporan kompatibilitas. Untuk klaim performa, jalankan sesi minimal 15 menit dan bagikan log dari tab Log.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Diagnostik")
        .toolbar {
            Button { rows = Diagnostics.summaryLines() } label: { Image(systemName: "arrow.clockwise") }
        }
    }
}

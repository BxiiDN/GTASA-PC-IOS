import SwiftUI

enum Palette {
    static let accent = Color(red: 0.95, green: 0.62, blue: 0.29)
    static let surface = Color(white: 0.11)
    static let surfaceRaised = Color(white: 0.15)
    static let hairline = Color.white.opacity(0.08)
    static let ok = Color(red: 0.38, green: 0.80, blue: 0.62)
    static let warn = Color(red: 0.96, green: 0.72, blue: 0.30)
    static let blocked = Color(red: 0.92, green: 0.42, blue: 0.38)
}

struct StatusChip: View {
    let text: String
    let color: Color
    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 8).padding(.vertical, 3)
            .foregroundStyle(color)
            .background(color.opacity(0.14), in: Capsule())
    }
}

struct GameGlyph: View {
    let entry: GameEntry
    var size: CGFloat = 56
    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
            .fill(Palette.surfaceRaised)
            .overlay(
                RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                    .strokeBorder(Palette.hairline)
            )
            .overlay(
                Image(systemName: entry.symbol)
                    .font(.system(size: size * 0.42, weight: .medium))
                    .foregroundStyle(entry.isFixture ? Color.white.opacity(0.75) : Palette.accent)
            )
            .frame(width: size, height: size)
    }
}

extension GameEntry {
    var playable: Bool { engine != nil && blocker == nil }

    var chip: (String, Color) {
        if playable { return (isFixture ? "Fixture · bisa dimainkan" : status.label, Palette.ok) }
        return ("Belum bisa dimainkan", Palette.blocked)
    }
}

struct SectionCard<Content: View>: View {
    let title: String?
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title {
                Text(title).font(.footnote.weight(.semibold)).foregroundStyle(.secondary).textCase(.uppercase)
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

struct KeyValueRow: View {
    let key: String
    let value: String
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(key).foregroundStyle(.secondary)
            Spacer(minLength: 12)
            Text(value).multilineTextAlignment(.trailing).textSelection(.enabled)
        }
        .font(.subheadline)
    }
}

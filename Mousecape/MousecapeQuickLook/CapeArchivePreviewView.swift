import SwiftUI

/// A tick changes only the cells that need to display a different frame.
@MainActor @Observable
final class CapePreviewCell: Identifiable {
    let item: CapeArchiveQuickLookSupport.Item
    private(set) var index = 0

    init(_ item: CapeArchiveQuickLookSupport.Item) {
        self.item = item
    }

    func tick(_ elapsed: TimeInterval) {
        let next = item.index(at: elapsed)
        if next != index { index = next }
    }
}

struct CapeArchivePreviewView: View {
    let preview: CapeArchiveQuickLookSupport.Preview
    let cells: [CapePreviewCell]

    private var badge: some View {
        let animated = preview.hasAnimatedCursors
        let tint = animated ? Color.orange : Color.blue
        return Text(verbatim: animated ? String(localized: "Animated") : String(localized: "Static"))
            .font(.caption.weight(.medium))
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(tint.opacity(0.18), in: Capsule())
            .fixedSize()
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 10) {
                    Text(verbatim: preview.name.isEmpty ? String(localized: "cape.default.unnamed") : preview.name)
                        .font(.title2.bold())
                        .lineLimit(2)
                    badge
                }
                if !preview.author.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(verbatim: "\(String(localized: "by")) \(preview.author)")
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
            Divider()
            if cells.isEmpty {
                ContentUnavailableView("No cursors yet", systemImage: "cursorarrow")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 88, maximum: 112), spacing: 20)], spacing: 14) {
                        ForEach(cells) { cell in
                            CursorTile(cell: cell)
                        }
                    }
                    .padding(18)
                }
            }
            Divider()
            VStack(alignment: .leading, spacing: 4) {
                if preview.skipped > 0 { Text("Some cursors could not be previewed.") }
                if preview.staticFallbacks > 0 { Text("Some animations are shown as still images.") }
                let count = cells.count
                if preview.grouped {
                    Text("Cursor groups (\(count))")
                } else {
                    Text(verbatim: "\(count) \(count == 1 ? String(localized: "cursor") : String(localized: "cursors"))")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private struct CursorTile: View {
        let cell: CapePreviewCell

        var body: some View {
            VStack(spacing: 6) {
                Group {
                    if let image = cell.item.frames.image(at: cell.index) {
                        Image(decorative: image, scale: 1)
                            .resizable()
                            .scaledToFit()
                    }
                }
                .frame(width: 64, height: 64)
                Text(verbatim: cell.item.label)
                    .font(.caption2)
                    .lineLimit(2, reservesSpace: true)
                    .multilineTextAlignment(.center)
                    .truncationMode(.middle)
            }
            .padding(.vertical, 8)
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity)
            .background(.background.opacity(0.6), in: RoundedRectangle(cornerRadius: 12))
            .help(cell.item.identifier)
        }
    }
}

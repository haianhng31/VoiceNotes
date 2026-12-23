import SwiftUI

/// A cropped, rounded thumbnail of a stored photo.
struct PhotoThumb: View {
    let filename: String
    var corner: CGFloat = 10

    var body: some View {
        Color.clear
            .overlay {
                if let image = PhotoStore.thumbnail(filename) {
                    Image(decorative: image, scale: 1).resizable().scaledToFill()
                } else {
                    Palette.chip.overlay(Image(systemName: "photo").foregroundStyle(Palette.gray))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
            .accessibilityLabel("Photo")
    }
}

struct PhotoTarget: Identifiable {
    let filename: String
    var id: String { filename }
}

/// One photo, full screen.
struct PhotoViewer: View {
    @Environment(\.dismiss) private var dismiss
    let filename: String

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            if let image = PhotoStore.image(filename) {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: Metrics.control, height: Metrics.control)
                    .background(.white.opacity(0.2), in: Circle())
            }
            .padding(Metrics.side)
            .accessibilityLabel("Close photo")
        }
    }
}

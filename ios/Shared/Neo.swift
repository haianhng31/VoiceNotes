import SwiftUI

/// The look shared by the recorder's screens and the share sheet: white cards on a light grey
/// window, near-black text and soft grey controls, matching the journal.
enum Neo {
    static let ink = Color(red: 0.067, green: 0.067, blue: 0.067)
    static let paper = Color(red: 0.867, green: 0.890, blue: 0.914)
    static let card = Color.white
    /// Solid grey for buttons and chips.
    static let chip = Color(red: 0.796, green: 0.827, blue: 0.859)
    static let line = Color.black.opacity(0.1)
    static let red = Color(red: 1.0, green: 0.85, blue: 0.83)
    static let redSoft = Color.white
    static let green = Color(red: 0.83, green: 0.94, blue: 0.86)
    static let greenSoft = chip
    static let yellow = Color(red: 1.0, green: 0.94, blue: 0.78)
    static let muted = Color(red: 0.333, green: 0.376, blue: 0.420)
    static let radius: CGFloat = 14
    static let buttonRadius: CGFloat = 10
    static let chipRadius: CGFloat = 8
    static let border: CGFloat = 1
    static let chipBorder: CGFloat = 1
    static let shadow: CGFloat = 0
    static let buttonShadow: CGFloat = 0
}

struct NeoSurface: View {
    var fill: Color = Neo.card
    var radius: CGFloat = Neo.radius
    /// Cards float on a soft shadow; controls get a hairline when they are white.
    var floating = false

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
    }

    var body: some View {
        if floating {
            shape.fill(fill).shadow(color: .black.opacity(0.07), radius: 1, y: 1)
        } else {
            shape.fill(fill).overlay(shape.strokeBorder(fill == Neo.card ? Neo.line : .clear, lineWidth: 1))
        }
    }
}

struct NeoPressStyle: ViewModifier {
    let isPressed: Bool
    let fill: Color
    let radius: CGFloat

    func body(content: Content) -> some View {
        content
            .foregroundStyle(Neo.ink)
            .background(NeoSurface(fill: fill, radius: radius))
            .opacity(isPressed ? 0.6 : 1)
    }
}

struct NeoButtonStyle: ButtonStyle {
    var fill: Color = Neo.chip
    var shadow: CGFloat = 0

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .padding(.horizontal, 14)
            .frame(minHeight: 40)
            .modifier(NeoPressStyle(isPressed: configuration.isPressed, fill: fill, radius: Neo.buttonRadius))
    }
}

struct NeoIconButtonStyle: ButtonStyle {
    var fill: Color = Neo.card
    var size: CGFloat = 44

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .frame(width: size, height: size)
            .modifier(NeoPressStyle(isPressed: configuration.isPressed, fill: fill, radius: Neo.buttonRadius))
    }
}

extension View {
    func neoCard(_ fill: Color = Neo.card, shadow: CGFloat = 0, radius: CGFloat = Neo.radius) -> some View {
        background(NeoSurface(fill: fill, radius: radius, floating: true))
    }

    func neoChip(_ fill: Color = Neo.card, border: CGFloat = Neo.chipBorder) -> some View {
        background(NeoSurface(fill: fill, radius: Neo.chipRadius))
    }

    func neoField() -> some View {
        self
            .font(.system(size: 15))
            .foregroundStyle(Neo.ink)
            .tint(Neo.ink)
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(Neo.paper, in: RoundedRectangle(cornerRadius: Neo.buttonRadius, style: .continuous))
            .environment(\.colorScheme, .light)
    }
}

struct NeoSectionHeader: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Neo.muted)
    }
}

struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let size = place(subviews: subviews, in: width).size
        return CGSize(width: width.isFinite ? width : size.width, height: size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = place(subviews: subviews, in: bounds.width)
        for (subview, origin) in zip(subviews, result.origins) {
            subview.place(at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y), proposal: .unspecified)
        }
    }

    private func place(subviews: Subviews, in width: CGFloat) -> (size: CGSize, origins: [CGPoint]) {
        var origins: [CGPoint] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var maxX: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            origins.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            maxX = max(maxX, x - spacing)
        }
        return (CGSize(width: maxX, height: y + rowHeight), origins)
    }
}

struct NeoTag: View {
    let text: String
    var fill: Color = Neo.chip

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(Neo.ink)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .neoChip(fill)
    }
}

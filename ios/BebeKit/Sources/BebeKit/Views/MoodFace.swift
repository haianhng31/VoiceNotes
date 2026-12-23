import SwiftUI

/// The mochi character. `tile` draws it as a rounded square (calendar days); otherwise as the blob.
struct MoodFace: View {
    let mood: Mood
    var size: CGFloat = 40
    var tile = false

    var body: some View {
        Canvas { context, canvasSize in
            let s = canvasSize.width / 40
            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * s, y: y * s) }

            var shape = Path()
            if tile {
                shape = Path(roundedRect: CGRect(origin: .zero, size: canvasSize), cornerRadius: 12 * s, style: .continuous)
            } else {
                shape.move(to: p(8, 15))
                shape.addQuadCurve(to: p(20, 6), control: p(8, 6))
                shape.addQuadCurve(to: p(32, 15), control: p(32, 6))
                shape.addLine(to: p(34, 27))
                shape.addQuadCurve(to: p(20, 34), control: p(34, 34))
                shape.addQuadCurve(to: p(6, 27), control: p(6, 34))
                shape.closeSubpath()
            }
            context.fill(shape, with: .color(mood.color))

            let cheek: CGFloat = tile ? 10.5 : 11.5
            for x in [cheek, 40 - cheek] {
                let rect = CGRect(x: (x - 2.3) * s, y: (22.7 - 2.3) * s, width: 4.6 * s, height: 4.6 * s)
                context.fill(Path(ellipseIn: rect), with: .color(Palette.blush))
            }
            for x in [CGFloat(15), CGFloat(25)] {
                let rect = CGRect(x: (x - 1.7) * s, y: (18 - 1.7) * s, width: 3.4 * s, height: 3.4 * s)
                context.fill(Path(ellipseIn: rect), with: .color(Palette.ink))
            }

            var mouth = Path()
            switch mood {
            case .great:
                mouth.move(to: p(14, 23))
                mouth.addQuadCurve(to: p(26, 23), control: p(20, 30))
            case .good:
                mouth.move(to: p(15, 24))
                mouth.addQuadCurve(to: p(25, 24), control: p(20, 27.5))
            case .okay:
                mouth.move(to: p(15.5, 25))
                mouth.addLine(to: p(24.5, 25))
            case .low:
                mouth.move(to: p(15, 26.5))
                mouth.addQuadCurve(to: p(25, 26.5), control: p(20, 23.5))
            case .rough:
                mouth.move(to: p(14, 28))
                mouth.addQuadCurve(to: p(26, 28), control: p(20, 22))
            }
            context.stroke(mouth, with: .color(Palette.ink), style: StrokeStyle(lineWidth: 1.8 * s, lineCap: .round))
        }
        .frame(width: size, height: size)
        .accessibilityLabel(Text(mood.label))
    }
}

#Preview {
    HStack {
        ForEach(Mood.allCases) { MoodFace(mood: $0, size: 48) }
        MoodFace(mood: .good, size: 48, tile: true)
    }
    .padding()
}

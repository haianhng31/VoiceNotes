import SwiftUI

/// A note of any length: Return starts a new paragraph.
struct NoteField: View {
    @Binding var text: String
    var placeholder = "Write about today"
    var fontSize: CGFloat = 16
    /// On the phone the field grows with the text; with a fixed height it scrolls inside itself.
    var minHeight: CGFloat = 110
    var fixedHeight: CGFloat? = nil

    var body: some View {
        ZStack(alignment: .topLeading) {
            if text.isEmpty {
                Text(placeholder)
                    .font(.system(size: fontSize))
                    .foregroundStyle(Palette.gray)
                    .padding(.leading, 5)
                    .padding(.top, Self.topInset)
                    .allowsHitTesting(false)
            }
            editor
        }
    }

    @ViewBuilder
    private var editor: some View {
        let base = TextEditor(text: $text)
            .font(.system(size: fontSize))
            .lineSpacing(fontSize * 0.3)
            .foregroundStyle(Palette.body)
            .scrollContentBackground(.hidden)
            .accessibilityLabel("Note")
        if let fixedHeight {
            base.frame(height: fixedHeight)
        } else {
            #if os(macOS)
            base.frame(height: max(minHeight, 180))
            #else
            base
                .scrollDisabled(true)
                .frame(minHeight: minHeight)
                .fixedSize(horizontal: false, vertical: true)
            #endif
        }
    }

    private static var topInset: CGFloat {
        #if os(macOS)
        0
        #else
        8
        #endif
    }
}

/// The note on a page of its own, for writing several paragraphs.
struct NotePage: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var text: String
    let date: String
    var mood: Mood?

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                if let mood {
                    MoodFace(mood: mood, size: 30)
                }
                Text(DayKey.long(date)).font(.system(size: 15, weight: .semibold))
                Spacer()
                Button("Done") { dismiss() }.buttonStyle(PrimaryButtonStyle())
            }
            GeometryReader { proxy in
                NoteField(text: $text, fontSize: 17, fixedHeight: max(120, proxy.size.height - 28))
                    .card()
            }
            HStack {
                Text(Self.count(text)).font(.system(size: 13)).foregroundStyle(Palette.gray)
                Spacer()
                DictationButton(text: $text)
            }
            .padding(.horizontal, 4)
        }
        .padding(.horizontal, Metrics.side)
        .padding(.top, 10)
        .padding(.bottom, 12)
        .background(Palette.window.ignoresSafeArea())
    }

    static func count(_ text: String) -> String {
        let words = text.split(whereSeparator: { $0.isWhitespace }).count
        return words == 1 ? "1 word" : "\(words) words"
    }
}

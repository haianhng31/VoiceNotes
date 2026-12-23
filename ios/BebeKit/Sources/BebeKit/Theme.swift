import SwiftUI

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}

/// River's layout on a cool grey case with white cards. The button colours come from the mood
/// faces: violet selects and ticks, peach is the main button, pale blue plays, and the microphone
/// is the mustard yellow of a keyboard's spacebar.
enum Palette {
    static let window = Color(hex: 0xDDE3E9)
    static let card = Color.white
    static let ink = Color(hex: 0x111111)
    static let gray = Color(hex: 0x55606B)
    static let body = Color(hex: 0x2C2C2E)
    static let chip = Color(hex: 0x6F8296, opacity: 0.2)
    static let line = Color.black.opacity(0.07)
    static let edge = Color.black.opacity(0.1)
    static let future = Color(hex: 0xEEF1F4)
    /// The selected tab and a chosen activity.
    static let accent = Color(hex: 0x7667C6)
    /// Ticked habits.
    static let confirm = Color(hex: 0x7667C6)
    /// Save, Open, Log today and Done, with the dark ink that sits on them.
    static let primary = Color(hex: 0xFFB88A)
    static let primaryInk = Color(hex: 0x3A2416)
    /// Play buttons, with the dark ink that sits on them.
    static let play = Color(hex: 0xA9C8F0)
    static let playInk = Color(hex: 0x142A47)
    /// The microphone, with the dark ink that sits on it.
    static let record = Color(hex: 0xF8C766)
    static let recordInk = Color(hex: 0x2A2118)
    /// Behind the mood that is picked.
    static let moodOn = Color(hex: 0xFFF1D6)
    static let blush = Color(hex: 0xFF8FA0, opacity: 0.55)
    static let star = Color(hex: 0xF5B301)
}

enum Metrics {
    static let cardCorner: CGFloat = 14
    static let controlCorner: CGFloat = 10
    static let barCorner: CGFloat = 13
    static let control: CGFloat = 44
    static let side: CGFloat = 16
}

extension View {
    /// White River-style card.
    func card(padding: CGFloat = 14) -> some View {
        self
            .padding(padding)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: Metrics.cardCorner, style: .continuous))
            .shadow(color: .black.opacity(0.07), radius: 1, y: 1)
    }

    /// Floating surface used by the docked search bar.
    func floating() -> some View {
        self
            .background(Palette.card, in: RoundedRectangle(cornerRadius: Metrics.barCorner, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Metrics.barCorner, style: .continuous).strokeBorder(Palette.edge))
            .shadow(color: .black.opacity(0.12), radius: 12, y: 5)
    }

    func sectionLabel() -> some View {
        self.font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.gray)
    }
}

/// Segmented tab / filter chip: grey chip when on, plain grey text when off.
/// With `selects`, being on means "this one is chosen" and it turns blue.
struct TabChipStyle: ButtonStyle {
    var isOn: Bool
    var inset: CGFloat = 14
    var selects = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(isOn ? (selects ? Color.white : Palette.ink) : Palette.gray)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, inset)
            .frame(height: Metrics.control)
            .background(
                isOn ? (selects ? Palette.accent : Palette.chip) : .clear,
                in: RoundedRectangle(cornerRadius: Metrics.controlCorner, style: .continuous)
            )
            .opacity(configuration.isPressed ? 0.6 : 1)
            .contentShape(Rectangle())
    }
}

/// Peach primary action.
struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(Palette.primaryInk)
            .padding(.horizontal, 16)
            .frame(height: Metrics.control)
            .background(Palette.primary, in: RoundedRectangle(cornerRadius: Metrics.controlCorner, style: .continuous))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/// Small pencil in the corner of a card, for editing the list the card offers.
struct CornerEditButton: View {
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "pencil")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Palette.body)
                .frame(width: 32, height: 32)
                .background(Palette.chip, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// Square grey icon button.
struct IconChipStyle: ButtonStyle {
    var filled = true
    var width: CGFloat = Metrics.control

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(Palette.body)
            .frame(width: width, height: Metrics.control)
            .background(filled ? Palette.chip : .clear, in: RoundedRectangle(cornerRadius: Metrics.controlCorner, style: .continuous))
            .opacity(configuration.isPressed ? 0.6 : 1)
            .contentShape(Rectangle())
    }
}

extension View {
    /// Full screen on iPhone; a sheet on the Mac, which has no full-screen covers.
    @ViewBuilder
    func cover<Content: View>(isPresented: Binding<Bool>, @ViewBuilder content: @escaping () -> Content) -> some View {
        #if os(macOS)
        sheet(isPresented: isPresented) { content().frame(minWidth: 440, minHeight: 640) }
        #else
        fullScreenCover(isPresented: isPresented, content: content)
        #endif
    }

    @ViewBuilder
    func cover<Item: Identifiable, Content: View>(item: Binding<Item?>, @ViewBuilder content: @escaping (Item) -> Content) -> some View {
        #if os(macOS)
        sheet(item: item) { value in content(value).frame(minWidth: 440, minHeight: 640) }
        #else
        fullScreenCover(item: item, content: content)
        #endif
    }

    /// Sheets size themselves to their content on the Mac, so give them a phone-like page.
    @ViewBuilder
    func page() -> some View {
        #if os(macOS)
        frame(minWidth: 440, idealWidth: 460, minHeight: 640, idealHeight: 720)
        #else
        self
        #endif
    }
}

import SwiftUI

/// Zentrales Dashboard-Theme (Paritaet mit dem HA-Dashboard).
///
/// Farben:
/// - Akzent: #ff7a3d (Buttons/Hero/aktive Pills), Text darauf: #2b1407
/// - Dunkle Hero-Kacheln: #24213a, Schrift: Creme #f6f1ea
/// - Karten hell #ffffff, Flaechen #faf8f5, Linien 10 % rgba(34,34,34)
enum Theme {
    /// #ff7a3d
    static let accent = Color(red: 255 / 255, green: 122 / 255, blue: 61 / 255)
    /// #2b1407 (dunkler Text auf Akzentflaechen)
    static let accentText = Color(red: 43 / 255, green: 20 / 255, blue: 7 / 255)
    /// #24213a (dunkle Hero-/Startkacheln)
    static let heroBackground = Color(red: 36 / 255, green: 33 / 255, blue: 58 / 255)
    /// #f6f1ea (Creme)
    static let heroText = Color(red: 246 / 255, green: 241 / 255, blue: 234 / 255)
    /// #faf8f5 (Flaechen)
    static let surface = Color(red: 250 / 255, green: 248 / 255, blue: 245 / 255)
    /// rgba(34,34,34,0.10) (Linien)
    static let hairline = Color.black.opacity(0.10)

    // MARK: - Typografie (Serif-Headlines mit kursivem Akzent)

    static func serif(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .serif)
    }

    static func serifItalic(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .serif).italic()
    }

    /// Signatur unter Hero-Headlines, wie im HA-Dashboard.
    static var signature: some View {
        Text("F\u{fc}r dein Zuhause kuratiert")
            .font(serifItalic(13, weight: .regular))
            .foregroundColor(heroText.opacity(0.75))
    }
}

// MARK: - Pill

/// Abgerundete Auswahl-Pille (voll gerundet, 999 pt) mit Emoji vor dem Label.
struct PillButton: View {
    let emoji: String
    let title: String
    let isActive: Bool
    var action: () -> Void = {}
    var body: some View {
        HStack(spacing: 6) {
            Text(emoji)
            Text(title).lineLimit(1)
        }
        .font(.subheadline.weight(.medium))
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(
            Capsule().fill(isActive ? Theme.accent : Theme.surface)
        )
        .overlay(
            Capsule().strokeBorder(isActive ? Theme.accent : Theme.hairline, lineWidth: 1)
        )
        .foregroundColor(isActive ? Theme.accentText : .primary)
        .contentShape(Capsule())
        .onTapGesture(perform: action)
    }
}

// MARK: - Badge-Pills (Rezeptdetail / Listen)

/// Kleiner Hinweis-Badge, wenn ein Rezeptmerkmal zum Profil passt.
struct BadgePill: View {
    let emoji: String
    let title: String
    var body: some View {
        HStack(spacing: 4) {
            Text(emoji).font(.caption)
            Text(title).font(.caption2.weight(.medium))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(Capsule().fill(Theme.accent.opacity(0.14)))
        .overlay(Capsule().strokeBorder(Theme.accent.opacity(0.35), lineWidth: 1))
        .foregroundColor(Theme.accentText)
    }
}

// MARK: - Layout-Helfer

/// Umbruch-Flow fuer Pills (iOS 17; einfache Zeilen-/Hoechstbreiten-Rechnung).
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(width: proposal.width ?? .infinity, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let arranged = arrange(width: bounds.width, subviews: subviews)
        for (index, subview) in subviews.enumerated() {
            let point = arranged.points[index]
            subview.place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y),
                          anchor: .topLeading, proposal: .unspecified)
        }
    }

    private struct Arrangement {
        var size: CGSize
        var points: [CGPoint]
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> Arrangement {
        var points: [CGPoint] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var lineHeight: CGFloat = 0
        var maxWidth: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += lineHeight + spacing
                lineHeight = 0
            }
            points.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
            maxWidth = max(maxWidth, x)
        }
        return Arrangement(size: CGSize(width: min(maxWidth, width), height: y + lineHeight),
                           points: points)
    }
}

// MARK: - Einstellungs-Zahnrad

/// Zahnrad in der Navigationsleiste: oeffnet die Einstellungen (Assistent +
/// Konto & Sync mit Sync-Badge) — ab V1.3 als Sheet mit Segmentwahl.
struct OnboardingGearModifier: ViewModifier {
    @State private var showSettings = false

    func body(content: Content) -> some View {
        content
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("Einstellungen, Konto & Sync")
                }
            }
            .sheet(isPresented: $showSettings) {
                SettingsSheet()
            }
    }
}

extension View {
    /// Fuegt das Einstellungszahnrad (+ Assistent) hinzu.
    func onboardingGear() -> some View {
        modifier(OnboardingGearModifier())
    }
}

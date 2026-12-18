import SwiftUI
import BindrCore

extension Color {
    /// Per-course tint colors, stored by name in `course.md`.
    static func course(_ name: String) -> Color {
        switch name {
        case "purple": .purple
        case "pink": .pink
        case "red": .red
        case "orange": .orange
        case "yellow": .yellow
        case "green": .green
        case "teal": .teal
        case "gray": .gray
        default: .blue
        }
    }
}

/// A circular progress ring with an optional label in the middle.
struct ProgressRing: View {
    var fraction: Double
    var tint: Color = .accentColor
    var lineWidth: CGFloat = 3
    var size: CGFloat = 22
    var showsLabel = false

    var body: some View {
        ZStack {
            Circle().stroke(tint.opacity(0.18), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.001, min(1, fraction)))
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if showsLabel {
                Text("\(Int((fraction * 100).rounded()))%")
                    .font(.system(size: size * 0.24, weight: .semibold, design: .rounded))
                    .monospacedDigit()
            }
        }
        .frame(width: size, height: size)
        .accessibilityElement()
        .accessibilityLabel("Progress")
        .accessibilityValue("\(Int((fraction * 100).rounded())) percent")
    }
}

/// The header bar used on every screen inside the popover.
struct ScreenHeader<Trailing: View>: View {
    var title: String
    var back: (() -> Void)?
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 8) {
            if let back {
                Button(action: back) {
                    Image(systemName: "chevron.left").font(.body.weight(.semibold))
                }
                .buttonStyle(.borderless)
                .keyboardShortcut("[", modifiers: .command)
                .help("Back")
                .accessibilityLabel("Back")
            }
            Text(title).font(.headline).lineLimit(1)
            Spacer(minLength: 4)
            trailing()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }
}

extension ScreenHeader where Trailing == EmptyView {
    init(title: String, back: (() -> Void)? = nil) {
        self.init(title: title, back: back, trailing: { EmptyView() })
    }
}

/// Section title in small caps, like the system's grouped lists.
struct SectionLabel: View {
    var text: String
    var body: some View {
        Text(text.uppercased())
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 4)
    }
}

extension View {
    /// Liquid Glass on macOS 26, a regular material card before that.
    @ViewBuilder
    func card(tint: Color? = nil, padding: CGFloat = 12) -> some View {
        if #available(macOS 26, *) {
            self.padding(padding)
                .glassEffect(.regular.tint(tint?.opacity(0.12)), in: .rect(cornerRadius: 14))
        } else {
            self.padding(padding)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).fill((tint ?? .clear).opacity(0.06)))
        }
    }
}

/// An icon for a converted note's original type.
struct MaterialIcon: View {
    var type: String
    var source: String?

    var symbol: String {
        let ext = (source as NSString?)?.pathExtension.lowercased() ?? ""
        switch (type, ext) {
        case ("slides", _): return "rectangle.on.rectangle.angled"
        case ("image", _): return "photo"
        case (_, "pdf"): return "doc.richtext"
        case (_, "docx"), (_, "doc"), (_, "rtf"), (_, "odt"): return "doc.text"
        case ("text", _): return "doc.plaintext"
        default: return "doc"
        }
    }

    var body: some View {
        Image(systemName: symbol)
            .foregroundStyle(.secondary)
            .frame(width: 20)
    }
}

/// A brief message at the bottom of the popover.
struct ToastView: View {
    var text: String
    var body: some View {
        Text(text)
            .font(.callout)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(.thickMaterial, in: Capsule())
            .shadow(color: .black.opacity(0.15), radius: 8, y: 2)
            .padding(.bottom, 52)
            .padding(.horizontal, 16)
            .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

extension Date {
    var relativeDescription: String {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .full
        return f.localizedString(for: self, relativeTo: Date())
    }
}

enum Emoji {
    static let suggestions = ["📘", "🧬", "💻", "📐", "🧪", "🌍", "📜", "🎨", "🎵", "⚖️", "💼", "🧠", "🩺", "🏛️", "🔭", "✍️"]
}

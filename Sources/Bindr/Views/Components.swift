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
                .trim(from: 0, to: min(1, fraction))
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .opacity(fraction > 0 ? 1 : 0)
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
    var course: Course? = nil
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
            if let course { CourseIcon(course: course, size: 20) }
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
    /// A rounded card: Liquid Glass on macOS 26 when it's on in Settings, a plain fill otherwise.
    func card(tint: Color? = nil, padding: CGFloat = 12) -> some View {
        modifier(CardStyle(tint: tint, padding: padding))
    }
}

/// Settings › General › Liquid Glass. Only offered on macOS 26; on by default.
enum Glass {
    static let key = "liquidGlass"
    static var isAvailable: Bool {
        if #available(macOS 26, *) { return true } else { return false }
    }
}

private struct CardStyle: ViewModifier {
    var tint: Color?
    var padding: CGFloat
    @AppStorage(Glass.key) private var glass = true

    func body(content: Content) -> some View {
        if #available(macOS 26, *), glass {
            content.padding(padding)
                .glassEffect(.regular.tint(tint?.opacity(0.12)), in: .rect(cornerRadius: 14))
        } else {
            content.padding(padding)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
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
            .floatingBackground()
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

/// A course's icon: an SF Symbol on a rounded tile in the course color, like Reminders lists.
/// Courses from before icons show their emoji on the tile instead.
struct CourseIcon: View {
    var symbol: String?
    var emoji: String = "📘"
    var color: String
    var size: CGFloat = 24

    init(course: Course, size: CGFloat = 24) {
        self.symbol = course.icon
        self.emoji = course.emoji
        self.color = course.color
        self.size = size
    }

    init(symbol: String, color: String, size: CGFloat) {
        self.symbol = symbol
        self.color = color
        self.size = size
    }

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
            .fill(Color.course(color))
            .frame(width: size, height: size)
            .overlay {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: size * 0.52, weight: .medium))
                        .foregroundStyle(.white)
                } else {
                    Text(emoji).font(.system(size: size * 0.62))
                }
            }
            .accessibilityHidden(true)
    }
}

// MARK: - Liquid Glass (macOS 26, switchable in Settings), with the classic look otherwise

extension View {
    /// Buttons that start something: glass when Liquid Glass is on, bordered otherwise.
    func actionButtonStyle(prominent: Bool) -> some View {
        modifier(ActionButtonStyle(prominent: prominent))
    }

    /// Things that float over the content, like the toast. The system swaps glass for a solid
    /// look when Reduce Transparency is on.
    func floatingBackground() -> some View {
        modifier(FloatingBackground())
    }

    /// The popover's background: system glass, or a solid window color when Liquid Glass is off.
    func popoverBackground() -> some View {
        modifier(PopoverBackground())
    }
}

private struct ActionButtonStyle: ViewModifier {
    var prominent: Bool
    @AppStorage(Glass.key) private var glass = true

    func body(content: Content) -> some View {
        if #available(macOS 26, *), glass {
            if prominent { content.buttonStyle(.glassProminent) } else { content.buttonStyle(.glass) }
        } else {
            if prominent { content.buttonStyle(.borderedProminent) } else { content.buttonStyle(.bordered) }
        }
    }
}

private struct FloatingBackground: ViewModifier {
    @AppStorage(Glass.key) private var glass = true

    func body(content: Content) -> some View {
        if #available(macOS 26, *), glass {
            content.glassEffect(.regular, in: Capsule())
        } else {
            content.background(.thickMaterial, in: Capsule())
                .shadow(color: .black.opacity(0.15), radius: 8, y: 2)
        }
    }
}

private struct PopoverBackground: ViewModifier {
    @AppStorage(Glass.key) private var glass = true

    func body(content: Content) -> some View {
        if Glass.isAvailable && !glass {
            content.background(Color(nsColor: .windowBackgroundColor).padding(-40))
        } else {
            content
        }
    }
}

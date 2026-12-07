import SwiftUI
import UIKit

/// Мягкий фон-градиент, на котором красиво играет Liquid Glass.
struct AmbientBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        MeshGradient(
            width: 3, height: 3,
            points: [
                SIMD2<Float>(0, 0), SIMD2<Float>(0.5, 0), SIMD2<Float>(1, 0),
                SIMD2<Float>(0, 0.5), SIMD2<Float>(0.6, 0.45), SIMD2<Float>(1, 0.5),
                SIMD2<Float>(0, 1), SIMD2<Float>(0.5, 1), SIMD2<Float>(1, 1)
            ],
            colors: colorScheme == .dark ? Self.dark : Self.light
        )
        .ignoresSafeArea()
    }

    private static let light: [Color] = [
        Color(red: 0.93, green: 0.92, blue: 1.00), Color(red: 0.98, green: 0.94, blue: 0.90), Color(red: 0.90, green: 0.95, blue: 1.00),
        Color(red: 0.97, green: 0.95, blue: 0.99), Color(red: 1.00, green: 0.98, blue: 0.96), Color(red: 0.92, green: 0.97, blue: 0.95),
        Color(red: 0.99, green: 0.93, blue: 0.92), Color(red: 0.94, green: 0.95, blue: 1.00), Color(red: 0.96, green: 0.92, blue: 0.99)
    ]

    private static let dark: [Color] = [
        Color(red: 0.10, green: 0.09, blue: 0.20), Color(red: 0.07, green: 0.07, blue: 0.12), Color(red: 0.05, green: 0.12, blue: 0.18),
        Color(red: 0.08, green: 0.08, blue: 0.14), Color(red: 0.06, green: 0.06, blue: 0.09), Color(red: 0.05, green: 0.11, blue: 0.11),
        Color(red: 0.16, green: 0.08, blue: 0.14), Color(red: 0.07, green: 0.07, blue: 0.13), Color(red: 0.10, green: 0.07, blue: 0.18)
    ]
}

/// Плитка статистики на стекле.
struct StatChip: View {
    let value: String
    let title: String
    let systemImage: String
    var tint: Color = .accentColor

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: systemImage)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(tint)
            Text(value)
                .font(.title2.weight(.bold))
                .contentTransition(.numericText())
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .glassEffect(.regular.tint(tint.opacity(0.10)), in: .rect(cornerRadius: 22))
    }
}

/// Маленькая метка-капсула.
struct GlassTag: View {
    let text: String
    var systemImage: String?
    var tint: Color = .secondary

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage { Image(systemName: systemImage) }
            Text(text)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(tint)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .glassEffect(.regular, in: .capsule)
    }
}

/// Всплывающее уведомление.
struct Toast: Identifiable, Equatable {
    let id = UUID()
    let text: String
    let systemImage: String
}

struct ToastView: View {
    let toast: Toast

    var body: some View {
        Label(toast.text, systemImage: toast.systemImage)
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .glassEffect(.regular, in: .capsule)
            .transition(.move(edge: .top).combined(with: .opacity))
    }
}

/// Контекст с выделенным словом.
struct ContextText: View {
    let context: String
    let highlight: NSRange?
    var font: Font = .system(.callout, design: .serif)
    var highlightColor: Color = .accentColor

    init(context: String, highlight: NSRange?, font: Font = .system(.callout, design: .serif),
         highlightColor: Color = .accentColor) {
        self.context = context
        self.highlight = highlight
        self.font = font
        self.highlightColor = highlightColor
    }

    init(context: String, word: String, font: Font = .system(.callout, design: .serif),
         highlightColor: Color = .accentColor) {
        self.init(context: context, highlight: TextTools.range(of: word, in: context),
                  font: font, highlightColor: highlightColor)
    }

    var body: some View {
        Text(attributed).font(font)
    }

    private var attributed: AttributedString {
        guard let highlight, highlight.location != NSNotFound,
              let range = Range(highlight, in: context) else { return AttributedString(context) }
        var result = AttributedString(String(context[..<range.lowerBound]))
        var word = AttributedString(String(context[range]))
        word.inlinePresentationIntent = .stronglyEmphasized
        word.foregroundColor = highlightColor
        result.append(word)
        result.append(AttributedString(String(context[range.upperBound...])))
        return result
    }
}

/// Системный словарь iOS (толковый, англ.).
struct DictionaryView: UIViewControllerRepresentable {
    let term: String
    func makeUIViewController(context: Context) -> UIReferenceLibraryViewController {
        UIReferenceLibraryViewController(term: term)
    }
    func updateUIViewController(_ controller: UIReferenceLibraryViewController, context: Context) {}
}

struct DictionaryTerm: Identifiable {
    let id = UUID()
    let term: String
}

/// Индикатор прогресса запоминания (5 делений).
struct ProgressDots: View {
    let box: Int

    var body: some View {
        HStack(spacing: 3) {
            ForEach(1...VocabWord.maxBox, id: \.self) { index in
                Capsule()
                    .fill(index <= box ? color : Color.secondary.opacity(0.2))
                    .frame(width: 6, height: 14)
            }
        }
        .accessibilityLabel("Прогресс \(box) из \(VocabWord.maxBox)")
    }

    private var color: Color {
        box >= VocabWord.maxBox ? .green : .orange
    }
}

extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: alpha)
    }
}

/// Прокрутка, высота которой равна содержимому, но не больше maxHeight.
struct CappedScrollView<Content: View>: View {
    let maxHeight: CGFloat
    @ViewBuilder var content: Content
    @State private var contentHeight: CGFloat = 0

    var body: some View {
        ScrollView {
            content
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
        }
        .frame(height: min(max(contentHeight, 1), maxHeight))
        .scrollBounceBehavior(.basedOnSize)
    }
}

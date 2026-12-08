import SwiftUI

/// Подсказка по жестам в режиме чтения.
struct GestureHintView: View {
    /// Показывать ли галочку «Больше не показывать» (в читалке — да, из профиля — нет).
    var showsDontShowAgain = true
    var onClose: (_ dontShowAgain: Bool) -> Void

    @State private var dontShowAgain = false

    private struct Item: Identifiable {
        let id = UUID()
        let icon: String
        let badge: String?
        let title: String
        let subtitle: String
    }

    private let items: [Item] = [
        Item(icon: "hand.tap", badge: nil, title: "Одно касание", subtitle: "Перевод предложения"),
        Item(icon: "hand.tap", badge: "2", title: "Двойное касание", subtitle: "Перевод слова"),
        Item(icon: "hand.point.up.left", badge: nil, title: "Долгое нажатие", subtitle: "Выделить текст и перевести"),
        Item(icon: "arrow.left.and.right", badge: nil, title: "Свайп вбок", subtitle: "Перелистнуть страницу"),
        Item(icon: "arrow.down", badge: nil, title: "Свайп сверху вниз", subtitle: "Открыть меню чтения")
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            ForEach(items) { item in
                HStack(spacing: 18) {
                    Image(systemName: item.icon)
                        .font(.system(size: 30, weight: .light))
                        .frame(width: 44, height: 44)
                        .overlay(alignment: .topTrailing) {
                            if let badge = item.badge {
                                Text(badge)
                                    .font(.caption2.weight(.heavy))
                                    .padding(4)
                                    .background(.tint, in: .circle)
                                    .foregroundStyle(.white)
                                    .offset(x: 6, y: -4)
                            }
                        }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title).font(.headline)
                        Text(item.subtitle).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            }

            if showsDontShowAgain {
                Button {
                    dontShowAgain.toggle()
                } label: {
                    Label("Больше не показывать", systemImage: dontShowAgain ? "checkmark.circle.fill" : "circle")
                        .font(.subheadline)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }

            Button { onClose(dontShowAgain) } label: {
                Text("Понятно").font(.headline).frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
        }
        .padding(26)
        .frame(maxWidth: 420)
        .glassEffect(.regular, in: .rect(cornerRadius: 32))
        .padding(24)
    }
}

import SwiftUI

/// Настройки текста: тема, размер, шрифт, межстрочный интервал.
struct ReaderSettingsView: View {
    @AppStorage(ReaderPrefs.fontSize) private var fontSize: Double = 19
    @AppStorage(ReaderPrefs.font) private var fontRaw: String = ReaderFont.newYork.rawValue
    @AppStorage(ReaderPrefs.lineSpacing) private var lineSpacing: Double = 1.45
    @AppStorage(ReaderPrefs.theme) private var themeRaw: String = ReaderTheme.paper.rawValue

    private let spacings: [(String, Double)] = [("Плотно", 1.25), ("Обычно", 1.45), ("Свободно", 1.75)]

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Text("Оформление")
                .font(.title3.weight(.bold))

            // Темы
            HStack(spacing: 0) {
                ForEach(ReaderTheme.allCases) { theme in
                    let selected = theme.rawValue == themeRaw
                    Button {
                        withAnimation(.snappy) { themeRaw = theme.rawValue }
                    } label: {
                        VStack(spacing: 8) {
                            Text("Aa")
                                .font(.system(.headline, design: .serif))
                                .foregroundStyle(Color(uiColor: theme.text))
                                .frame(width: 54, height: 54)
                                .background(Color(uiColor: theme.background), in: .circle)
                                .overlay {
                                    Circle().strokeBorder(selected ? Color.accentColor : Color.secondary.opacity(0.25),
                                                          lineWidth: selected ? 3 : 1)
                                }
                            Text(theme.title)
                                .font(.caption)
                                .foregroundStyle(selected ? .primary : .secondary)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.plain)
                }
            }

            // Размер
            GlassEffectContainer(spacing: 12) {
                HStack(spacing: 12) {
                    Button { fontSize = max(14, fontSize - 1) } label: {
                        Image(systemName: "textformat.size.smaller").frame(width: 22, height: 22)
                    }
                    Slider(value: $fontSize, in: 14...32, step: 1)
                    Button { fontSize = min(32, fontSize + 1) } label: {
                        Image(systemName: "textformat.size.larger").frame(width: 22, height: 22)
                    }
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
            }

            // Шрифт
            ScrollView(.horizontal, showsIndicators: false) {
                GlassEffectContainer(spacing: 10) {
                    HStack(spacing: 10) {
                        ForEach(ReaderFont.allCases) { font in
                            let selected = font.rawValue == fontRaw
                            Button { fontRaw = font.rawValue } label: {
                                Text(font.title).font(Font(font.uiFont(size: 16) as CTFont))
                            }
                            .modifier(SelectableGlass(selected: selected))
                        }
                    }
                    .padding(.vertical, 2)
                }
            }

            // Интервал
            Picker("Интервал", selection: $lineSpacing) {
                ForEach(spacings.indices, id: \.self) { index in
                    Text(spacings[index].0).tag(spacings[index].1)
                }
            }
            .pickerStyle(.segmented)

            // Предпросмотр
            let theme = ReaderTheme(rawValue: themeRaw) ?? .paper
            let font = ReaderFont(rawValue: fontRaw) ?? .newYork
            Text("Emma pushed the door open, holding her grandfather's broken watch.")
                .font(Font(font.uiFont(size: fontSize) as CTFont))
                .lineSpacing(fontSize * (lineSpacing - 1))
                .foregroundStyle(Color(uiColor: theme.text))
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(uiColor: theme.background), in: .rect(cornerRadius: 20))
        }
        .padding(24)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

struct SelectableGlass: ViewModifier {
    let selected: Bool
    func body(content: Content) -> some View {
        if selected {
            content.buttonStyle(.glassProminent)
        } else {
            content.buttonStyle(.glass)
        }
    }
}

/// Оглавление.
struct ChaptersView: View {
    let titles: [String]
    let current: Int
    var onSelect: (Int) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                List {
                    ForEach(Array(titles.enumerated()), id: \.offset) { index, title in
                        Button {
                            onSelect(index)
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                Text("\(index + 1)")
                                    .font(.callout.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .frame(width: 30, alignment: .leading)
                                Text(title)
                                    .foregroundStyle(.primary)
                                    .fontWeight(index == current ? .semibold : .regular)
                                Spacer()
                                if index == current {
                                    Image(systemName: "bookmark.fill").foregroundStyle(.tint)
                                }
                            }
                        }
                        .id(index)
                    }
                }
                .onAppear { proxy.scrollTo(current, anchor: .center) }
            }
            .navigationTitle("Оглавление")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

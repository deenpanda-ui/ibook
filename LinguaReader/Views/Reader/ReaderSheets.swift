import SwiftUI

// MARK: - Настройки чтения

/// Настройки чтения: темы, перевод, голос, шрифт и отступы.
struct ReaderSettingsView: View {
    @Environment(\.dismiss) private var dismiss

    @AppStorage(ReaderPrefs.fontSize) private var fontSize = ReaderPrefs.Defaults.fontSize
    @AppStorage(ReaderPrefs.font) private var fontRaw = ReaderPrefs.Defaults.font
    @AppStorage(ReaderPrefs.lineSpacing) private var lineSpacing = ReaderPrefs.Defaults.lineSpacing
    @AppStorage(ReaderPrefs.sideMargin) private var sideMargin = ReaderPrefs.Defaults.sideMargin
    @AppStorage(ReaderPrefs.verticalMargin) private var verticalMargin = ReaderPrefs.Defaults.verticalMargin
    @AppStorage(ReaderPrefs.dayTheme) private var dayThemeID = "original"
    @AppStorage(ReaderPrefs.nightTheme) private var nightThemeID = "graphite"
    @AppStorage(ReaderPrefs.customDayBG) private var customDayBG = "F0F0F0"
    @AppStorage(ReaderPrefs.customDayText) private var customDayText = "141414"
    @AppStorage(ReaderPrefs.customNightBG) private var customNightBG = "2E2E2E"
    @AppStorage(ReaderPrefs.customNightText) private var customNightText = "E8E8E8"
    @AppStorage(ReaderPrefs.translationScale) private var translationScale = ReaderPrefs.Defaults.translationScale
    @AppStorage(ReaderPrefs.tapTranslatesSentence) private var tapTranslatesSentence = true
    @AppStorage(ReaderPrefs.targetLanguage) private var targetLanguage = "ru"
    @AppStorage(ReaderPrefs.voiceGender) private var voiceGender = Speaker.Gender.female.rawValue
    @AppStorage(ReaderPrefs.voiceRate) private var voiceRate = 0.9
    @AppStorage(ReaderPrefs.voiceRegion) private var voiceRegion = "en-US"

    // Черновик оформления текста — применяется кнопкой «Применить».
    @State private var draftFont = ReaderPrefs.Defaults.font
    @State private var draftSide = ReaderPrefs.Defaults.sideMargin
    @State private var draftVertical = ReaderPrefs.Defaults.verticalMargin
    @State private var draftSize = ReaderPrefs.Defaults.fontSize
    @State private var draftSpacing = ReaderPrefs.Defaults.lineSpacing
    @State private var loaded = false

    private var dayTheme: ReaderTheme {
        ReaderTheme.resolve(id: dayThemeID, dark: false, customBG: customDayBG, customText: customDayText)
    }
    private var nightTheme: ReaderTheme {
        ReaderTheme.resolve(id: nightThemeID, dark: true, customBG: customNightBG, customText: customNightText)
    }

    private var draftChanged: Bool {
        draftFont != fontRaw || draftSide != sideMargin || draftVertical != verticalMargin
            || draftSize != fontSize || draftSpacing != lineSpacing
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    themesCard
                    translationCard
                    voiceCard
                    textCard
                }
                .padding(16)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Настройки чтения")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                }
            }
            .onAppear(perform: loadDraft)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14, content: content)
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 24))
    }

    // MARK: Темы

    private var themesCard: some View {
        VStack(spacing: 0) {
            NavigationLink {
                ThemePickerView(dark: false)
            } label: {
                themeRow(dayTheme, subtitle: "День · \(ReaderTheme.dayThemes.count + 1) тем", icon: "sun.max")
            }
            Divider().padding(.leading, 86)
            NavigationLink {
                ThemePickerView(dark: true)
            } label: {
                themeRow(nightTheme, subtitle: "Ночь · \(ReaderTheme.nightThemes.count + 1) тем", icon: "moon")
            }
        }
        .buttonStyle(.plain)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 24))
    }

    private func themeRow(_ theme: ReaderTheme, subtitle: String, icon: String) -> some View {
        HStack(spacing: 14) {
            ThemeSwatch(theme: theme).frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 3) {
                Text(theme.name).font(.headline)
                Label(subtitle, systemImage: icon).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            Text("Изменить").foregroundStyle(.secondary)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .padding(14)
        .contentShape(Rectangle())
    }

    // MARK: Перевод

    private var translationCard: some View {
        VStack(spacing: 16) {
            card {
                HStack {
                    Text("Язык перевода").font(.headline)
                    Spacer()
                    Picker("Язык перевода", selection: $targetLanguage) {
                        ForEach(TranslationService.targets, id: \.code) { item in
                            Text(item.title).tag(item.code)
                        }
                    }
                    .labelsHidden()
                }
            }

            card {
                HStack {
                    Text("Размер текста перевода").font(.headline)
                    Spacer()
                    Text("\(Int((translationScale * 100).rounded()))%").foregroundStyle(.secondary).monospacedDigit()
                }
                HStack(spacing: 12) {
                    Text("A").font(.footnote)
                    Slider(value: $translationScale, in: 0.8...1.4, step: 0.1)
                    Text("A").font(.title3)
                }
                PopoverPreview(scale: translationScale)
            }

            card {
                Toggle(isOn: $tapTranslatesSentence) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Одно касание переводит предложение").font(.headline)
                        Text(tapTranslatesSentence
                             ? "Двойное касание — перевод слова"
                             : "Одно касание — слово, двойное — предложение")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    // MARK: Голос

    private var voiceCard: some View {
        card {
            HStack {
                Text("Голос").font(.headline)
                Spacer()
                Picker("Голос", selection: $voiceGender) {
                    ForEach(Speaker.Gender.allCases) { Text($0.title).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
                .frame(width: 200)
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Скорость").font(.headline)
                    Spacer()
                    Text(String(format: "%.2f×", voiceRate)).foregroundStyle(.secondary).monospacedDigit()
                }
                Slider(value: $voiceRate, in: 0.5...1.5, step: 0.05)
            }
            HStack {
                Text("Акцент и регион").font(.headline)
                Spacer()
                Picker("Акцент", selection: $voiceRegion) {
                    ForEach(Speaker.regions, id: \.code) { Text($0.title).tag($0.code) }
                }
                .labelsHidden()
            }
            Button {
                Speaker.shared.speak("The quick brown fox jumps over the lazy dog.")
            } label: {
                Label("Прослушать", systemImage: "speaker.wave.2.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
        }
    }

    // MARK: Шрифт и отступы

    private var textCard: some View {
        card {
            Text("Шрифт").font(.headline)
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(ReaderFont(rawValue: draftFont)?.title ?? "")
                        .font(.caption).foregroundStyle(.secondary)
                    Text("The Curious Incident…")
                        .font(Font((ReaderFont(rawValue: draftFont) ?? .newYork).uiFont(size: 20) as CTFont))
                        .lineLimit(1)
                }
                Spacer()
                Menu {
                    Picker("Шрифт", selection: $draftFont) {
                        ForEach(ReaderFont.allCases) { font in
                            Text(font.title).tag(font.rawValue)
                        }
                    }
                } label: {
                    Text("Изменить")
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(.quaternary, in: .capsule)
                }
            }
            .padding(12)
            .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 16))

            slider("Боковые отступы", value: $draftSide, range: 8...60, step: 1, format: "%.0f")
            slider("Вертикальные отступы", value: $draftVertical, range: 8...80, step: 1, format: "%.0f")
            slider("Размер шрифта", value: $draftSize, range: 14...36, step: 1, format: "%.0f")
            slider("Межстрочный интервал", value: $draftSpacing, range: 1.0...2.0, step: 0.1, format: "%.1f×")

            Text("Christopher looked at the dog and thought that there were molecules in the air.")
                .font(Font((ReaderFont(rawValue: draftFont) ?? .newYork).uiFont(size: draftSize) as CTFont))
                .lineSpacing(draftSize * (draftSpacing - 1) + 2)
                .lineLimit(3)
                .padding(.horizontal, max(0, draftSide - 16))

            HStack(spacing: 12) {
                Button("Сбросить") { resetDraft() }
                    .buttonStyle(.glass)
                    .frame(maxWidth: .infinity)
                Button {
                    applyDraft()
                } label: {
                    Text("Применить").font(.headline).frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .disabled(!draftChanged)
            }
            .controlSize(.large)
        }
    }

    private func slider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>,
                        step: Double, format: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                Text(String(format: format, value.wrappedValue)).foregroundStyle(.secondary).monospacedDigit()
            }
            Slider(value: value, in: range, step: step)
        }
    }

    private func loadDraft() {
        guard !loaded else { return }
        loaded = true
        draftFont = fontRaw
        draftSide = sideMargin
        draftVertical = verticalMargin
        draftSize = fontSize
        draftSpacing = lineSpacing
    }

    private func resetDraft() {
        draftFont = ReaderPrefs.Defaults.font
        draftSide = ReaderPrefs.Defaults.sideMargin
        draftVertical = ReaderPrefs.Defaults.verticalMargin
        draftSize = ReaderPrefs.Defaults.fontSize
        draftSpacing = ReaderPrefs.Defaults.lineSpacing
    }

    private func applyDraft() {
        fontRaw = draftFont
        sideMargin = draftSide
        verticalMargin = draftVertical
        fontSize = draftSize
        lineSpacing = draftSpacing
    }
}

/// Миниатюра темы «Mm».
struct ThemeSwatch: View {
    let theme: ReaderTheme

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(uiColor: theme.background))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.secondary.opacity(0.3), lineWidth: 0.5))
            Text("Mm")
                .font(.system(size: 22, design: .serif))
                .foregroundStyle(Color(uiColor: theme.text))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Capsule()
                .fill(Color(uiColor: theme.accent))
                .frame(width: 22, height: 6)
                .padding(8)
        }
    }
}

/// Выбор дневной или ночной темы.
struct ThemePickerView: View {
    let dark: Bool

    @AppStorage(ReaderPrefs.dayTheme) private var dayThemeID = "original"
    @AppStorage(ReaderPrefs.nightTheme) private var nightThemeID = "graphite"
    @AppStorage(ReaderPrefs.customDayBG) private var customDayBG = "F0F0F0"
    @AppStorage(ReaderPrefs.customDayText) private var customDayText = "141414"
    @AppStorage(ReaderPrefs.customNightBG) private var customNightBG = "2E2E2E"
    @AppStorage(ReaderPrefs.customNightText) private var customNightText = "E8E8E8"
    @State private var showCustom = false

    private var selected: String { dark ? nightThemeID : dayThemeID }

    private var themes: [ReaderTheme] {
        ReaderTheme.themes(dark: dark) + [ReaderTheme.custom(dark: dark,
                                                             backgroundHex: dark ? customNightBG : customDayBG,
                                                             textHex: dark ? customNightText : customDayText)]
    }

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 16)], spacing: 18) {
                ForEach(themes) { theme in
                    Button {
                        if dark { nightThemeID = theme.id } else { dayThemeID = theme.id }
                    } label: {
                        VStack(spacing: 8) {
                            ThemeSwatch(theme: theme)
                                .frame(height: 90)
                                .overlay {
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .strokeBorder(theme.id == selected ? Color.accentColor : .clear, lineWidth: 3)
                                }
                            Text(theme.name).font(.footnote)
                                .foregroundStyle(theme.id == selected ? .primary : .secondary)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(16)

            Button { showCustom = true } label: {
                Label("Свои цвета", systemImage: "paintpalette").frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
            .controlSize(.large)
            .padding(.horizontal, 16)
        }
        .navigationTitle(dark ? "Ночные темы" : "Дневные темы")
        .sheet(isPresented: $showCustom) {
            CustomColorsView(isDark: dark) {
                if dark { nightThemeID = ReaderTheme.customID } else { dayThemeID = ReaderTheme.customID }
            }
        }
    }
}

/// «Свои цвета»: фон и текст для дневной или ночной темы.
struct CustomColorsView: View {
    let isDark: Bool
    var onSave: () -> Void

    @Environment(\.dismiss) private var dismiss
    @AppStorage(ReaderPrefs.customDayBG) private var customDayBG = "F0F0F0"
    @AppStorage(ReaderPrefs.customDayText) private var customDayText = "141414"
    @AppStorage(ReaderPrefs.customNightBG) private var customNightBG = "2E2E2E"
    @AppStorage(ReaderPrefs.customNightText) private var customNightText = "E8E8E8"

    @State private var background = Color.white
    @State private var textColor = Color.black

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("It was 7 minutes after midnight. The dog was lying on the grass in the middle of the lawn.")
                        .font(.system(size: 20, design: .serif))
                        .foregroundStyle(textColor)
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(background, in: .rect(cornerRadius: 16))
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
                Section(isDark ? "Ночная тема" : "Дневная тема") {
                    ColorPicker("Фон", selection: $background, supportsOpacity: false)
                    ColorPicker("Текст", selection: $textColor, supportsOpacity: false)
                }
            }
            .navigationTitle("Свои цвета")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Применить") { save() }.fontWeight(.semibold)
                }
            }
            .onAppear {
                let bg = isDark ? customNightBG : customDayBG
                let fg = isDark ? customNightText : customDayText
                background = Color(uiColor: UIColor(hex: UInt32(bg, radix: 16) ?? 0xF0F0F0))
                textColor = Color(uiColor: UIColor(hex: UInt32(fg, radix: 16) ?? 0x141414))
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func save() {
        let bg = UIColor(background).hexString
        let fg = UIColor(textColor).hexString
        if isDark {
            customNightBG = bg
            customNightText = fg
        } else {
            customDayBG = bg
            customDayText = fg
        }
        onSave()
        dismiss()
    }
}

/// Предпросмотр «пузырей» перевода в настройках.
struct PopoverPreview: View {
    let scale: Double

    var body: some View {
        VStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("detection").font(.system(size: 21 * scale, weight: .bold))
                        Text("расследование").font(.system(size: 20 * scale, weight: .medium))
                    }
                    Spacer()
                    HStack(spacing: 14) {
                        Image(systemName: "speaker.wave.2.fill")
                        Image(systemName: "plus")
                    }
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .background(.white.opacity(0.16), in: .capsule)
                }
                Rectangle().fill(.white.opacity(0.3)).frame(height: 0.5)
                Text("\(Text("detection").bold())\(Text(" · существительное").foregroundStyle(.white.opacity(0.72))) — расследование")
                    .font(.system(size: 15 * scale))
            }
            .padding(16)
            .background(Palette.coralColor, in: .rect(cornerRadius: 20))

            Text("Поэтому я решил провести ещё немного расследования сам.")
                .font(.system(size: 17 * scale, weight: .medium))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(Palette.coralColor, in: .rect(cornerRadius: 20))
        }
        .foregroundStyle(.white)
        .animation(.snappy, value: scale)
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

// MARK: - Оглавление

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

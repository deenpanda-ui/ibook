import SwiftUI
import MessageUI

/// «Сообщить об ошибке»: описание + техданные, отправка по почте, в любое приложение или на GitHub.
struct BugReportView: View {
    /// Текст, который подставляется заранее (например, текст ошибки импорта).
    var prefilled: String = ""

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var category: Category = .bug
    @State private var message = ""
    @State private var includeTechInfo = true
    @State private var showMail = false
    @FocusState private var editorFocused: Bool

    static let issuesURL = "https://github.com/deenpanda-ui/ibook/issues/new"

    enum Category: String, CaseIterable, Identifiable {
        case bug, translation, book, idea
        var id: String { rawValue }
        var title: String {
            switch self {
            case .bug: "Ошибка"
            case .translation: "Перевод"
            case .book: "Книга не открывается"
            case .idea: "Идея"
            }
        }
        var icon: String {
            switch self {
            case .bug: "ladybug.fill"
            case .translation: "character.bubble.fill"
            case .book: "book.closed.fill"
            case .idea: "lightbulb.fill"
            }
        }
    }

    private var subject: String { "Montara: \(category.title)" }

    private var reportText: String {
        var parts = [subject, "", message.trimmingCharacters(in: .whitespacesAndNewlines)]
        if includeTechInfo {
            parts += ["", "— Технические данные —", ErrorLog.deviceInfo]
            let log = ErrorLog.entries.suffix(15)
            if !log.isEmpty {
                parts += ["", "— Последние ошибки —"] + log
            }
        }
        return parts.joined(separator: "\n")
    }

    private var canSend: Bool {
        !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    // Тип обращения
                    ScrollView(.horizontal, showsIndicators: false) {
                        GlassEffectContainer(spacing: 8) {
                            HStack(spacing: 8) {
                                ForEach(Category.allCases) { item in
                                    Button {
                                        withAnimation(.snappy) { category = item }
                                    } label: {
                                        Label(item.title, systemImage: item.icon)
                                            .font(.subheadline.weight(.medium))
                                    }
                                    .modifier(SelectableGlass(selected: category == item))
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }

                    // Описание
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Что случилось?")
                            .font(.headline)
                        TextEditor(text: $message)
                            .focused($editorFocused)
                            .frame(minHeight: 160)
                            .scrollContentBackground(.hidden)
                            .padding(12)
                            .background(.thinMaterial, in: .rect(cornerRadius: 20))
                            .overlay(alignment: .topLeading) {
                                if message.isEmpty {
                                    Text("Опишите, что вы делали и что пошло не так…")
                                        .foregroundStyle(.tertiary)
                                        .padding(.horizontal, 17)
                                        .padding(.vertical, 20)
                                        .allowsHitTesting(false)
                                }
                            }
                    }

                    // Техданные
                    VStack(alignment: .leading, spacing: 10) {
                        Toggle(isOn: $includeTechInfo) {
                            Label("Приложить технические данные", systemImage: "info.circle")
                        }
                        if includeTechInfo {
                            Text(ErrorLog.deviceInfo + (ErrorLog.entries.isEmpty ? "" : "\nОшибок в журнале: \(ErrorLog.entries.count)"))
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(12)
                                .background(.primary.opacity(0.05), in: .rect(cornerRadius: 14))
                        }
                    }
                    .padding(16)
                    .background(.thinMaterial, in: .rect(cornerRadius: 22))

                    // Отправка
                    GlassEffectContainer(spacing: 10) {
                        VStack(spacing: 10) {
                            if MFMailComposeViewController.canSendMail() {
                                Button { showMail = true } label: {
                                    Label("Отправить по почте", systemImage: "envelope.fill")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.glassProminent)
                                .disabled(!canSend)
                            }

                            ShareLink(item: reportText, subject: Text(subject)) {
                                Label("Отправить через… (Telegram, WhatsApp, почта)", systemImage: "square.and.arrow.up")
                                    .frame(maxWidth: .infinity)
                            }
                            .modifier(SelectableGlass(selected: !MFMailComposeViewController.canSendMail()))
                            .disabled(!canSend)

                            Button { openGitHubIssue() } label: {
                                Label("Создать обращение на GitHub", systemImage: "chevron.left.forwardslash.chevron.right")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.glass)
                            .disabled(!canSend)
                        }
                        .controlSize(.large)
                    }

                    if !ErrorLog.entries.isEmpty {
                        Button(role: .destructive) { ErrorLog.clear() } label: {
                            Label("Очистить журнал ошибок", systemImage: "trash")
                                .font(.footnote)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .background { AmbientBackground() }
            .navigationTitle("Сообщить об ошибке")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel("Закрыть")
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Готово") { editorFocused = false }
                }
            }
            .sheet(isPresented: $showMail) {
                MailComposeView(subject: subject, body: reportText) { sent in
                    showMail = false
                    if sent { dismiss() }
                }
                .ignoresSafeArea()
            }
            .onAppear {
                if message.isEmpty && !prefilled.isEmpty {
                    message = prefilled
                    category = .book
                }
            }
        }
    }

    private func openGitHubIssue() {
        var components = URLComponents(string: Self.issuesURL)
        // Длина URL ограничена — отправляем сокращённый текст.
        components?.queryItems = [
            URLQueryItem(name: "title", value: subject),
            URLQueryItem(name: "body", value: String(reportText.prefix(5000)))
        ]
        if let url = components?.url { openURL(url) }
    }
}

struct BugReportRequest: Identifiable {
    let id = UUID()
    var prefilled: String = ""
}

/// Системное окно отправки письма.
struct MailComposeView: UIViewControllerRepresentable {
    let subject: String
    let body: String
    var onFinish: (Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    func makeUIViewController(context: Context) -> MFMailComposeViewController {
        let controller = MFMailComposeViewController()
        controller.mailComposeDelegate = context.coordinator
        controller.setSubject(subject)
        controller.setMessageBody(body, isHTML: false)
        return controller
    }

    func updateUIViewController(_ controller: MFMailComposeViewController, context: Context) {}

    @MainActor
    final class Coordinator: NSObject, MFMailComposeViewControllerDelegate {
        let onFinish: (Bool) -> Void
        init(onFinish: @escaping (Bool) -> Void) { self.onFinish = onFinish }

        func mailComposeController(_ controller: MFMailComposeViewController,
                                   didFinishWith result: MFMailComposeResult, error: Error?) {
            onFinish(result == .sent)
        }
    }
}

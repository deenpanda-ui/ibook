import Foundation
import UIKit

/// Журнал последних ошибок приложения — прикладывается к отчёту для разработчика.
enum ErrorLog {
    private static let key = "errorLog.entries"
    private static let limit = 50

    static var entries: [String] {
        UserDefaults.standard.stringArray(forKey: key) ?? []
    }

    static func record(_ message: String, context: String = "") {
        let time = Date.now.formatted(date: .numeric, time: .standard)
        let line = context.isEmpty ? "[\(time)] \(message)" : "[\(time)] \(context): \(message)"
        var list = entries
        list.append(line)
        if list.count > limit { list.removeFirst(list.count - limit) }
        UserDefaults.standard.set(list, forKey: key)
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: key)
    }

    /// Техническая информация об устройстве и приложении.
    @MainActor
    static var deviceInfo: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        var systemInfo = utsname()
        uname(&systemInfo)
        let model = withUnsafeBytes(of: &systemInfo.machine) { buffer in
            String(decoding: buffer.prefix(while: { $0 != 0 }), as: UTF8.self)
        }
        return """
        Приложение: Montara \(version) (\(build))
        Устройство: \(model)
        Система: \(UIDevice.current.systemName) \(UIDevice.current.systemVersion)
        Язык: \(Locale.current.identifier)
        """
    }
}

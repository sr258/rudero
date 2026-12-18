import Foundation

/// File name of an export (UC-30 AC1): `<app name> yyyy-MM-dd HH-mm.<ext>` in local time.
public enum ExportFileName {
    public static func make(appName: String, startDate: Date, format: ExportFormat,
                            timeZone: TimeZone = .current) -> String {
        let invalid = CharacterSet(charactersIn: "/\\:*?\"<>|").union(.controlCharacters)
        let cleaned = String(String.UnicodeScalarView(appName.unicodeScalars.map {
            invalid.contains($0) ? "-" : $0
        }))
        let name = cleaned.trimmingCharacters(in: .whitespaces).isEmpty ? "Rudero" : cleaned
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: startDate)
        let stamp = String(format: "%04d-%02d-%02d %02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0,
                           c.hour ?? 0, c.minute ?? 0)
        return "\(name) \(stamp).\(format.fileExtension)"
    }
}

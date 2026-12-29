import Foundation

/// Размер данных в читаемом виде
public enum BodySizeFormatter {
    /// `512 B`, `1.23 KB`, `4.56 MB`
    public static func format(bytes: Int64) -> String {
        switch bytes {
        case ..<1024: return "\(bytes) B"
        case ..<(1024 * 1024): return String(format: "%.2f KB", Double(bytes) / 1024)
        default: return String(format: "%.2f MB", Double(bytes) / (1024 * 1024))
        }
    }
}

/// Длительность в читаемом виде
public enum DurationFormatter {
    /// `<1 ms`, `240 ms`, `1.35 s`, `2 min 5 s`
    public static func format(_ duration: TimeInterval) -> String {
        switch duration {
        case ..<0.001: return "<1 ms"
        case ..<1: return String(format: "%.0f ms", duration * 1000)
        case ..<60: return String(format: "%.2f s", duration)
        default:
            return "\(Int(duration / 60)) min \(Int(duration.truncatingRemainder(dividingBy: 60))) s"
        }
    }
}

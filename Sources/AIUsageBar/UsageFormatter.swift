import Foundation

enum UsageFormatter {
    static func currencySymbol(_ currency: String) -> String {
        switch currency.uppercased() {
        case "CNY", "RMB": return "¥"
        case "USD": return "$"
        case "EUR": return "€"
        default: return currency + " "
        }
    }

    /// Compact form for the menu bar, e.g. "¥18.4" / "72%".
    static func menuText(_ value: UsageValue?) -> String {
        guard let value else { return "–" }
        switch value {
        case .money(let amount, let currency):
            let text = String(format: "%.1f", amount).trimShort()
            return currencySymbol(currency) + text
        case .percentage(let p):
            return "\(Int(p.rounded()))%"
        case .usedAndTotal, .remainingAndTotal:
            if case .usedAndTotal(let used, let total) = value {
                return "\(Int(used.rounded()))/\(Int(total.rounded()))"
            }
            if case .remainingAndTotal(let rem, let total) = value {
                return "\(Int(rem.rounded()))/\(Int(total.rounded()))"
            }
            return "–"
        case .resetTime(let date):
            return Self.dateShort(date)
        case .text(let t):
            return t
        }
    }

    /// Fuller form for the dropdown, e.g. "¥18.42 balance" / "72% remaining".
    static func detail(_ value: UsageValue) -> String {
        switch value {
        case .money(let amount, let currency):
            return String(format: "%@%.2f", currencySymbol(currency), amount) + " balance"
        case .percentage(let p):
            return "\(Int(p.rounded()))% remaining"
        case .usedAndTotal(let used, let total):
            return "\(trim(used)) / \(trim(total)) used"
        case .remainingAndTotal(let remaining, let total):
            return "\(trim(remaining)) / \(trim(total)) remaining"
        case .resetTime(let date):
            return "Resets " + dateShort(date)
        case .text(let t):
            return t
        }
    }

    static func trim(_ value: Double) -> String {
        if value.rounded() == value { return String(Int(value)) }
        return String(format: "%.2f", value)
    }

    static func dateShort(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.dateFormat = "MM-dd HH:mm"
        return fmt.string(from: date)
    }

    static func clockShort(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.dateFormat = "HH:mm"
        return fmt.string(from: date)
    }

    static func relative(_ date: Date?, now: Date = Date()) -> String {
        guard let date else { return "Never" }
        let seconds = Int(now.timeIntervalSince(date))
        switch seconds {
        case ..<0: return "Just now"
        case ..<60: return "\(max(seconds, 0))s ago"
        case ..<3600: return "\(seconds / 60) min ago"
        case ..<86400: return "\(seconds / 3600) h ago"
        default: return "\(seconds / 86400) d ago"
        }
    }
}

private extension String {
    func trimShort() -> String {
        // "18.0" -> "18", "18.40" -> "18.4"
        if hasSuffix(".0") { return String(dropLast(2)) }
        if hasSuffix("0"), contains(".") { return String(dropLast()) }
        return self
    }
}

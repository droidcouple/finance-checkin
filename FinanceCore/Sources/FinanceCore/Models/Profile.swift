import Foundation

/// One PAN holder. Every holding belongs to exactly one profile.
public struct Profile: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    /// Permanent Account Number, upper-cased. Used to match imported statements to a profile.
    public var pan: String
    /// Palette index for charts (0..<ChartPalette.count).
    public var colorIndex: Int

    public init(id: UUID = UUID(), name: String, pan: String, colorIndex: Int = 0) {
        self.id = id
        self.name = name
        self.pan = pan.uppercased().trimmingCharacters(in: .whitespaces)
        self.colorIndex = colorIndex
    }

    /// PAN shown with the middle characters hidden, e.g. ABCDE••••F.
    public var maskedPAN: String {
        guard pan.count == 10 else { return pan }
        return String(pan.prefix(5)) + "••••" + String(pan.suffix(1))
    }

    public static func isValidPAN(_ value: String) -> Bool {
        value.range(of: #"^[A-Z]{5}[0-9]{4}[A-Z]$"#, options: .regularExpression) != nil
    }
}

/// A named set of profiles, e.g. "Family".
public struct ProfileGroup: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var profileIDs: [UUID]

    public init(id: UUID = UUID(), name: String, profileIDs: [UUID]) {
        self.id = id
        self.name = name
        self.profileIDs = profileIDs
    }
}

/// What part of the portfolio a view is looking at.
public enum PortfolioScope: Hashable, Codable, Sendable {
    case all
    case group(UUID)
    case profile(UUID)
}

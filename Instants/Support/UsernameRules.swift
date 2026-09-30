import Foundation

/// One definition of a valid username: 3–20 of lowercase a–z, 0–9, "."
/// and "_". Before 2026-09-30 anything 3–20 characters long was accepted
/// (spaces, emoji, "%"), and "Berke" and "berke" could be two accounts.
/// Uniqueness ignoring case is also enforced server-side by migration
/// `00019`. Existing usernames that predate these rules keep working —
/// the rules apply when a username is claimed or changed.
enum UsernameRules {
    static let lengthRange = 3...20
    static let hint = "3–20 characters: lowercase letters, numbers, . and _"

    /// What the text field should hold: lowercased, no whitespace.
    static func normalized(_ input: String) -> String {
        input.lowercased().filter { !$0.isWhitespace }
    }

    static func isValid(_ username: String) -> Bool {
        lengthRange.contains(username.count)
            && username.unicodeScalars.allSatisfy { scalar in
                ("a"..."z").contains(scalar) || ("0"..."9").contains(scalar) || scalar == "." || scalar == "_"
            }
    }
}

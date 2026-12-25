import Foundation

/// The app speaks Portuguese on a Mac set to Portuguese, and English everywhere else.
public enum Language {
    case english, portuguese

    public static var current: Language =
        Locale.preferredLanguages.first?.lowercased().hasPrefix("pt") == true ? .portuguese : .english

    public static var locale: Locale {
        guard current == .portuguese else { return Locale(identifier: "en") }
        let preferred = Locale.preferredLanguages.first ?? ""
        return Locale(identifier: preferred.lowercased().hasPrefix("pt") ? preferred : "pt_PT")
    }
}

public func L(_ english: String, _ portuguese: String) -> String {
    Language.current == .portuguese ? portuguese : english
}

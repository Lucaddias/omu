import Foundation

extension String {
    /// O app do relógio ainda só existe em português.
    var localized: String { self }

    func localized(_ args: CVarArg...) -> String {
        String(format: self, locale: Locale(identifier: "pt_BR"), arguments: args)
    }
}

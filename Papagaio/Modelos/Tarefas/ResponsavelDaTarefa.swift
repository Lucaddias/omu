import Foundation

struct ResponsavelDaTarefa: Identifiable, Hashable {
    var id: String {
        let emailLimpo = email.trimmingCharacters(in: .whitespacesAndNewlines)
        if !emailLimpo.isEmpty { return "email:\(emailLimpo.lowercased())" }

        let nomeLimpo = nome
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
        return "nome:\(nomeLimpo)"
    }
    let nome: String
    let email: String

    var rotulo: String {
        email.isEmpty ? nome : "\(nome) - \(email)"
    }
}

import CryptoKit
import Foundation

enum PKCEOAuth {
    /// PKCE S256 com verificador de 96 caracteres e desafio SHA-256 em base64url.
    nonisolated static func gerar() -> (verificador: String, desafio: String) {
        let alfabeto = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
        let verificador = String((0..<96).map { _ in alfabeto.randomElement()! })
        let hash = Data(SHA256.hash(data: Data(verificador.utf8)))
        let desafio = hash.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        return (verificador, desafio)
    }
}

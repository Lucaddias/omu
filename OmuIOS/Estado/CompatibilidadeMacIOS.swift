import Foundation
import PapagaioCore
import SwiftUI

// Shims para compilar no iOS os arquivos do app Mac que o target OmuIOS
// referencia diretamente (CloudKit e modelos de equipe). Nada aqui existe
// no Mac: lá os tipos reais vivem em `Papagaio/`.

extension String {
    /// No Mac, `.localized` consulta o catálogo do app. O iOS ainda não tem
    /// catálogo próprio, então o texto segue em português como escrito.
    var localized: String {
        NSLocalizedString(self, tableName: nil, bundle: .main, value: self, comment: "")
    }

    func localized(_ args: CVarArg...) -> String {
        String(format: localized, locale: .autoupdatingCurrent, arguments: args)
    }
}

/// `EquipesDoUsuario` consulta `Biblioteca.espacoPessoal()` (view-model do Mac)
/// para recusar convites que reivindiquem o espaço pessoal. No iOS o espaço
/// pessoal é o mesmo que o `OmuIOSStore` usa.
enum Biblioteca {
    static func espacoPessoal(em defaults: UserDefaults = .standard) -> EspacoID {
        let chave = "omu.ios.espacoPessoal"
        if let texto = defaults.string(forKey: chave), let uuid = UUID(uuidString: texto) {
            return EspacoID(rawValue: uuid)
        }
        let novo = UUID()
        defaults.set(novo.uuidString, forKey: chave)
        return EspacoID(rawValue: novo)
    }
}

/// `MembroDaEquipe.swift` chama `Papagaio.iniciais(de:vazio:)` (função
/// qualificada pelo módulo do app Mac) e usa `PapagaioTema` para cores.
enum Papagaio {
    static func iniciais(de nome: String, vazio: String = "?") -> String {
        let letras = nome.split(separator: " ").prefix(2).compactMap(\.first)
        return letras.isEmpty ? vazio : String(letras).uppercased()
    }
}

enum PapagaioTema {
    static let sucesso = Color.green
    static let perigo = Color.red
    static let textoSecundario = Color.secondary
}

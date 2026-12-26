import Foundation
import SwiftUI

enum StatusDaTarefa: String, Codable {
    case naoIniciado
    case emAndamento
    case concluida

    var titulo: String {
        switch self {
        case .naoIniciado: "Não iniciado".localized
        case .emAndamento: "Em andamento".localized
        case .concluida: "Concluída".localized
        }
    }

    var simbolo: String {
        switch self {
        case .naoIniciado: "circle"
        case .emAndamento: "circle.lefthalf.filled"
        case .concluida: "checkmark.circle.fill"
        }
    }

    /// Uma cor por status, única fonte para colunas, selos e tarjas — antes
    /// cada lugar repetia o mesmo switch, e um dia iam discordar.
    var cor: Color {
        switch self {
        case .naoIniciado: OmuTema.textoSecundario
        case .emAndamento: OmuTema.destaque
        case .concluida: OmuTema.sucesso
        }
    }
}

extension StatusDaTarefa: CaseIterable {}

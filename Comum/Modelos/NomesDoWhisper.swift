import PapagaioCore

/// "Large v3 Turbo" não ajuda ninguém a escolher: o que importa é quanto ocupa e quanto entende.
extension ModeloWhisper {
    var nomeNosAjustes: String {
        switch self {
        case .tiny: "Compacto".localized
        case .base: "Leve".localized
        case .small: "Equilibrado".localized
        case .turbo: "Detalhado".localized
        }
    }

    var detalheNosAjustes: String {
        switch self {
        case .tiny: "Ocupa menos espaço. Indicado para falas claras, com pouco ruído.".localized
        case .base: "Um pouco mais de detalhe sem ocupar muito espaço.".localized
        case .small: "Mais capacidade para reconhecer palavras em falas variadas.".localized
        case .turbo: "Mais espaço e memória para lidar com conversas difíceis.".localized
        }
    }
}

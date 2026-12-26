import Foundation
import PapagaioCore

/// Há quanto tempo foi: decide o grupo da lista e quanto da data a linha
/// ainda precisa dizer.
enum FaixaDeData: Hashable, Sendable {
    case hoje
    case ontem
    case semana
    case trintaDias
    case mes(ano: Int, mes: Int)
}

/// As fronteiras entre as faixas, calculadas uma vez por dia. Comparar datas
/// com elas é bem mais barato que abrir o calendário a cada conversa.
struct ReguaDeDatas: Equatable, Sendable {
    let hoje: Date
    private let ontem: Date
    private let semana: Date
    private let trintaDias: Date
    private let calendario: Calendar

    init(agora: Date = .now, calendario: Calendar = .current) {
        let hoje = calendario.startOfDay(for: agora)
        func ha(_ dias: Int) -> Date { calendario.date(byAdding: .day, value: -dias, to: hoje) ?? hoje }
        self.hoje = hoje
        self.calendario = calendario
        ontem = ha(1)
        semana = ha(6)
        trintaDias = ha(29)
    }

    func faixa(de data: Date) -> FaixaDeData {
        if data >= hoje { return .hoje }
        if data >= ontem { return .ontem }
        if data >= semana { return .semana }
        if data >= trintaDias { return .trintaDias }
        let partes = calendario.dateComponents([.year, .month], from: data)
        return .mes(ano: partes.year ?? 0, mes: partes.month ?? 0)
    }

    // MARK: - Para ler

    func titulo(de faixa: FaixaDeData, exemplo data: Date) -> String {
        switch faixa {
        case .hoje: "Hoje".localized
        case .ontem: "Ontem".localized
        case .semana: "Últimos 7 dias".localized
        case .trintaDias: "Últimos 30 dias".localized
        case .mes:
            Self.comMaiuscula(
                mesmoAno(data)
                    ? data.formatted(.dateTime.month(.wide).locale(FormatadorDeTempo.locale))
                    : data.formatted(.dateTime.month(.wide).year().locale(FormatadorDeTempo.locale))
            )
        }
    }

    /// Só o que o título do grupo ainda não disse: "21:47" em Hoje e Ontem,
    /// "qui., 11:30" na semana, "17 de dez." antes disso. Fora do grupo dela
    /// (na busca, ou num áudio antigo que acabou de ser importado), a data vem
    /// inteira.
    func quando(_ data: Date, no grupo: FaixaDeData? = nil) -> String {
        let faixa = faixa(de: data)
        let hora = FormatadorDeTempo.hora(data)
        switch faixa {
        case .hoje: return grupo == faixa ? hora : "Hoje, %@".localized(hora)
        case .ontem: return grupo == faixa ? hora : "Ontem, %@".localized(hora)
        case .semana: return "\(data.formatted(.dateTime.weekday(.abbreviated).locale(FormatadorDeTempo.locale))), \(hora)"
        case .trintaDias, .mes:
            return grupo == faixa || mesmoAno(data)
                ? data.formatted(.dateTime.day().month(.abbreviated).locale(FormatadorDeTempo.locale))
                : data.formatted(.dateTime.day().month(.abbreviated).year().locale(FormatadorDeTempo.locale))
        }
    }

    /// Para o VoiceOver, sempre com o dia: quem percorre a lista por linhas
    /// não ouve o título do grupo de novo.
    func quandoFalado(_ data: Date) -> String {
        let hora = FormatadorDeTempo.hora(data)
        switch faixa(de: data) {
        case .hoje: return "Hoje, %@".localized(hora)
        case .ontem: return "Ontem, %@".localized(hora)
        case .semana: return "\(Self.comMaiuscula(data.formatted(.dateTime.weekday(.wide).locale(FormatadorDeTempo.locale)))), \(hora)"
        case .trintaDias, .mes:
            return mesmoAno(data)
                ? data.formatted(.dateTime.day().month(.wide).locale(FormatadorDeTempo.locale))
                : data.formatted(.dateTime.day().month(.wide).year().locale(FormatadorDeTempo.locale))
        }
    }

    private func mesmoAno(_ data: Date) -> Bool {
        calendario.isDate(data, equalTo: hoje, toGranularity: .year)
    }

    private static func comMaiuscula(_ texto: String) -> String {
        texto.prefix(1).uppercased(with: FormatadorDeTempo.locale) + texto.dropFirst()
    }

}

/// As conversas de uma mesma faixa, na ordem em que entraram na biblioteca.
struct GrupoDeData: Identifiable, Equatable {
    let faixa: FaixaDeData
    let titulo: String
    var cartoes: [CartaoDaConversa]
    var id: FaixaDeData { faixa }

    /// Hoje, Ontem, Últimos 7 dias, Últimos 30 dias e, depois, por mês. Vale
    /// quando a conversa entrou na biblioteca, como no Mac: um áudio antigo
    /// que acabou de ser importado fica onde a pessoa olha, no alto.
    static func agrupar(_ cartoes: [CartaoDaConversa], regua: ReguaDeDatas = ReguaDeDatas()) -> [GrupoDeData] {
        var grupos: [GrupoDeData] = []
        for cartao in cartoes {
            let data = cartao.entradaNaBiblioteca
            let faixa = regua.faixa(de: data)
            // A lista já chega em ordem: quase sempre é o último grupo.
            if let indice = grupos.lastIndex(where: { $0.faixa == faixa }) {
                grupos[indice].cartoes.append(cartao)
            } else {
                grupos.append(GrupoDeData(faixa: faixa, titulo: regua.titulo(de: faixa, exemplo: data), cartoes: [cartao]))
            }
        }
        return grupos
    }
}

/// Guarda o último agrupamento. O corpo da lista roda bem mais vezes do que as
/// conversas mudam, e refazer trezentas datas a cada uma custaria quadros.
@MainActor
final class AgrupadorDeConversas {
    private var cartoes: [CartaoDaConversa] = []
    private var regua: ReguaDeDatas?
    private var grupos: [GrupoDeData] = []
    /// Quantas vezes agrupou de verdade.
    private(set) var vezes = 0

    func grupos(de novos: [CartaoDaConversa], regua nova: ReguaDeDatas) -> [GrupoDeData] {
        if regua == nova, cartoes == novos { return grupos }
        cartoes = novos
        regua = nova
        grupos = GrupoDeData.agrupar(novos, regua: nova)
        vezes += 1
        return grupos
    }
}

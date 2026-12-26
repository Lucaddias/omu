import SwiftUI

extension ArquivoDoRelogio {
    /// O do iPhone, quando ele já respondeu.
    var titulo: String { conversa?.titulo ?? "Gravação das \(FormatadorDeTempo.hora(gravacao.criadaEm))" }

    /// "Hoje, 14:20 · 12 min", "23 de dez., 10:16 · 40 s": tem de caber numa linha do pulso.
    var quando: String {
        let data = gravacao.criadaEm
        let recente = Calendar.current.isDateInToday(data) || Calendar.current.isDateInYesterday(data)
        let dia = recente
            ? FormatadorDeTempo.dia(data) : data.formatted(.dateTime.day().month(.abbreviated).locale(FormatadorDeTempo.locale))
        return "\(dia), \(FormatadorDeTempo.hora(data)) · \(FormatadorDeTempo.duracao(gravacao.duracao))"
    }
}

extension SituacaoDoRelogio {
    var falhou: Bool { if case .falhou = self { true } else { false } }

    /// Uma linha. `nil`: está pronta, e não há o que dizer. `aSalvo`: o áudio já está no iPhone.
    func curta(aSalvo: Bool) -> String? {
        switch self {
        case .pronta: nil
        case .gravando: "Gravando"
        case .esperandoIPhone: "Esperando o iPhone"
        case .enviando: "Indo para o iPhone"
        case .noIPhone: "Na fila do iPhone"
        case .transcrevendo: "O iPhone está ouvindo"
        case .abrirNoIPhone: "Abra o Ōmu no iPhone"
        case .falhou: aSalvo ? "Falta transcrever" : "Não deu certo"
        }
    }

    var simbolo: String {
        switch self {
        case .pronta: "checkmark"
        case .gravando: "waveform"
        case .esperandoIPhone: "iphone.slash"
        case .enviando: "arrow.up"
        case .noIPhone: "clock"
        case .transcrevendo: "waveform"
        case .abrirNoIPhone: "iphone"
        case .falhou: "exclamationmark.triangle.fill"
        }
    }

    /// O que está acontecendo e, quando depende da pessoa, o que fazer.
    var explicacao: String? {
        switch self {
        case .pronta, .gravando: nil
        case .esperandoIPhone: "Está guardada aqui. Vai sozinha quando o iPhone estiver por perto."
        case .enviando: "Deixe o iPhone por perto até terminar."
        case .noIPhone: "Já está a salvo no iPhone. O texto aparece aqui quando ficar pronto."
        case .transcrevendo: "O texto aparece aqui quando ficar pronto."
        case .abrirNoIPhone: "O iPhone parou no meio. Abra o Ōmu nele para terminar."
        case let .falhou(motivo): motivo
        }
    }
}

/// Símbolo e texto juntos, na mesma linha de base.
struct EtiquetaColada: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            configuration.icon.imageScale(.small)
            configuration.title
        }
    }
}

extension LabelStyle where Self == EtiquetaColada {
    static var colado: EtiquetaColada { .init() }
}

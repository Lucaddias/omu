import Foundation
import PapagaioCore

/// Etapa do trabalho em andamento numa conversa.
enum FaseDeProcessamentoIOS: Equatable, Sendable {
    case naFila
    case transcrevendo
    case separandoVozes
    case resumindo
    case salvando

    init(_ fase: PipelineDeArquivo.Fase) {
        self = switch fase {
        case .transcrevendo: .transcrevendo
        case .diarizando, .resolvendoFalantes: .separandoVozes
        case .traduzindo, .resumindo: .resumindo
        case .salvando: .salvando
        }
    }

    var texto: String {
        switch self {
        case .naFila: "Na fila para transcrever"
        case .transcrevendo: "Transcrevendo…"
        case .separandoVozes: "Separando as vozes…"
        case .resumindo: "Resumindo…"
        case .salvando: "Salvando…"
        }
    }

    var simbolo: String {
        switch self {
        case .naFila: "clock"
        case .transcrevendo: "waveform"
        case .separandoVozes: "person.2.wave.2"
        case .resumindo: "sparkles"
        case .salvando: "checkmark"
        }
    }
}

/// Por que uma conversa parou no meio do caminho. Fica guardado: quem reabre
/// o app no dia seguinte ainda vê o motivo e o botão certo.
enum FalhaDeProcessamentoIOS: Equatable, Sendable, Codable {
    case semPermissaoDeFala
    case idiomaIndisponivel
    case faltaModelo
    case audioAusente
    /// A transcrição está salva; só o resumo não saiu.
    case resumo(String)
    case outra(String)

    init(_ erro: any Error) {
        self = switch erro {
        case TranscricaoApple.Falha.permissao: .semPermissaoDeFala
        case TranscricaoApple.Falha.idioma: .idiomaIndisponivel
        default: .outra(erro.localizedDescription)
        }
    }

    var ehDoResumo: Bool {
        if case .resumo = self { true } else { false }
    }
}

/// Tudo o que a lista e o detalhe precisam saber sobre em que pé está uma
/// conversa. "Pronta" é o normal e não aparece em lugar nenhum.
enum SituacaoDaConversa: Equatable {
    case pronta
    case semResumo
    case trabalhando(FaseDeProcessamentoIOS)
    /// Ainda sem transcrição e sem ninguém trabalhando nela aqui. Acontece
    /// com conversas gravadas em outro aparelho.
    case esperando
    case semFala
    case falhou(FalhaDeProcessamentoIOS)

    /// O que a pessoa pode fazer agora.
    enum Acao: Equatable {
        case transcrever, resumir, abrirAjustesDoIOS, escolherTranscricao, baixarModelo

        var titulo: String {
            switch self {
            case .transcrever: "Tentar de novo"
            case .resumir: "Tentar de novo"
            case .abrirAjustesDoIOS: "Abrir Ajustes"
            case .escolherTranscricao: "Ver opções"
            case .baixarModelo: "Baixar modelo"
            }
        }
    }

    /// Só o que pede atenção aparece na lista.
    var pedeAtencao: Bool {
        switch self {
        case .pronta, .semResumo, .semFala: false
        case .trabalhando, .esperando, .falhou: true
        }
    }

    var estaTrabalhando: Bool {
        if case .trabalhando = self { true } else { false }
    }

    var titulo: String {
        switch self {
        case .pronta: "Pronta"
        case .semResumo: "Sem resumo"
        case let .trabalhando(fase): fase.texto
        case .esperando: "Ainda sem transcrição"
        case .semFala: "Nenhuma fala encontrada"
        case let .falhou(falha): falha.ehDoResumo ? "O resumo não saiu" : "Não deu para transcrever"
        }
    }

    var detalhe: String? {
        switch self {
        case .pronta: nil
        case .semResumo: nil
        case .trabalhando(.naFila): "Começa assim que a conversa anterior terminar."
        case .trabalhando(.resumindo): "A transcrição já está salva."
        case .trabalhando: "Você pode sair desta tela: o áudio já está salvo."
        case .esperando: "O áudio está guardado. Dá para transcrever quando quiser."
        case .semFala: "O áudio está guardado, mas não encontramos voz nele."
        case let .falhou(falha):
            switch falha {
            case .semPermissaoDeFala:
                "O Ōmu precisa da permissão de Reconhecimento de Fala. O áudio está salvo."
            case .idiomaIndisponivel:
                "O iPhone ainda não tem o reconhecimento de fala deste idioma. Ative o Ditado em Ajustes › Geral › Teclado, ou use o Whisper. O áudio está salvo."
            case .faltaModelo:
                "A transcrição está no Whisper, mas o modelo não foi baixado. O áudio está salvo."
            case .audioAusente:
                "O áudio desta conversa não está neste aparelho."
            case let .resumo(motivo), let .outra(motivo):
                motivo
            }
        }
    }

    var simbolo: String {
        switch self {
        case .pronta: "checkmark.circle.fill"
        case .semResumo: "text.alignleft"
        case let .trabalhando(fase): fase.simbolo
        case .esperando: "waveform"
        case .semFala: "waveform.slash"
        case .falhou: "exclamationmark.triangle.fill"
        }
    }

    var acao: Acao? {
        switch self {
        case .pronta, .trabalhando, .semFala: nil
        case .semResumo: .resumir
        case .esperando: .transcrever
        case let .falhou(falha):
            switch falha {
            case .semPermissaoDeFala: .abrirAjustesDoIOS
            case .idiomaIndisponivel: .escolherTranscricao
            case .faltaModelo: .baixarModelo
            case .audioAusente: nil
            case .resumo: .resumir
            case .outra: .transcrever
            }
        }
    }

    /// Para quem já resolveu por conta própria o que impedia.
    var outraAcao: Acao? {
        switch self {
        case .falhou(.semPermissaoDeFala), .falhou(.idiomaIndisponivel), .falhou(.faltaModelo): .transcrever
        default: nil
        }
    }
}

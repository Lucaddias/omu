import AVFoundation
import Foundation

/// O que pode calar o microfone no iPhone e no iPad.
public enum CapturaIOS {
    public enum Interrupcao: Equatable, Sendable {
        case ligacaoOuOutroApp, microfoneIndisponivel, servicoDeAudioReiniciado, semEspaco
    }
}

extension CapturaIOS.Interrupcao {
    /// Vai com a conversa pronta: a pessoa precisa saber que falta um pedaço.
    var avisoNoFim: String {
        switch self {
        case .ligacaoOuOutroApp:
            "Uma ligação ou outro app usou o microfone durante a gravação. O que foi dito nesse intervalo não está no áudio."
        case .microfoneIndisponivel:
            "O microfone ficou indisponível durante a gravação. O que foi dito nesse intervalo não está no áudio."
        case .servicoDeAudioReiniciado:
            "O sistema reiniciou o áudio durante a gravação. O que foi dito nesse intervalo não está no áudio."
        case .semEspaco:
            "A gravação parou porque faltou espaço no aparelho. O áudio até ali está salvo."
        }
    }
}

/// O que fazer quando o sistema mexe no microfone no meio da gravação. Só recebe fatos e devolve passos, para
/// a regra ser testada sem microfone; quem age é a `SessaoGravacao`.
struct RegraDaInterrupcao: Equatable {
    enum Fato: Equatable {
        /// Ligação, alarme ou outro app.
        case microfoneTomado(CapturaIOS.Interrupcao)
        /// `podeVoltar` é a recomendação do sistema. Ela não vem, por exemplo, quando a pessoa foi gravar em
        /// outro app.
        case microfoneDevolvido(podeVoltar: Bool)
        /// O fone que era o microfone saiu; o do aparelho pode assumir na hora.
        case fonePerdido
        case rotaMudou(temEntrada: Bool)
        case servicoReiniciado
        /// O gravador parou sem que ninguém pedisse.
        case gravadorParou
        case espacoAcabou
        case appSaiuDeCena
        case appVoltou
    }

    enum Passo: Equatable {
        /// O arquivo atual é fechado: o que foi gravado fica inteiro em disco.
        case fecharParte
        case avisar(CapturaIOS.Interrupcao)
        case tentarRetomar
    }

    enum Situacao: Equatable {
        case gravando
        /// Pela pessoa.
        case pausada
        /// Pelo sistema.
        case interrompida(CapturaIOS.Interrupcao)
    }

    private(set) var situacao = Situacao.gravando
    /// Muda a cada vez que o sistema toma o microfone: uma retomada que estava a caminho perde a validade.
    private(set) var tomadas = 0
    /// O sistema liberou, mas a retomada não pegou (em segundo plano ela pode ser recusada).
    private var voltaPendente = false

    mutating func receber(_ fato: Fato) -> [Passo] {
        switch fato {
        case .microfoneTomado, .fonePerdido, .servicoReiniciado: tomadas += 1
        default: break
        }

        switch (situacao, fato) {
        case (.gravando, .microfoneTomado(let motivo)):
            return interromper(motivo)
        case (.gravando, .fonePerdido), (.gravando, .gravadorParou):
            return interromper(.microfoneIndisponivel) + [.tentarRetomar]
        case (.gravando, .rotaMudou(temEntrada: false)):
            return interromper(.microfoneIndisponivel)
        case (.gravando, .servicoReiniciado):
            return interromper(.servicoDeAudioReiniciado) + [.tentarRetomar]
        case (.gravando, .espacoAcabou):
            return interromper(.semEspaco)

        // Quem pausou já sabe que parou. O arquivo é fechado porque o gravador não serve mais ou porque, em
        // segundo plano, o app pode ser suspenso e encerrado a qualquer momento.
        case (.pausada, .microfoneTomado), (.pausada, .fonePerdido), (.pausada, .servicoReiniciado),
             (.pausada, .gravadorParou), (.pausada, .appSaiuDeCena):
            return [.fecharParte]

        case (.interrompida(let atual), .microfoneTomado(let novo)) where atual != novo && atual != .semEspaco:
            situacao = .interrompida(novo)
            voltaPendente = false
            return [.avisar(novo)]
        case (.interrompida(let motivo), .microfoneDevolvido(let podeVoltar)):
            // Microfone que volta a existir não é outro app cedendo a vez: não há a quem perguntar.
            let volta = motivo == .microfoneIndisponivel || (podeVoltar && motivo != .semEspaco)
            return volta ? [.tentarRetomar] : []
        case (.interrompida(.microfoneIndisponivel), .rotaMudou(temEntrada: true)):
            return [.tentarRetomar]
        case (.interrompida, .appVoltou) where voltaPendente:
            return [.tentarRetomar]
        default:
            return []
        }
    }

    mutating func pausou() {
        situacao = .pausada
        voltaPendente = false
    }

    mutating func retomou() {
        situacao = .gravando
        voltaPendente = false
    }

    mutating func naoRetomou() {
        voltaPendente = true
    }

    mutating func interromper(_ motivo: CapturaIOS.Interrupcao) -> [Passo] {
        situacao = .interrompida(motivo)
        voltaPendente = false
        return [.fecharParte, .avisar(motivo)]
    }
}

#if os(iOS)
extension RegraDaInterrupcao.Fato {
    /// Traduz `AVAudioSession.interruptionNotification`.
    init?(interrupcao aviso: Notification) {
        guard let bruto = aviso.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let tipo = AVAudioSession.InterruptionType(rawValue: bruto)
        else { return nil }
        switch tipo {
        case .began:
            let motivo = (aviso.userInfo?[AVAudioSessionInterruptionReasonKey] as? UInt)
                .flatMap(AVAudioSession.InterruptionReason.init(rawValue:))
            self = switch motivo {
            case .builtInMicMuted: .microfoneTomado(.microfoneIndisponivel)
            case .routeDisconnected: .fonePerdido
            default: .microfoneTomado(.ligacaoOuOutroApp)
            }
        case .ended:
            let opcoes = (aviso.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt)
                .map(AVAudioSession.InterruptionOptions.init(rawValue:))
            self = .microfoneDevolvido(podeVoltar: opcoes?.contains(.shouldResume) == true)
        @unknown default:
            return nil
        }
    }
}
#endif

import PapagaioCore
import SwiftUI

extension GravadorIOS.Estado {
    var tituloNaGravacao: String {
        switch self {
        case .gravando: "Gravando"
        case .pausado: "Pausado"
        case .interrompido: "Gravação interrompida"
        case .parado, .iniciando, .encerrando: "Gravação"
        }
    }

    var simboloNaGravacao: String {
        switch self {
        case .gravando: "record.circle.fill"
        case .pausado: "pause.circle"
        case .interrompido: "exclamationmark.circle"
        case .parado, .iniciando, .encerrando: "mic"
        }
    }
}

extension GravadorIOS.Falha {
    var tituloNaGravacao: String {
        switch self {
        case .semPermissao: "O microfone está desligado para o Ōmu"
        case .semEspaco: "Faltou espaço para gravar"
        case .outra: "Não foi possível começar a gravação"
        }
    }

    var mensagemNaGravacao: String {
        switch self {
        case .semPermissao: "Permita o acesso ao microfone nos Ajustes. A gravação começa quando você voltar."
        case .semEspaco: "Libere espaço neste iPhone e tente novamente."
        case .outra: "Confira o microfone e tente novamente."
        }
    }

    var simboloNaGravacao: String {
        switch self {
        case .semPermissao: "mic.slash"
        case .semEspaco: "internaldrive"
        case .outra: "exclamationmark.circle"
        }
    }
}

extension CapturaIOS.Interrupcao {
    var mensagemNaGravacao: String {
        let causa = switch self {
        case .ligacaoOuOutroApp: "Uma ligação ou outro app usou o microfone."
        case .microfoneIndisponivel: "O microfone ficou indisponível."
        case .servicoDeAudioReiniciado: "O iPhone reiniciou o áudio."
        case .semEspaco: "Faltou espaço neste iPhone. Libere espaço para continuar."
        }
        return "\(causa) O áudio até aqui está salvo."
    }
}

#if DEBUG
extension EnvironmentValues {
    @Entry var gravadorParaRetrato: GravadorIOS? = nil
}
#endif

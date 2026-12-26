import PapagaioCore
import SwiftUI

extension OmuIOSStore: LojaDeConversas {
    var defaults: UserDefaults { ambiente.defaults }
    var gravando: Bool { gravador.estado != .parado }

    func fontesDeAudio(_ arquivo: Arquivo) -> [URL] { biblioteca.fontesDeAudio(arquivo) }
    var podeBaixarAudio: Bool { icloud.ligado }
    func baixarAudio(de arquivo: Arquivo) async { await icloud.baixarAudioSeNecessario(arquivo) }

    func mudarNotas(
        de id: ArquivoID, gravando notas: [NotaDaConversa], apagando: Set<UUID>
    ) async -> [NotaDaConversa]? {
        await biblioteca.mudarNotas(de: id, gravando: notas, apagando: apagando)
    }

    func reler(_ id: ArquivoID) async { await biblioteca.atualizar(id) }
    func resumir(_ id: ArquivoID) { processador.resumir(id) }

    var ofertaDeResumo: OfertaDeResumo {
        var oferta = OfertaDeResumo(
            explicacao: "Visão geral, próximos passos e temas, a partir da transcrição. O texto vai para a nuvem privada da Apple, sem o áudio."
        )
        if NuvemPrivada.disponibilidade != .disponivel {
            oferta.impedimento = .init(texto: NuvemPrivada.disponibilidade.mensagem, simbolo: "icloud.slash")
        } else if NuvemPrivada.cota.limiteAtingido {
            let volta = NuvemPrivada.cota.reiniciaEm
                .map { " Volta \(FormatadorDeTempo.dataComHora($0).lowercased())." } ?? ""
            oferta.ressalva = .init(texto: "O limite de hoje acabou.\(volta)", simbolo: "hourglass")
        }
        return oferta
    }

    func avisar(_ texto: String, simbolo: String, desfazer: (@MainActor () -> Void)?) {
        avisos.mostrar(texto, simbolo: simbolo, acao: desfazer.map { .init(titulo: "Desfazer", executar: $0) })
    }
}

extension ModeloDoDetalhe {
    /// No iPhone só existe uma loja: a do app.
    var store: OmuIOSStore { loja as! OmuIOSStore }
}

extension View {
    func comAvisos(da loja: any LojaDeConversas) -> some View {
        comAvisos((loja as! OmuIOSStore).avisos)
    }
}

#if DEBUG
import Foundation

/// `-OmuSementeDoRelogio`: uma conversa em cada situação, para ver as telas e testar sem gravar nada.
enum SementesDoRelogio {
    static func plantar(em arquivos: ArquivosDoRelogio) {
        let agora = Date.now
        func guardar(
            _ minutosAtras: Double, _ duracao: TimeInterval, _ situacao: SituacaoDoRelogio, aSalvo: Bool = true,
            _ conversa: ConversaNoRelogio? = nil
        ) {
            var arquivo = ArquivoDoRelogio(gravacao: .init(id: UUID(), criadaEm: agora.addingTimeInterval(-minutosAtras * 60)))
            arquivo.gravacao.duracao = duracao
            arquivo.situacao = situacao
            arquivo.conversa = conversa
            arquivo.confirmadaNoIPhone = aSalvo
            arquivo.ultimaRevisao = 1
            try? arquivos.guardar(arquivo)
        }
        guardar(2, 95, .esperandoIPhone, aSalvo: false)
        guardar(30, 724, .transcrevendo)
        guardar(95, 1_510, .pronta, ConversaNoRelogio(
            titulo: "Combinado com a gráfica",
            falas: [
                .init(texto: "A prova de cor chega na terça de manhã.", voz: "Marina", ordemDaVoz: 0, inicio: 0),
                .init(texto: "Se aprovar no mesmo dia, dá para entregar tudo na sexta?", voz: "Rafael", ordemDaVoz: 1, inicio: 6),
                .init(texto: "Dá. Mas o papel tem de ser o que já está em estoque.", voz: "Marina", ordemDaVoz: 0, inicio: 12),
                .init(texto: "Fechado, então. Eu confirmo por mensagem hoje à noite.", voz: "Rafael", ordemDaVoz: 1, inicio: 19),
            ],
            resumo: "Prova de cor na terça e entrega na sexta, com o papel que já está em estoque."
        ))
        guardar(1_500, 3_720, .abrirNoIPhone)
        guardar(2_900, 40, .falhou("O áudio está salvo. Permita o Reconhecimento de Fala no iPhone."))
        guardar(3_100, 75, .falhou("O iPhone não conseguiu abrir este áudio."), aSalvo: false)
        guardar(4_400, 12, .pronta, ConversaNoRelogio(titulo: "Conversa de domingo, 11:02", falas: [], resumo: nil))
    }
}
#endif

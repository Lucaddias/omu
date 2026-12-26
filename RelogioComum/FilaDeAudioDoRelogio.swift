import Foundation

@MainActor
struct FilaDeAudioDoRelogio {
    let arquivos: ArquivosDoRelogio

    func pendentes(semDuplicar filaDoSistema: Set<UUID>) -> [ArquivoDoRelogio] {
        arquivos.listar().filter { arquivo in
            if arquivo.situacao == .gravando { return false }
            if case .falhou = arquivo.situacao { return false }
            return !arquivo.confirmadaNoIPhone && !filaDoSistema.contains(arquivo.id)
                && FileManager.default.fileExists(atPath: arquivos.audio(arquivo.gravacao).path)
        }
    }

    func receber(_ atualizacao: AtualizacaoDoIPhone) throws {
        guard var arquivo = arquivos.ler(atualizacao.id),
              atualizacao.revisao > (arquivo.ultimaRevisao ?? 0)
        else { return }

        arquivo.ultimaRevisao = atualizacao.revisao
        switch atualizacao.conteudo {
        case .apagada:
            // O iPhone só envia este estado se a conversa foi salva e depois apagada.
            try arquivos.apagar(arquivo.id)
        case let .salva(situacao, conversa):
            arquivo.confirmadaNoIPhone = true
            arquivo.situacao = situacao
            arquivo.conversa = conversa ?? arquivo.conversa
            try arquivos.guardar(arquivo)
            limparAudio(arquivo)
        case let .importacaoFalhou(motivo):
            guard !arquivo.confirmadaNoIPhone else { return }
            arquivo.situacao = .falhou(motivo)
            try arquivos.guardar(arquivo)
        }
    }

    func limparRecentes(limite: Int = 20) {
        let lista = arquivos.listar()
        for arquivo in lista where arquivo.confirmadaNoIPhone { limparAudio(arquivo) }
        for arquivo in lista.dropFirst(limite) where arquivo.confirmadaNoIPhone {
            try? arquivos.apagar(arquivo.id)
        }
    }

    private func limparAudio(_ arquivo: ArquivoDoRelogio) {
        try? FileManager.default.removeItem(at: arquivos.audio(arquivo.gravacao))
    }
}

import Foundation

/// O que a página da equipe pede ao iCloud. Em funções soltas para a página existir sem ele, na demonstração.
@MainActor
struct AcoesDaEquipe {
    var pessoas: (EquipeDisponivel) async throws -> [ParticipanteDaEquipe]
    var renomear: (_ pessoa: String, _ nome: String, EquipeDisponivel) async throws -> Void
    var mudarPermissao: (_ pessoa: String, ParticipanteDaEquipe.Permissao, EquipeDisponivel) async throws -> Void
    var remover: (_ pessoa: String, EquipeDisponivel) async throws -> Void
    var configurar: (ConfiguracoesDaEquipe, EquipeDisponivel) async throws -> Void
    var trocarCodigo: (EquipeDisponivel) async throws -> EquipeDisponivel
    var reativarCodigo: (EquipeDisponivel) async throws -> EquipeDisponivel
    var excluir: (EquipeDisponivel) async throws -> Void
}

extension AcoesDaEquipe {
    /// `servico` só nasce no primeiro uso: criar o container do iCloud exige o app assinado.
    init(
        servico: @escaping @MainActor () -> ServicoDeEquipesCloudKit, nomeDoPerfil: String,
        excluir: @escaping (EquipeDisponivel) async throws -> Void
    ) {
        self.init(
            pessoas: { equipe in
                // O iCloud só mostra todo mundo a quem criou a equipe.
                equipe.minha
                    ? try await servico().participantes(da: equipe)
                    : [try await servico().meuParticipante(da: equipe, nomePadrao: nomeDoPerfil)]
            },
            renomear: { try await servico().atualizarNome(de: $0, para: $1, na: $2) },
            mudarPermissao: { try await servico().atualizarPermissao(do: $0, para: $1, na: $2) },
            remover: { try await servico().removerParticipante($0, da: $1) },
            configurar: { try await servico().atualizarConfiguracoes($0, da: $1) },
            trocarCodigo: { try await servico().rotacionarCodigo(da: $0) },
            reativarCodigo: { try await servico().ativarEntradaPorCodigo(na: $0) },
            excluir: excluir
        )
    }
}

extension EquipeDisponivel {
    /// Criada por esta Conta Apple: é quem manda nela.
    var minha: Bool { bancoCloudKit == BancoCloudKitDaEquipe.privado.rawValue }
}

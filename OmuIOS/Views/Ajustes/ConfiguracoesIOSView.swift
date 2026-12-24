import CloudKit
import PapagaioCore
import SwiftUI

struct ConfiguracoesIOSView: View {
    let store: OmuIOSStore
    @Environment(\.dismiss) private var fechar
    @Environment(\.scenePhase) private var fase
    @State private var caminho: [PaginaDosAjustes]
    @State private var conta: ContaDosAjustes = .consultando
    @State private var espaco: EspacoDosAjustes?

    init(store: OmuIOSStore, secao: SecaoDosAjustes = .inicio) {
        self.store = store
        _conta = State(initialValue: store.icloud.ligado ? .consultando : .desligada)
        _caminho = State(initialValue: PaginaDosAjustes(secao).map { [$0] } ?? [])
    }

    var body: some View {
        NavigationStack(path: $caminho) {
            inicio
                .navigationTitle("Ajustes")
                .toolbarTitleDisplayMode(.inline)
                .navigationDestination(for: PaginaDosAjustes.self, destination: pagina)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Concluir") { fechar() }
                    }
                }
        }
        .tint(OmuIOSTema.destaqueEscuro)
        .fundoOmu()
        .presentationBackground(OmuIOSTema.fundo)
        .task(id: fase) {
            guard fase == .active else { return }
            await consultarConta()
        }
        .task(id: caminho) {
            guard caminho.isEmpty || caminho.last == .armazenamento else { return }
            let medido = await EspacoDosAjustes.medir(raiz: store.ambiente.raiz)
            if !Task.isCancelled { espaco = medido }
        }
        .task { store.modelos.atualizar() }
    }

    private var inicio: some View {
        TelaDeAjustes {
            GrupoDeAjustes("Conversas") {
                atalho(.transcricao, valor: store.modelos.motor == .apple
                    ? "iPhone" : (store.modelos.pronto ? "Whisper" : "Whisper · falta baixar"))
                atalho(.resumo, valor: NuvemPrivada.disponibilidade == .disponivel
                    ? (store.processador.resumirSozinho ? "Automático" : "Quando pedir") : "Indisponível")
                atalho(.icloud, valor: conta.titulo)
                atalho(.equipes, valor: store.equipes.espacoAtivo?.nome ?? "Pessoal")
            }
            GrupoDeAjustes("Neste iPhone") {
                atalho(.armazenamento, valor: espaco.map { EspacoDosAjustes.formatar($0.total) } ?? "Medindo…")
                atalho(.lixeira, valor: store.biblioteca.lixeira.isEmpty
                    ? "Vazia" : "\(store.biblioteca.lixeira.count)")
                atalho(.privacidade, valor: "Dados e permissões")
                atalho(.sobre, valor: DadosDosAjustes.versao)
            }
        }
        .accessibilityIdentifier("ajustes-inicio")
    }

    @ViewBuilder
    private func pagina(_ pagina: PaginaDosAjustes) -> some View {
        Group {
            switch pagina {
            case .transcricao: TranscricaoNosAjustes(store: store)
            case .whisper: TranscricaoNosAjustes(store: store, gerenciarWhisper: true)
            case .resumo: ResumoNosAjustes(store: store)
            case .icloud: ICloudNosAjustes(conta: conta, consultar: consultarConta)
            case .equipes: EquipesNosAjustes(store: store)
            case .armazenamento:
                ArmazenamentoNosAjustes(espaco: espaco) {
                    atalho(.whisper, valor: "Gerenciar downloads")
                    atalho(.lixeira, valor: "Revisar conversas")
                }
            case .lixeira: LixeiraNosAjustes(store: store)
            case .privacidade: PrivacidadeNosAjustes()
            case .sobre: SobreNosAjustes(store: store)
            }
        }
        .navigationTitle(pagina.titulo)
        .toolbarTitleDisplayMode(.inline)
        .accessibilityIdentifier("ajustes-\(pagina.rawValue)")
    }

    private func atalho(_ pagina: PaginaDosAjustes, valor: String) -> some View {
        NavigationLink(value: pagina) {
            LinhaDeAjustes(pagina.titulo, simbolo: pagina.simbolo, valor: valor, temSeta: true)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("abrir-\(pagina.rawValue)")
    }

    private func consultarConta() async {
        guard store.icloud.ligado, let identificador = store.ambiente.containerDoICloud else {
            conta = .desligada
            return
        }
        conta = .consultando
        do {
            let estado = try await CKContainer(identifier: identificador).accountStatus()
            guard !Task.isCancelled else { return }
            switch estado {
            case .available: conta = .conectada
            case .noAccount: conta = .semConta
            case .restricted: conta = .restrita
            default: conta = .indisponivel
            }
        } catch {
            if !Task.isCancelled { conta = .indisponivel }
        }
    }
}

private enum PaginaDosAjustes: String, Hashable {
    case transcricao, whisper, resumo, icloud, equipes, armazenamento, lixeira, privacidade, sobre

    init?(_ secao: SecaoDosAjustes) {
        switch secao {
        case .inicio: return nil
        case .transcricao: self = .transcricao
        case .equipes: self = .equipes
        case .lixeira: self = .lixeira
        }
    }

    var titulo: String {
        switch self {
        case .transcricao: "Quem transcreve"
        case .whisper: "Whisper"
        case .resumo: "Resumo"
        case .icloud: "iCloud"
        case .equipes: "Equipes"
        case .armazenamento: "Armazenamento"
        case .lixeira: "Apagadas recentemente"
        case .privacidade: "Privacidade"
        case .sobre: "Sobre"
        }
    }

    var simbolo: String {
        switch self {
        case .transcricao, .whisper: "waveform"
        case .resumo: "text.alignleft"
        case .icloud: "icloud"
        case .equipes: "person.2"
        case .armazenamento: "internaldrive"
        case .lixeira: "trash"
        case .privacidade: "lock.shield"
        case .sobre: "info.circle"
        }
    }
}

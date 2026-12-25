import PapagaioCore
import SwiftUI

/// Folha curta para escolher a pasta de uma conversa, ou criar uma na hora.
struct SeletorDePastaIOS: View {
    let store: OmuIOSStore
    let arquivoID: ArquivoID

    @Environment(\.dismiss) private var fechar
    @State private var novaPasta = ""
    @FocusState private var digitando: Bool

    private var atual: String? { store.pastas.pasta(de: arquivoID) }
    private var nomeNovo: String { novaPasta.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    campo.linhaOmu()
                }
                Section {
                    opcao("Sem pasta", simbolo: "tray", valor: nil)
                    ForEach(store.pastas.nomes, id: \.self) { opcao($0, simbolo: "folder", valor: $0) }
                } header: {
                    if let titulo = store.cartao(arquivoID)?.titulo {
                        CabecalhoDeSecaoIOS("Onde guardar “\(titulo)”").lineLimit(2)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .listSectionSpacing(OmuIOSTema.Espaco.largo)
            .contentMargins(.top, OmuIOSTema.Espaco.curto, for: .scrollContent)
            .fundoOmu()
            .navigationTitle("Mover para pasta")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar", systemImage: "xmark", role: .cancel) { fechar() }
                }
            }
        }
        .tint(OmuIOSTema.destaqueEscuro)
        .presentationDetents([.medium, .large])
        .presentationBackground(OmuIOSTema.fundo)
        .comAvisos(store.avisos)
    }

    private var campo: some View {
        HStack(spacing: OmuIOSTema.Espaco.medio) {
            Image(systemName: "folder.badge.plus")
                .foregroundStyle(OmuIOSTema.destaqueEscuro)
                .frame(minWidth: 26)
                .accessibilityHidden(true)
            TextField(
                "Nova pasta", text: $novaPasta,
                prompt: Text("Nova pasta").foregroundStyle(OmuIOSTema.textoSecundario)
            )
            .foregroundStyle(OmuIOSTema.texto)
            .focused($digitando)
            .submitLabel(.done)
            .onSubmit(criarEMover)
            if !nomeNovo.isEmpty {
                // Nome que já existe não vira outra pasta: a conversa vai para
                // a que está lá.
                Button(store.pastas.nomeIgual(a: nomeNovo) == nil ? "Criar" : "Mover", action: criarEMover)
                    .buttonStyle(EstiloDeBotaoNaLinha())
                    .transition(.scale(scale: 0.8, anchor: .trailing).combined(with: .opacity))
            }
        }
        .frame(minHeight: OmuIOSTema.alvoDeToque - OmuIOSTema.Espaco.medio)
        .animation(OmuIOSTema.Movimento.rapido, value: nomeNovo.isEmpty)
    }

    private func opcao(_ titulo: String, simbolo: String, valor: String?) -> some View {
        Button {
            mover(para: valor)
        } label: {
            HStack(spacing: OmuIOSTema.Espaco.medio) {
                Image(systemName: atual == valor && valor != nil ? "\(simbolo).fill" : simbolo)
                    .foregroundStyle(OmuIOSTema.destaqueEscuro)
                    .frame(minWidth: 26)
                    .accessibilityHidden(true)
                Text(titulo)
                    .foregroundStyle(OmuIOSTema.texto)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if atual == valor {
                    Image(systemName: "checkmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(OmuIOSTema.destaqueEscuro)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .linhaOmu()
        .accessibilityAddTraits(atual == valor ? .isSelected : [])
    }

    private func criarEMover() {
        guard !nomeNovo.isEmpty else { return }
        mover(para: nomeNovo)
    }

    /// Diz para onde foi: com um atalho de pasta ligado, a linha some da tela.
    private func mover(para destino: String?) {
        let antes = atual
        store.pastas.mover(arquivoID, para: destino)
        fechar()
        let agora = store.pastas.pasta(de: arquivoID)
        guard agora != antes else { return }
        store.avisos.mostrar(
            agora.map { "Movida para “\($0)”" } ?? "Fora de qualquer pasta",
            simbolo: agora == nil ? "tray.fill" : "folder.fill", tom: .sucesso,
            acao: .init(titulo: "Desfazer") { [pastas = store.pastas, arquivoID] in
                pastas.mover(arquivoID, para: antes)
            }
        )
    }
}

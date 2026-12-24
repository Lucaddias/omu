import PapagaioCore
import SwiftUI
import UIKit

struct RascunhoDaNotaIOS {
    private(set) var texto = ""
    private(set) var inicio: TimeInterval?

    var textoLimpo: String { texto.trimmingCharacters(in: .whitespacesAndNewlines) }

    init(texto: String = "", inicio: TimeInterval? = nil) {
        self.texto = texto
        self.inicio = inicio
    }

    mutating func digitar(_ novo: String, em tempo: @autoclosure () -> TimeInterval) {
        texto = novo
        if inicio == nil, !novo.isEmpty { inicio = tempo() }
    }
}

struct NotaRapidaIOS: View {
    let titulo: String
    @Binding var rascunho: RascunhoDaNotaIOS
    let tempo: () -> TimeInterval
    let aoSalvar: () -> Void

    @Environment(\.dismiss) private var fechar
    @FocusState private var focado: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: OmuIOSTema.Espaco.medio) {
            HStack {
                Text(titulo)
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Button {
                    fechar()
                } label: {
                    Image(systemName: "xmark")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(OmuIOSTema.textoSecundario)
                        .frame(width: OmuIOSTema.alvoDeToque, height: OmuIOSTema.alvoDeToque)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Fechar nota")
            }

            if let inicio = rascunho.inicio {
                Text("Nota em \(FormatadorDeTempoIOS.relogio(inicio))")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(OmuIOSTema.textoSecundario)
                    .accessibilityLabel("Nota em \(FormatadorDeTempoIOS.falado(inicio))")
            }

            // Campo de uma linha para a tecla ✓ enviar também com teclado físico.
            TextField("O que você quer lembrar?", text: Binding(
                get: { rascunho.texto },
                set: { rascunho.digitar($0, em: tempo()) }
            ))
            .focused($focado)
            .submitLabel(.done)
            .onSubmit(salvar)
            .padding(OmuIOSTema.Espaco.medio)
            .background(OmuIOSTema.superficie, in: RoundedRectangle(cornerRadius: OmuIOSTema.Raio.controle))
            .accessibilityIdentifier("gravacao.textoDaNota")

            Button("Salvar nota", action: salvar)
                .buttonStyle(.omuPrincipal(larguraTotal: true))
                .disabled(rascunho.textoLimpo.isEmpty)
                .accessibilityIdentifier("gravacao.salvarNota")
        }
        .padding(OmuIOSTema.Espaco.pagina)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .foregroundStyle(OmuIOSTema.texto)
        .fundoOmu()
        .linhaOmu()
        .presentationBackground(OmuIOSTema.fundo)
        .presentationDragIndicator(.visible)
        .onAppear { focado = true }
    }

    private func salvar() {
        guard !rascunho.textoLimpo.isEmpty else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        aoSalvar()
    }
}

struct NotasDaGravacaoIOS: View {
    let gravador: GravadorIOS
    let avisos: AvisosIOS

    @Environment(\.dismiss) private var fechar
    @State private var editando: NotaDaConversa?
    @State private var rascunho = RascunhoDaNotaIOS()

    var body: some View {
        NavigationStack {
            List {
                if gravador.notas.isEmpty {
                    Text("As notas e os marcadores aparecem aqui.")
                        .foregroundStyle(OmuIOSTema.textoSecundario)
                        .linhaOmu()
                }
                ForEach(gravador.notas) { nota in
                    linha(nota).linhaOmu()
                }
            }
            .fundoOmu()
            .navigationTitle("Notas da gravação")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fechar") { fechar() }
                }
            }
        }
        .presentationBackground(OmuIOSTema.fundo)
        .sheet(item: $editando) { nota in
            NotaRapidaIOS(titulo: "Editar nota", rascunho: $rascunho, tempo: { nota.start }) {
                guard gravador.emCurso, gravador.estado != .encerrando else { return }
                if nota.texto != rascunho.textoLimpo {
                    gravador.anotar(rascunho.textoLimpo, em: nota.start)
                    gravador.removerNota(nota.id)
                }
                editando = nil
            }
            .presentationDetents([.medium, .large])
            .comAvisos(avisos)
        }
    }

    private func linha(_ nota: NotaDaConversa) -> some View {
        HStack(spacing: OmuIOSTema.Espaco.curto) {
            VStack(alignment: .leading, spacing: OmuIOSTema.Espaco.minimo) {
                Text(nota.tipo == .marcador ? "Marcador" : nota.texto)
                    .foregroundStyle(OmuIOSTema.texto)
                Text(FormatadorDeTempoIOS.relogio(nota.start))
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(OmuIOSTema.textoSecundario)
                    .accessibilityLabel(FormatadorDeTempoIOS.falado(nota.start))
            }
            .accessibilityElement(children: .combine)
            .accessibilityActions {
                if nota.tipo == .nota { Button("Editar nota") { editar(nota) } }
                Button("Apagar nota") { gravador.removerNota(nota.id) }
            }
            Spacer(minLength: 0)
            Menu {
                if nota.tipo == .nota {
                    Button("Editar nota", systemImage: "pencil") { editar(nota) }
                }
                Button(nota.tipo == .marcador ? "Apagar marcador" : "Apagar nota",
                       systemImage: "trash", role: .destructive) { gravador.removerNota(nota.id) }
            } label: {
                Image(systemName: "ellipsis").frame(width: OmuIOSTema.alvoDeToque, height: OmuIOSTema.alvoDeToque)
            }
            .accessibilityLabel(nota.tipo == .marcador ? "Opções do marcador" : "Opções da nota")
        }
    }

    private func editar(_ nota: NotaDaConversa) {
        rascunho = RascunhoDaNotaIOS(texto: nota.texto, inicio: nota.start)
        editando = nota
    }
}

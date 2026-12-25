import PapagaioCore
import SwiftUI

/// Dar nome às vozes. Uma frase de cada uma, com o play, porque "Falante 2"
/// sozinho não lembra ninguém.
struct QuemEQuemIOS: View {
    let modelo: ModeloDoDetalhe

    @Environment(\.dismiss) private var fechar
    @State private var nomes: [String: String] = [:]
    @FocusState private var campo: String?

    private var vozes: [VozDaConversa] { modelo.transcricao.vozes.filter(\.renomeavel) }

    /// Os nomes que o resumo encontrou: quase sempre é gente da conversa.
    private var sugestoes: [String] {
        // Só nomes: "eu" e "interlocutor" são canais, não sugestões de nome.
        let citados = (modelo.conversa?.resumo?.proximosPassos ?? []).compactMap(ResponsavelIOS.pessoa)
        let usados = Set(nomes.values.map { $0.lowercased() })
        return citados.reduce(into: [String]()) { lista, nome in
            let limpo = nome.trimmingCharacters(in: .whitespacesAndNewlines)
            if !limpo.isEmpty, !lista.contains(limpo), !usados.contains(limpo.lowercased()) { lista.append(limpo) }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(vozes) { voz in linha(voz) }
                } footer: {
                    Text("O nome vale para esta conversa: na transcrição, nas citações e no que você compartilhar.")
                        .foregroundStyle(OmuIOSTema.textoSecundario)
                }
                .linhaOmu()
            }
            .fundoOmu()
            .navigationTitle("Quem é quem?")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar", role: .cancel) { fechar() } }
                ToolbarItem(placement: .confirmationAction) { Button("Salvar", action: salvar).fontWeight(.semibold) }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(OmuIOSTema.fundo)
        .comAvisos(modelo.store.avisos)
        .tint(OmuIOSTema.destaqueEscuro)
        .onAppear { nomes = modelo.vozes.nomes }
        .onDisappear { modelo.escuta.pausar() }
    }

    private func linha(_ voz: VozDaConversa) -> some View {
        let amostra = modelo.transcricao.amostra(de: voz)
        return VStack(alignment: .leading, spacing: OmuIOSTema.Espaco.minimo) {
            HStack(spacing: OmuIOSTema.Espaco.medio) {
                Circle().fill(voz.cor).frame(width: 10, height: 10).accessibilityHidden(true)
                TextField(
                    voz.padrao, text: Binding { nomes[voz.id] ?? "" } set: { nomes[voz.id] = $0 },
                    prompt: Text(voz.padrao).foregroundStyle(OmuIOSTema.textoSecundario)
                )
                    .font(.body.weight(.medium))
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .submitLabel(.next)
                    .focused($campo, equals: voz.id)
                    .onSubmit { campo = seguinte(de: voz) }
                    .frame(minHeight: OmuIOSTema.alvoDeToque)
                    .accessibilityLabel("Nome de \(voz.padrao)")
                if let amostra, modelo.escuta.audio == .pronto {
                    InstanteDoAudio(modelo: modelo, instante: amostra.inicio)
                }
            }
            if let amostra {
                Text("“\(amostra.texto)”")
                    .font(.subheadline)
                    .foregroundStyle(OmuIOSTema.textoSecundario)
                    .lineLimit(2)
                    .padding(.leading, 22)
            }
            if campo == voz.id, !sugestoes.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: OmuIOSTema.Espaco.curto) {
                        ForEach(sugestoes, id: \.self) { nome in
                            Button(nome) {
                                nomes[voz.id] = nome
                                campo = seguinte(de: voz)
                            }
                            .buttonStyle(.omuSecundario)
                        }
                    }
                }
                .scrollIndicators(.hidden)
                .padding(.leading, 22)
            }
        }
        .padding(.vertical, OmuIOSTema.Espaco.minimo)
    }

    private func seguinte(de voz: VozDaConversa) -> String? {
        guard let indice = vozes.firstIndex(of: voz), indice + 1 < vozes.count else { return nil }
        return vozes[indice + 1].id
    }

    private func salvar() {
        for voz in vozes { modelo.vozes.renomear(voz.id, para: nomes[voz.id] ?? "") }
        fechar()
    }
}

extension TranscricaoIOS {
    /// A primeira fala com corpo o bastante para reconhecer a voz.
    func amostra(de voz: VozDaConversa) -> FalaIOS? {
        let dela = falas.lazy.filter { $0.voz == voz }
        return dela.first { $0.palavras.count >= 8 } ?? dela.first
    }
}

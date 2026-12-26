import PapagaioCore
import SwiftUI

/// Dar nome às vozes. Uma frase de cada uma, com o play, porque "Falante 2"
/// sozinho não lembra ninguém.
struct QuemEQuem: View {
    let modelo: ModeloDoDetalhe

    @Environment(\.dismiss) private var fechar
    @State private var nomes: [String: String] = [:]
    @FocusState private var campo: String?

    private var vozes: [VozDaConversa] { modelo.transcricao.vozes.filter(\.renomeavel) }

    private var sugestoes: [String] {
        Self.sugestoes(
            daFicha: modelo.loja.participantesDaFicha(modelo.id),
            doResumo: (modelo.conversa?.resumo?.proximosPassos ?? []).compactMap(\.responsavel),
            nomes: nomes
        )
    }

    static func sugestoes(daFicha participantes: [String], doResumo citados: [String], nomes: [String: String]) -> [String] {
        var daFicha = Set<String>()
        let usados = Set(nomes.values.map { $0.lowercased() })
        return (participantes + citados).enumerated().reduce(into: [String]()) { lista, par in
            let limpo = par.element.trimmingCharacters(in: .whitespacesAndNewlines)
            let chave = limpo.lowercased()
            guard !limpo.isEmpty, !usados.contains(chave), !daFicha.contains(chave), !lista.contains(limpo) else { return }
            if par.offset < participantes.count { daFicha.insert(chave) }
            lista.append(limpo)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(vozes) { voz in linha(voz) }
                } footer: {
                    Text("O nome vale para esta conversa: na transcrição, nas citações e no que você compartilhar.")
                        .foregroundStyle(OmuTema.textoSecundario)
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
        .presentationBackground(OmuTema.fundo)
        #if os(iOS)
        .comAvisos(da: modelo.loja)
        #endif
        .tint(OmuTema.destaqueEscuro)
        .onAppear { nomes = modelo.vozes.nomes }
        .onDisappear { modelo.escuta.pausar() }
    }

    private func linha(_ voz: VozDaConversa) -> some View {
        let amostra = modelo.transcricao.amostra(de: voz)
        return VStack(alignment: .leading, spacing: OmuTema.Espaco.minimo) {
            HStack(spacing: OmuTema.Espaco.medio) {
                Circle().fill(voz.cor).frame(width: 10, height: 10).accessibilityHidden(true)
                TextField(
                    voz.padrao, text: Binding { nomes[voz.id] ?? "" } set: { nomes[voz.id] = $0 },
                    prompt: Text(voz.padrao).foregroundStyle(OmuTema.textoSecundario)
                )
                    .font(OmuTema.Tipo.leitura.weight(.medium))
                    .campoDeNome()
                    .focused($campo, equals: voz.id)
                    .onSubmit { campo = seguinte(de: voz) }
                    .frame(minHeight: OmuTema.alvoDeToque)
                    .accessibilityLabel("Nome de \(voz.padrao)")
                if let amostra, modelo.escuta.audio == .pronto {
                    InstanteDoAudio(modelo: modelo, instante: amostra.inicio)
                }
            }
            if let amostra {
                Text("“\(amostra.texto)”")
                    .font(OmuTema.Tipo.apoio)
                    .foregroundStyle(OmuTema.textoSecundario)
                    .lineLimit(2)
                    .padding(.leading, 22)
            }
            if campo == voz.id, !sugestoes.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: OmuTema.Espaco.curto) {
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
        .padding(.vertical, OmuTema.Espaco.minimo)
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

extension TranscricaoParaLer {
    /// A primeira fala com corpo o bastante para reconhecer a voz.
    func amostra(de voz: VozDaConversa) -> FalaParaLer? {
        let dela = falas.lazy.filter { $0.voz == voz }
        return dela.first { $0.palavras.count >= 8 } ?? dela.first
    }
}

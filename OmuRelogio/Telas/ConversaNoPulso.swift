import SwiftUI

/// O que voltou do iPhone, ou em que pé está.
struct ConversaNoPulso: View {
    let store: RelogioStore
    let id: UUID
    @Environment(\.dynamicTypeSize) private var tamanhoDoTexto
    @Environment(\.dismiss) private var voltar
    @State private var apagando: ArquivoDoRelogio?

    var body: some View {
        Group {
            if let arquivo = store.recentes.first(where: { $0.id == id }) {
                ScrollView { conteudo(arquivo).padding(.horizontal, 4).padding(.bottom, 12) }
            } else {
                Text("Esta conversa saiu do relógio.").font(.footnote).foregroundStyle(OmuTema.textoSecundario)
            }
        }
        .confirmacaoDeApagar($apagando) { store.apagar($0.id); voltar() }
    }

    private func conteudo(_ arquivo: ArquivoDoRelogio) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(arquivo.titulo).font(.headline).foregroundStyle(OmuTema.texto).accessibilityAddTraits(.isHeader)
                Text(arquivo.quando).font(.footnote).foregroundStyle(OmuTema.textoSecundario)
            }
            if let explicacao = store.situacao(de: arquivo).explicacao { espera(arquivo, explicacao) }
            if let resumo = arquivo.conversa?.resumo {
                Text(resumo).font(.body).foregroundStyle(OmuTema.texto)
                Rectangle().fill(OmuTema.borda).frame(height: 1).accessibilityHidden(true)
            }
            falas(arquivo)
            Button("Apagar do relógio", role: .destructive) {
                if arquivo.confirmadaNoIPhone { store.apagar(id); voltar() } else { apagando = arquivo }
            }
            .buttonStyle(.plain)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(OmuTema.perigo)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, tamanhoDoTexto.isAccessibilitySize ? 4 : 0)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(.rect)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func espera(_ arquivo: ArquivoDoRelogio, _ explicacao: String) -> some View {
        let situacao = store.situacao(de: arquivo)
        return VStack(alignment: .leading, spacing: 6) {
            Label(situacao.curta(aSalvo: arquivo.confirmadaNoIPhone) ?? "", systemImage: situacao.simbolo)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(situacao.falhou ? OmuTema.perigo : OmuTema.destaqueEscuro)
                .labelStyle(.colado)
            Text(explicacao).font(.footnote).foregroundStyle(OmuTema.textoSecundario)
            if situacao.falhou, !arquivo.confirmadaNoIPhone {
                Button("Mandar de novo") { store.tentarDeNovo(id) }
                    .font(.footnote.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(OmuTema.superficie, in: .rect(cornerRadius: 14, style: .continuous))
    }

    @ViewBuilder
    private func falas(_ arquivo: ArquivoDoRelogio) -> some View {
        if let conversa = arquivo.conversa {
            if conversa.falas.isEmpty {
                Text("Ninguém falou nesta gravação.").font(.footnote).foregroundStyle(OmuTema.textoSecundario)
            }
            LazyVStack(alignment: .leading, spacing: 10) {
                ForEach(Array(conversa.falas.enumerated()), id: \.offset) { indice, fala in
                    VStack(alignment: .leading, spacing: 1) {
                        if let voz = fala.voz, indice == 0 || conversa.falas[indice - 1].voz != voz {
                            Text(voz)
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(OmuTema.vozes[(fala.ordemDaVoz ?? 0) % OmuTema.vozes.count])
                        }
                        Text(fala.texto).font(.body).foregroundStyle(OmuTema.texto)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

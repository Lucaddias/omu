import PapagaioCore
import SwiftUI

private enum AbaDetalheIOS: String, CaseIterable, Identifiable {
    case resumo = "Resumo"
    case transcricao = "Transcrição"
    case notas = "Notas"

    var id: String { rawValue }
}

struct DetalheDaConversaIOSView: View {
    @Bindable var store: OmuIOSStore
    let arquivoID: ArquivoID

    @State private var leitura = LeituraEmVozAlta()
    @State private var abaSelecionada: AbaDetalheIOS = .resumo
    @State private var arquivoCompleto: Arquivo?
    @State private var reprodutor: ReprodutorDeArquivo?
    @State private var textoDasNotas = ""
    @State private var notasCarregadas = false
    @State private var notasAlteradas = false
    @State private var salvandoNotas = false
    @State private var tempoArrastado: TimeInterval?

    private var arquivoAtual: Arquivo? {
        if let daLista = store.arquivos.first(where: { $0.id == arquivoID }) {
            if let completo = arquivoCompleto,
               completo.trechos.count == daLista.trechos.count,
               completo.resumo == daLista.resumo,
               completo.notas == daLista.notas {
                return completo
            }
            return daLista
        }
        return arquivoCompleto
    }

    var body: some View {
        Group {
            if let arquivo = arquivoAtual {
                conteudoPrincipal(arquivo)
            } else {
                ProgressView("Carregando conversa…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(OmuIOSTema.fundo.ignoresSafeArea())
            }
        }
        .navigationTitle(arquivoAtual.map { store.tituloExibido(de: $0) } ?? "Conversa")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let arquivo = arquivoAtual, !arquivo.trechos.isEmpty {
                Button(leitura.lendo ? "Parar leitura" : "Ler transcrição", systemImage: leitura.lendo ? "stop.fill" : "speaker.wave.2") {
                    if leitura.lendo {
                        leitura.parar()
                    } else {
                        reprodutor?.pausar()
                        leitura.ler(arquivo.trechos)
                    }
                }
            }
        }
        .task(id: arquivoID) {
            await carregarEPromoverPlayer()
        }
        .onChange(of: store.arquivos) { _, _ in
            if let atualizado = store.arquivos.first(where: { $0.id == arquivoID }) {
                reprodutor?.trechos = atualizado.trechos
                if arquivoCompleto?.trechos.count != atualizado.trechos.count
                    || arquivoCompleto?.resumo != atualizado.resumo {
                    Task {
                        if let completo = await store.carregarCompleto(id: arquivoID) {
                            arquivoCompleto = completo
                            reprodutor?.trechos = completo.trechos
                        }
                    }
                }
            }
        }
        .onChange(of: reprodutor?.tocando) { _, tocando in
            if tocando == true { leitura.parar() }
        }
        .onDisappear {
            leitura.parar()
            reprodutor?.encerrar()
            reprodutor = nil
            if notasAlteradas {
                let texto = textoDasNotas
                Task { await salvarNotas(texto: texto) }
            }
        }
    }

    // MARK: - Layout principal

    private func conteudoPrincipal(_ arquivo: Arquivo) -> some View {
        VStack(spacing: 0) {
            if let reprodutor {
                barraDePlayer(reprodutor)
                    .padding(.horizontal, OmuIOSTema.Espaco.largo)
                    .padding(.top, OmuIOSTema.Espaco.curto)
                    .padding(.bottom, OmuIOSTema.Espaco.medio)
            } else if store.baixandoAudioDoICloud.contains(arquivo.id) {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Baixando o áudio do iCloud…")
                        .font(.footnote)
                        .foregroundStyle(OmuIOSTema.textoSecundario)
                }
                .accessibilityElement(children: .combine)
                .padding(.top, OmuIOSTema.Espaco.curto)
                .padding(.bottom, OmuIOSTema.Espaco.medio)
            }

            Picker("Seção", selection: $abaSelecionada) {
                ForEach(AbaDetalheIOS.allCases) { aba in
                    Text(aba.rawValue).tag(aba)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, OmuIOSTema.Espaco.largo)
            .padding(.bottom, OmuIOSTema.Espaco.medio)

            Divider()
                .overlay(OmuIOSTema.borda.opacity(0.6))

            Group {
                switch abaSelecionada {
                case .resumo:
                    abaResumo(arquivo)
                case .transcricao:
                    abaTranscricao(arquivo)
                case .notas:
                    abaNotas(arquivo)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(OmuIOSTema.fundo.ignoresSafeArea())
    }

    // MARK: - Player compacto

    private func barraDePlayer(_ reprodutor: ReprodutorDeArquivo) -> some View {
        let duracao = max(reprodutor.duracao, 0.01)
        let tempoAtual = tempoArrastado ?? reprodutor.tempo

        return VStack(spacing: 8) {
            HStack(spacing: 12) {
                Button {
                    reprodutor.alternar()
                } label: {
                    Image(systemName: reprodutor.tocando ? "pause.fill" : "play.fill")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(OmuIOSTema.textoSobrePrimario)
                        .frame(width: 42, height: 42)
                        .background(OmuIOSTema.preenchimentoPrimario, in: Circle())
                }
                .buttonStyle(.plain)

                VStack(spacing: 4) {
                    Slider(
                        value: Binding(
                            get: { min(max(0, tempoAtual), duracao) },
                            set: { tempoArrastado = $0 }
                        ),
                        in: 0...duracao
                    ) { editando in
                        if !editando, let alvo = tempoArrastado {
                            tempoArrastado = nil
                            Task { await reprodutor.saltar(paraSegundo: alvo) }
                        }
                    }
                    .tint(OmuIOSTema.destaqueEscuro)

                    HStack {
                        Text(FormatadorDeTempoIOS.duracao(tempoAtual))
                        Spacer()
                        Text(FormatadorDeTempoIOS.duracao(reprodutor.duracao))
                    }
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(OmuIOSTema.textoSecundario)
                }

                Button {
                    alternarVelocidade(reprodutor)
                } label: {
                    Text(rotuloVelocidade(reprodutor.velocidade))
                        .font(.caption.weight(.bold).monospacedDigit())
                        .foregroundStyle(OmuIOSTema.destaqueEscuro)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(OmuIOSTema.destaqueSuave, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(OmuIOSTema.Espaco.medio)
        .cartaoOmu(raio: 14)
    }

    private func alternarVelocidade(_ reprodutor: ReprodutorDeArquivo) {
        let passos: [Float] = [1.0, 1.25, 1.5, 2.0]
        if let indice = passos.firstIndex(where: { abs($0 - reprodutor.velocidade) < 0.05 }) {
            let proximo = passos[(indice + 1) % passos.count]
            reprodutor.definirVelocidade(proximo)
        } else {
            reprodutor.definirVelocidade(1.0)
        }
    }

    private func rotuloVelocidade(_ valor: Float) -> String {
        if abs(valor - 1.25) < 0.01 { return "1.25×" }
        if abs(valor - 1.5) < 0.01 { return "1.5×" }
        if abs(valor - 2.0) < 0.01 { return "2×" }
        return "1×"
    }

    // MARK: - Aba Resumo

    private func abaResumo(_ arquivo: Arquivo) -> some View {
        let status = store.estadoVisual(de: arquivo)
        let fase = store.estadosDeProcessamento[arquivo.id.rawValue]

        return ScrollView {
            VStack(alignment: .leading, spacing: OmuIOSTema.Espaco.largo) {
                HStack {
                    SeloDeStatusIOS(texto: status.texto, simbolo: status.simbolo, estilo: status.estilo)
                    Spacer()
                    if let engine = arquivo.engineResumo {
                        Text(engine)
                            .font(.caption2.monospaced())
                            .foregroundStyle(OmuIOSTema.textoSecundario)
                    }
                }

                if let resumo = arquivo.resumo {
                    // Visão geral
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Visão geral", systemImage: "doc.text")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(OmuIOSTema.destaqueEscuro)
                        Text(resumo.visaoGeral)
                            .font(.body)
                            .foregroundStyle(OmuIOSTema.texto)
                            .textSelection(.enabled)
                    }
                    .padding(OmuIOSTema.Espaco.largo)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .cartaoOmu()

                    // Temas
                    if !resumo.temas.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Label("Temas discutidos", systemImage: "list.bullet.rectangle")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(OmuIOSTema.destaqueEscuro)

                            ForEach(Array(resumo.temas.enumerated()), id: \.offset) { _, tema in
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(tema.titulo)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(OmuIOSTema.texto)
                                    Text(tema.detalhe)
                                        .font(.subheadline)
                                        .foregroundStyle(OmuIOSTema.textoSecundario)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(12)
                                .background(OmuIOSTema.superficieSuave, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                        }
                        .padding(OmuIOSTema.Espaco.largo)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .cartaoOmu()
                    }

                    // Citações
                    if !resumo.citacoes.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Label("Citações marcantes", systemImage: "quote.opening")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(OmuIOSTema.destaqueEscuro)

                            ForEach(Array(resumo.citacoes.enumerated()), id: \.offset) { _, citacao in
                                VStack(alignment: .leading, spacing: 6) {
                                    Text("“\(citacao.texto)”")
                                        .font(.subheadline.italic())
                                        .foregroundStyle(OmuIOSTema.texto)

                                    HStack(spacing: 8) {
                                        if let speaker = citacao.speaker, !speaker.isEmpty {
                                            Text(rotuloFalante(canal: speaker, acustico: nil))
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(OmuIOSTema.textoSecundario)
                                        }
                                        Spacer()
                                        if let inicio = citacao.start, let reprodutor {
                                            Button {
                                                Task {
                                                    await reprodutor.saltar(paraSegundo: inicio)
                                                    reprodutor.tocar()
                                                }
                                            } label: {
                                                Label(FormatadorDeTempoIOS.duracao(inicio), systemImage: "play.fill")
                                                    .font(.caption2.weight(.semibold).monospacedDigit())
                                                    .foregroundStyle(OmuIOSTema.destaqueEscuro)
                                                    .padding(.horizontal, 8)
                                                    .padding(.vertical, 4)
                                                    .background(OmuIOSTema.destaqueSuave, in: Capsule())
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(OmuIOSTema.superficieSuave, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                        }
                        .padding(OmuIOSTema.Espaco.largo)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .cartaoOmu()
                    }

                    // Próximos passos
                    if !resumo.proximosPassos.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Label("Próximos passos", systemImage: "checkmark.circle")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(OmuIOSTema.destaqueEscuro)

                            ForEach(Array(resumo.proximosPassos.enumerated()), id: \.offset) { _, passo in
                                HStack(alignment: .top, spacing: 10) {
                                    Image(systemName: "arrow.right.circle.fill")
                                        .foregroundStyle(OmuIOSTema.destaqueEscuro)
                                        .padding(.top, 2)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(passo.descricao)
                                            .font(.subheadline)
                                            .foregroundStyle(OmuIOSTema.texto)
                                        if let responsavel = passo.responsavel, !responsavel.isEmpty {
                                            Text("Responsável: \(responsavel)")
                                                .font(.caption.weight(.medium))
                                                .foregroundStyle(OmuIOSTema.textoSecundario)
                                        }
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        .padding(OmuIOSTema.Espaco.largo)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .cartaoOmu()
                    }
                } else {
                    cartaoSemResumo(arquivo: arquivo, fase: fase, detalhe: status.detalhe)
                }
            }
            .padding(OmuIOSTema.Espaco.largo)
        }
    }

    private func cartaoSemResumo(
        arquivo: Arquivo,
        fase: FaseDeProcessamentoIOS?,
        detalhe: String?
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                if fase?.estaAtiva == true {
                    ProgressView()
                        .tint(OmuIOSTema.destaqueEscuro)
                } else {
                    Image(systemName: "apple.intelligence")
                        .font(.title3)
                        .foregroundStyle(OmuIOSTema.destaqueEscuro)
                }

                Text(
                    fase?.estaAtiva == true
                        ? (fase?.rotuloCurto ?? "Processando…")
                        : "Resumo na nuvem privada"
                )
                .font(.headline)
                .foregroundStyle(OmuIOSTema.texto)
            }

            Text(
                detalhe
                    ?? (arquivo.trechos.isEmpty
                        ? "Esta conversa ainda não foi transcrita. Após transcrever, você poderá pedir um resumo na nuvem privada."
                        : store.disponibilidadeNuvem.mensagem)
            )
            .font(.subheadline)
            .foregroundStyle(OmuIOSTema.textoSecundario)

            if !arquivo.trechos.isEmpty {
                Text("A transcrição local foi salva normalmente e já está disponível na aba Transcrição.")
                    .font(.caption)
                    .foregroundStyle(OmuIOSTema.sucesso)

                Button {
                    store.tentarResumirNovamente(arquivo)
                } label: {
                    Label("Resumir agora", systemImage: "sparkles")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(OmuIOSTema.textoSobrePrimario)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(OmuIOSTema.preenchimentoPrimario, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(fase?.estaAtiva == true)
            } else {
                Button {
                    store.iniciarProcessamento(arquivo)
                } label: {
                    Label("Transcrever agora", systemImage: "waveform")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(OmuIOSTema.textoSobrePrimario)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(OmuIOSTema.preenchimentoPrimario, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(fase?.estaAtiva == true)
            }
        }
        .padding(OmuIOSTema.Espaco.largo)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cartaoOmu()
    }

    // MARK: - Aba Transcrição

    private func abaTranscricao(_ arquivo: Arquivo) -> some View {
        let fase = store.estadosDeProcessamento[arquivo.id.rawValue]

        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                if arquivo.trechos.isEmpty {
                    VStack(spacing: 12) {
                        if fase?.estaAtiva == true {
                            ProgressView()
                                .tint(OmuIOSTema.destaqueEscuro)
                            Text(fase?.rotuloCurto ?? "Transcrevendo…")
                                .font(.headline)
                                .foregroundStyle(OmuIOSTema.texto)
                        } else {
                            Image(systemName: "waveform")
                                .font(.largeTitle)
                                .foregroundStyle(OmuIOSTema.destaqueEscuro)
                            Text("Sem trechos transcritos ainda")
                                .font(.headline)
                                .foregroundStyle(OmuIOSTema.texto)
                            Button {
                                store.iniciarProcessamento(arquivo)
                            } label: {
                                Label("Transcrever agora", systemImage: "waveform")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(OmuIOSTema.textoSobrePrimario)
                                    .padding(.horizontal, 18)
                                    .padding(.vertical, 10)
                                    .background(OmuIOSTema.preenchimentoPrimario, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(OmuIOSTema.Espaco.secao)
                    .frame(maxWidth: .infinity)
                    .cartaoOmu()
                } else {
                    ForEach(Array(arquivo.trechos.enumerated()), id: \.element.id) { indice, trecho in
                        let ativo = reprodutor?.indiceAtivo == indice
                        cartaoDoTrecho(trecho, ativo: ativo)
                    }
                }
            }
            .padding(OmuIOSTema.Espaco.largo)
        }
    }

    private func cartaoDoTrecho(_ trecho: Trecho, ativo: Bool) -> some View {
        let rotulo = rotuloFalante(
            canal: trecho.speaker,
            acustico: trecho.falanteAcusticoDominante
        )

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(rotulo)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(corDoFalante(canal: trecho.speaker))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(corDoFalante(canal: trecho.speaker).opacity(0.14), in: Capsule())

                Spacer()

                Button {
                    guard let reprodutor else { return }
                    Task { await reprodutor.tocar(aPartirDe: trecho) }
                } label: {
                    Label(FormatadorDeTempoIOS.duracao(trecho.start), systemImage: "play.fill")
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(OmuIOSTema.destaqueEscuro)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(OmuIOSTema.destaqueSuave, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(reprodutor == nil)
            }

            Text(trecho.texto)
                .font(.body)
                .foregroundStyle(OmuIOSTema.texto)
                .textSelection(.enabled)
        }
        .padding(OmuIOSTema.Espaco.medio)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            ativo ? OmuIOSTema.destaqueSuave.opacity(0.55) : OmuIOSTema.superficie,
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(ativo ? OmuIOSTema.destaque : OmuIOSTema.borda, lineWidth: ativo ? 1.5 : 1)
        }
    }

    private func rotuloFalante(canal: String?, acustico: String?) -> String {
        let base: String? = switch canal {
        case Speaker.eu: "Você"
        case Speaker.interlocutor: "Interlocutor"
        default: nil
        }

        if let base, let acustico, !acustico.isEmpty {
            return "\(base) · \(formatarAcustico(acustico))"
        }
        if let base { return base }
        if let acustico, !acustico.isEmpty {
            return formatarAcustico(acustico)
        }
        return "Fala"
    }

    private func formatarAcustico(_ bruto: String) -> String {
        let limpo = bruto
            .replacingOccurrences(of: "\(Speaker.eu)-", with: "")
            .replacingOccurrences(of: "\(Speaker.interlocutor)-", with: "")
        return "Falante \(limpo)"
    }

    private func corDoFalante(canal: String?) -> Color {
        switch canal {
        case Speaker.eu: OmuIOSTema.destaqueEscuro
        case Speaker.interlocutor: OmuIOSTema.sucesso
        default: OmuIOSTema.textoSecundario
        }
    }

    // MARK: - Aba Notas

    private func abaNotas(_ arquivo: Arquivo) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Notas da conversa")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(OmuIOSTema.textoSecundario)
                Spacer()
                if salvandoNotas {
                    ProgressView()
                        .controlSize(.small)
                } else if notasAlteradas {
                    Button("Salvar") {
                        let texto = textoDasNotas
                        Task { await salvarNotas(texto: texto) }
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(OmuIOSTema.destaqueEscuro)
                } else {
                    Label("Salvo", systemImage: "checkmark.circle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(OmuIOSTema.sucesso)
                }
            }

            TextEditor(text: $textoDasNotas)
                .font(.body)
                .scrollContentBackground(.hidden)
                .padding(12)
                .background(
                    OmuIOSTema.superficie,
                    in: RoundedRectangle(cornerRadius: OmuIOSTema.raioDeCard, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: OmuIOSTema.raioDeCard, style: .continuous)
                        .stroke(OmuIOSTema.borda, lineWidth: 1)
                }
                .onChange(of: textoDasNotas) { _, _ in
                    if notasCarregadas {
                        notasAlteradas = true
                    }
                }
                .task(id: textoDasNotas) {
                    guard notasCarregadas, notasAlteradas else { return }
                    try? await Task.sleep(for: .milliseconds(900))
                    guard !Task.isCancelled else { return }
                    await salvarNotas(texto: textoDasNotas)
                }
        }
        .padding(OmuIOSTema.Espaco.largo)
        .onAppear {
            if !notasCarregadas {
                textoDasNotas = arquivo.notas.map(\.texto).joined(separator: "\n\n")
                notasCarregadas = true
                notasAlteradas = false
            }
        }
    }

    // MARK: - Carregamento e persistência

    private func carregarEPromoverPlayer() async {
        let carregado = await store.carregarCompleto(id: arquivoID)
            ?? store.arquivos.first { $0.id == arquivoID }
        guard let arquivo = carregado else { return }
        arquivoCompleto = arquivo

        if !notasCarregadas {
            textoDasNotas = arquivo.notas.map(\.texto).joined(separator: "\n\n")
            notasCarregadas = true
            notasAlteradas = false
        }

        // Conversa gravada em outro aparelho: o áudio vem do iCloud agora.
        if reprodutor == nil, !arquivo.semAudio, store.urlDeAudio(de: arquivo) == nil {
            await store.baixarAudioDoICloudSeNecessario(arquivo)
        }
        if reprodutor == nil, let url = store.urlDeAudio(de: arquivo) {
            let secundario = store.urlDeAudioSecundario(de: arquivo)
            let novo = ReprodutorDeArquivo(
                audio: url,
                trechos: arquivo.trechos,
                secundario: secundario
            )
            await novo.preparar()
            reprodutor = novo
        } else {
            reprodutor?.trechos = arquivo.trechos
        }
    }

    private func salvarNotas(texto: String) async {
        salvandoNotas = true
        defer { salvandoNotas = false }

        let limpo = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        let novasNotas: [NotaDaConversa]
        if limpo.isEmpty {
            novasNotas = []
        } else if let existente = arquivoAtual?.notas.first {
            var atualizada = existente
            atualizada.texto = texto
            novasNotas = [atualizada]
        } else {
            novasNotas = [NotaDaConversa(texto: texto, start: 0)]
        }

        await store.atualizarNotas(de: arquivoID, notas: novasNotas)
        notasAlteradas = false
    }
}

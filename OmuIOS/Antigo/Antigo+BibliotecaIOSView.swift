import PapagaioCore
import SwiftUI
import UniformTypeIdentifiers

extension Antigo {
struct BibliotecaIOSView: View {
    @Bindable var store: OmuIOSStore
    let irParaGravacao: () -> Void

    @State private var busca = ""
    @State private var mostrandoImportador = false

    private var arquivosFiltrados: [Arquivo] {
        let termo = busca.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !termo.isEmpty else { return store.arquivos }
        return store.arquivos.filter { arquivo in
            if store.tituloExibido(de: arquivo).localizedStandardContains(termo) {
                return true
            }
            if let visao = arquivo.resumo?.visaoGeral, visao.localizedStandardContains(termo) {
                return true
            }
            if arquivo.trechos.contains(where: { $0.texto.localizedStandardContains(termo) }) {
                return true
            }
            if arquivo.notas.contains(where: { $0.texto.localizedStandardContains(termo) }) {
                return true
            }
            return false
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    cartaoDeStatusDoMotor
                        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }

                if let erro = store.erroGeral {
                    Section {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(OmuIOSTema.perigo)
                            Text(erro)
                                .font(.footnote)
                                .foregroundStyle(OmuIOSTema.texto)
                            Spacer()
                            Button {
                                store.erroGeral = nil
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(OmuIOSTema.textoSecundario)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(12)
                        .cartaoAntigo(raio: 12, borda: OmuIOSTema.perigo.opacity(0.4))
                        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                    }
                }

                if arquivosFiltrados.isEmpty {
                    Section {
                        estadoVazio
                            .listRowInsets(EdgeInsets(top: 20, leading: 16, bottom: 20, trailing: 16))
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }
                } else {
                    Section("Conversas") {
                        ForEach(arquivosFiltrados) { arquivo in
                            NavigationLink(value: arquivo.id) {
                                cartaoDaConversa(arquivo)
                            }
                            .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button(role: .destructive) {
                                    Task { await store.apagar(arquivo) }
                                } label: {
                                    Label("Apagar", systemImage: "trash")
                                }
                            }
                        }
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(OmuIOSTema.fundo.ignoresSafeArea())
            .navigationTitle("Ōmu")
            .searchable(
                text: $busca,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: "Buscar conversas, trechos ou resumos"
            )
            .refreshable {
                store.atualizarEstadoDoModelo()
                await store.carregar()
            }
            .navigationDestination(for: ArquivoID.self) { id in
                DetalheDaConversaIOSView(store: store, arquivoID: id)
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            mostrandoImportador = true
                        } label: {
                            Label("Importar áudio", systemImage: "square.and.arrow.down")
                        }

                        Button {
                            Task { await store.importarAudioDeExemplo() }
                        } label: {
                            Label("Testar áudio de exemplo", systemImage: "waveform.badge.magnifyingglass")
                        }

                        Divider()

                        Button {
                            irParaGravacao()
                        } label: {
                            Label("Nova gravação", systemImage: "mic.fill")
                        }
                    } label: {
                        Label("Adicionar", systemImage: "plus.circle.fill")
                            .font(.title3)
                            .foregroundStyle(OmuIOSTema.destaqueEscuro)
                    }
                }
            }
            .fileImporter(
                isPresented: $mostrandoImportador,
                allowedContentTypes: [.audio],
                allowsMultipleSelection: false
            ) { resultado in
                switch resultado {
                case let .success(urls):
                    guard let url = urls.first else { return }
                    Task { await store.importarAudio(de: url) }
                case let .failure(erro):
                    store.erroGeral = "Não foi possível abrir o arquivo: \(erro.localizedDescription)"
                }
            }
        }
    }

    // MARK: - Banner Whisper + Private Cloud Compute

    private var cartaoDeStatusDoMotor: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 8) {
                Image(systemName: "waveform.circle.fill")
                    .font(.title3)
                    .foregroundStyle(OmuIOSTema.destaqueEscuro)

                VStack(alignment: .leading, spacing: 2) {
                    Text(store.motor == .apple ? "Apple" : "Whisper \(store.modelo.nome)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(OmuIOSTema.texto)
                    Text(store.motor == .apple ? "Reconhecimento local do sistema" : "Transcrição local (\(store.tamanhoWhisperTexto))")
                        .font(.caption)
                        .foregroundStyle(OmuIOSTema.textoSecundario)
                }

                Spacer()

                if store.motor == .apple {
                    Text("No dispositivo").font(.caption)
                } else if store.whisperBaixado {
                    SeloDeStatusIOS(texto: "Pronto", simbolo: "checkmark.circle.fill", estilo: .sucesso)
                } else if store.baixandoModelo {
                    let pct = Int((store.progressoDownload * 100).rounded())
                    SeloDeStatusIOS(texto: "\(pct)%", simbolo: "arrow.down.circle", estilo: .destaque)
                } else {
                    SeloDeStatusIOS(texto: "Não baixado", simbolo: "arrow.down.circle", estilo: .aviso)
                }
            }

            if store.baixandoModelo {
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView(value: store.progressoDownload)
                        .tint(OmuIOSTema.destaqueEscuro)

                    HStack {
                        Text(ByteCountFormatter.string(fromByteCount: store.bytesBaixados, countStyle: .file)
                             + " de "
                             + ByteCountFormatter.string(fromByteCount: store.bytesTotais, countStyle: .file))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(OmuIOSTema.textoSecundario)
                        Spacer()
                        Button("Cancelar", role: .destructive) {
                            store.cancelarDownload()
                        }
                        .font(.caption.weight(.semibold))
                    }
                }
            } else if store.motor == .whisper && !store.whisperBaixado {
                Button {
                    store.baixarWhisper()
                } label: {
                    Label("Baixar Whisper (\(store.tamanhoWhisperTexto))", systemImage: "arrow.down.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .foregroundStyle(OmuIOSTema.textoSobrePrimario)
                        .background(OmuIOSTema.preenchimentoPrimario, in: Capsule())
                }
                .buttonStyle(.plain)
            }

            if let erroDownload = store.erroDownload {
                Text(erroDownload)
                    .font(.caption)
                    .foregroundStyle(OmuIOSTema.perigo)
            }

            Divider()
                .overlay(OmuIOSTema.borda.opacity(0.6))

            HStack(spacing: 8) {
                Image(systemName: "apple.intelligence")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(
                        store.disponibilidadeNuvem == .disponivel
                            ? OmuIOSTema.sucesso
                            : OmuIOSTema.textoSecundario
                    )
                Text("Apple Private Cloud Compute")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(OmuIOSTema.texto)
                Spacer()
                SeloDeStatusIOS(
                    texto: store.disponibilidadeNuvem == .disponivel ? "Disponível" : "Indisponível",
                    simbolo: store.disponibilidadeNuvem == .disponivel ? "icloud.fill" : "icloud.slash",
                    estilo: store.disponibilidadeNuvem == .disponivel ? .sucesso : .neutro
                )
            }

            HStack(spacing: 8) {
                Button {
                    Task { await store.importarAudioDeExemplo() }
                } label: {
                    Label("Testar áudio de exemplo", systemImage: "play.circle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(OmuIOSTema.destaqueEscuro)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(OmuIOSTema.destaqueSuave, in: Capsule())
                }
                .buttonStyle(.plain)

                Button {
                    mostrandoImportador = true
                } label: {
                    Label("Importar áudio", systemImage: "plus")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(OmuIOSTema.texto)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(OmuIOSTema.superficieSuave, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(OmuIOSTema.Espaco.largo)
        .cartaoAntigo()
    }

    // MARK: - Cartão da conversa

    private func cartaoDaConversa(_ arquivo: Arquivo) -> some View {
        let status = store.estadoVisual(de: arquivo)
        let previa = arquivo.resumo?.visaoGeral
            ?? arquivo.trechos.first?.texto
            ?? status.detalhe

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                Text(store.tituloExibido(de: arquivo))
                    .font(.headline)
                    .foregroundStyle(OmuIOSTema.texto)
                    .lineLimit(2)
                Spacer(minLength: 4)
            }

            HStack(spacing: 10) {
                Label(FormatadorDeTempoIOS.dataComHora(arquivo.criadoEm), systemImage: "calendar")
                if arquivo.duracao > 0 {
                    Label(FormatadorDeTempoIOS.duracao(arquivo.duracao), systemImage: "clock")
                }
            }
            .font(.caption)
            .foregroundStyle(OmuIOSTema.textoSecundario)

            SeloDeStatusIOS(texto: status.texto, simbolo: status.simbolo, estilo: status.estilo)

            if let previa, !previa.isEmpty {
                Text(previa)
                    .font(.subheadline)
                    .foregroundStyle(OmuIOSTema.textoSecundario)
                    .lineLimit(2)
            }
        }
        .padding(OmuIOSTema.Espaco.largo)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cartaoAntigo()
    }

    // MARK: - Estado vazio

    private var estadoVazio: some View {
        VStack(spacing: 14) {
            Image(systemName: "waveform.badge.mic")
                .font(.system(size: 42))
                .foregroundStyle(OmuIOSTema.destaqueEscuro)

            Text(busca.isEmpty ? "Nenhuma conversa ainda" : "Nenhum resultado para \"\(busca)\"")
                .font(.headline)
                .foregroundStyle(OmuIOSTema.texto)

            Text(
                busca.isEmpty
                    ? "Grave uma reunião pelo microfone, importe um áudio ou teste agora com o áudio de exemplo embutido."
                    : "Tente buscar por outro termo da transcrição, título ou resumo."
            )
            .font(.subheadline)
            .foregroundStyle(OmuIOSTema.textoSecundario)
            .multilineTextAlignment(.center)

            if busca.isEmpty {
                HStack(spacing: 10) {
                    Button {
                        irParaGravacao()
                    } label: {
                        Label("Gravar", systemImage: "mic.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(OmuIOSTema.textoSobrePrimario)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 10)
                            .background(OmuIOSTema.preenchimentoPrimario, in: Capsule())
                    }
                    .buttonStyle(.plain)

                    Button {
                        Task { await store.importarAudioDeExemplo() }
                    } label: {
                        Label("Áudio de exemplo", systemImage: "play.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(OmuIOSTema.destaqueEscuro)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .background(OmuIOSTema.destaqueSuave, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(OmuIOSTema.Espaco.secao)
        .frame(maxWidth: .infinity)
        .cartaoAntigo()
    }
}
}

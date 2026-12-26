import PapagaioCore
import QuickLook
import SwiftUI

/// O que a pessoa juntou à conversa (fotos do quadro, PDFs, vídeos) e o áudio de onde ela saiu.
struct MidiasNaConversa: View {
    let modelo: ModeloDoDetalhe
    let loja: LojaDoMac

    @State private var vm: MidiasDaConversaViewModel?
    @State private var vendo: URL?
    @State private var recebendo = false

    var body: some View {
        Group {
            if let vm { conteudo(vm) } else { Esqueleto(linhas: 4) }
        }
        .paginaDoDetalhe()
        .onAppear(perform: abrir)
        .onChange(of: modelo.conversa?.id) { abrir() }
        .onChange(of: modelo.conversa?.trechos.isEmpty) { _, semTexto in vm?.transcricaoDisponivel = semTexto == false }
        .onReceive(NotificationCenter.default.publisher(for: MidiasDaConversa.mudaram).receive(on: RunLoop.main)) {
            guard ($0.object as? ArquivoID) == modelo.id else { return }
            recarregarSincronizado()
        }
        .onReceive(NotificationCenter.default.publisher(for: PrazoDaLixeira.mudou).receive(on: RunLoop.main)) { _ in
            recarregarSincronizado()
        }
    }

    private func conteudo(_ vm: MidiasDaConversaViewModel) -> some View {
        VStack(alignment: .leading, spacing: OmuTema.Espaco.secao) {
            if !vm.anexos.isEmpty {
                let peso = vm.anexos.reduce(0) { $0 + $1.tamanho }.formatted(.byteCount(style: .file).locale(FormatadorDeTempo.locale))
                Text("\(vm.anexos.count == 1 ? "1 arquivo".localized : "%d arquivos".localized(vm.anexos.count)) · \(peso)")
                    .font(OmuTema.Tipo.apoio)
                    .foregroundStyle(OmuTema.textoSecundario)
                    .padding(.bottom, -OmuTema.Espaco.medio)
            }
            LazyVGrid(columns: GradeDeMidias.colunas, spacing: OmuTema.Espaco.pagina) {
                ForEach(vm.anexos) { anexo in
                    CartaoDeMidia(anexo: anexo, aoVer: { vendo = anexo.url }, aoApagar: { apagar(anexo, vm) })
                }
                adicionar(vm)
            }
            if !vm.anexosDaGravacao.isEmpty { gravacao(vm) }
        }
        .quickLookPreview($vendo, in: vm.anexos.map(\.url))
        .receberMidias($recebendo) { vm.adicionar($0) }
        .onChange(of: vm.erro) { _, erro in
            guard let erro else { return }
            loja.avisos.erro(erro)
            vm.erro = nil
        }
    }

    private func adicionar(_ vm: MidiasDaConversaViewModel) -> some View {
        Button(action: vm.selecionar) {
            VStack(spacing: 6) {
                Image(systemName: "plus").font(.system(size: 20, weight: .semibold))
                Text("Adicionar".localized).font(OmuTema.Tipo.apoio.weight(.semibold))
                Text("ou solte um arquivo aqui".localized).font(OmuTema.Tipo.nota).foregroundStyle(OmuTema.textoSecundario)
            }
            .foregroundStyle(OmuTema.destaqueEscuro)
            .frame(maxWidth: .infinity)
            .frame(height: 108)
            .background(recebendo ? OmuTema.destaqueSuave : .clear, in: .rect(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(OmuTema.destaque.opacity(recebendo ? 1 : 0.5), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help("Fotos, vídeos, PDFs ou qualquer arquivo".localized)
    }

    // MARK: - O áudio da conversa

    private func gravacao(_ vm: MidiasDaConversaViewModel) -> some View {
        VStack(alignment: .leading, spacing: OmuTema.Espaco.curto) {
            Text("Áudio da conversa".localized)
                .font(OmuTema.Tipo.apoio.weight(.semibold))
                .foregroundStyle(OmuTema.textoSecundario)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                ForEach(vm.anexosDaGravacao) { audio in
                    HStack(spacing: OmuTema.Espaco.medio) {
                        let canal = Self.canal(audio)
                        Image(systemName: canal.simbolo).foregroundStyle(OmuTema.destaqueEscuro).frame(width: 20)
                        Text(canal.nome).font(OmuTema.Tipo.leitura).foregroundStyle(OmuTema.texto)
                        Text(audio.tamanho.formatted(.byteCount(style: .file).locale(FormatadorDeTempo.locale)))
                            .font(OmuTema.Tipo.nota)
                            .foregroundStyle(OmuTema.textoSecundario)
                        Spacer(minLength: 0)
                        botao("folder", "Mostrar no Finder".localized) { AberturaDeMidia.abrir(audio.url) }
                        // Sem a transcrição, o áudio é tudo o que há desta conversa.
                        if vm.transcricaoDisponivel { botao("trash", "Apagar o áudio".localized) { apagar(audio, vm) } }
                    }
                    .padding(.vertical, 6)
                    .draggable(audio.url)
                    if audio.id != vm.anexosDaGravacao.last?.id { OmuTema.borda.opacity(0.45).frame(height: 0.5) }
                }
            }
            .padding(.horizontal, OmuTema.Espaco.largo)
            .cartaoOmu(raio: 18)
        }
    }

    private static func canal(_ audio: AnexoDeMidiaDaConversa) -> (nome: String, simbolo: String) {
        switch audio.nome {
        case Armazenamento.Nome.microfone: ("Microfone".localized, "mic")
        case Armazenamento.Nome.sistema: ("Som do Mac".localized, "speaker.wave.2")
        default: (audio.nome, "waveform")
        }
    }

    private func botao(_ simbolo: String, _ ajuda: String, acao: @escaping () -> Void) -> some View {
        Button(action: acao) {
            Image(systemName: simbolo)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(OmuTema.textoSecundario)
                .frame(width: 28, height: 28)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(ajuda)
        .accessibilityLabel(ajuda)
    }

    // MARK: - Mudanças

    private func apagar(_ anexo: AnexoDeMidiaDaConversa, _ vm: MidiasDaConversaViewModel) {
        let antes = vm.naLixeira.count
        withAnimation(OmuTema.Movimento.padrao) { vm.remover(anexo) }
        guard vm.naLixeira.count > antes, let guardado = vm.naLixeira.first else { return }
        if guardado.daGravacao {
            Task { await modelo.recarregarAudio() }
        }
        loja.avisar(guardado.daGravacao ? "Áudio apagado".localized : "Anexo apagado".localized, simbolo: "trash.fill") {
            withAnimation(OmuTema.Movimento.padrao) { vm.restaurar(guardado) }
            if let erro = vm.erro {
                loja.avisos.erro(erro)
                vm.erro = nil
            } else if guardado.daGravacao {
                Task { await modelo.recarregarAudio() }
            }
        }
    }

    private func recarregarSincronizado() {
        guard let vm else { return }
        let gravacoesAntes = vm.anexosDaGravacao.map(\.url)
        vm.carregar()
        if vm.anexosDaGravacao.map(\.url) != gravacoesAntes {
            Task { await modelo.recarregarAudio() }
        }
    }

    private func abrir() {
        guard vm == nil, let conversa = modelo.conversa else { return }
        let audio = loja.biblioteca.audio(de: conversa)
        let novo = MidiasDaConversaViewModel(
            arquivoID: conversa.id, pastaDaConversa: audio.deletingLastPathComponent(), tituloDaConversa: modelo.titulo,
            audiosDaGravacao: [audio, loja.biblioteca.audioSecundario(de: conversa)].compactMap(\.self),
            espaco: conversa.espaco
        )
        novo.transcricaoDisponivel = !conversa.trechos.isEmpty
        novo.aoPausarReproducao = { [modelo] in modelo.escuta.pausar() }
        novo.carregar()
        vm = novo
    }
}

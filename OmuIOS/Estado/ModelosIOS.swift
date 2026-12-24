import Foundation
import Observation
import PapagaioCore

/// Escolha de quem transcreve (Apple ou Whisper) e o download do Whisper.
@MainActor
@Observable
final class ModelosIOS {
    var motor: MotorDeTranscricao {
        didSet {
            guard motor != oldValue else { return }
            motor.guardar(em: defaults)
            erroDownload = nil
            atualizar()
            if pronto { aoFicarPronto() }
        }
    }

    var modelo: ModeloWhisper {
        didSet {
            guard modelo != oldValue else { return }
            modelo.guardar(em: defaults)
            erroDownload = nil
            atualizar()
            if pronto { aoFicarPronto() }
        }
    }

    private(set) var whisperBaixado = false
    private(set) var baixando = false
    private(set) var progresso: Double = 0
    private(set) var bytesBaixados: Int64 = 0
    private(set) var erroDownload: String?

    /// Chamado quando a transcrição passa a ser possível, por download ou por
    /// troca: o que esperava pode andar.
    @ObservationIgnored var aoFicarPronto: @MainActor () -> Void = {}

    let motoresLocais: MotoresLocais
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let pastaDeModelos: URL
    @ObservationIgnored private let baixador: DownloadDeModelos
    @ObservationIgnored private var tarefa: Task<Void, Never>?
    @ObservationIgnored private var senha: UUID?

    init(armazenamento: Armazenamento, defaults: UserDefaults, ciclo: CicloDeVidaDeModelos) {
        self.defaults = defaults
        motor = .escolhido(em: defaults)
        modelo = .escolhido(em: defaults)
        pastaDeModelos = armazenamento.pastaDeModelos
        baixador = DownloadDeModelos(pastaDeModelos: armazenamento.pastaDeModelos)
        motoresLocais = MotoresLocais(pastaDeModelos: armazenamento.pastaDeModelos, ciclo: ciclo)
        atualizar()
    }

    /// Dá para transcrever agora, sem baixar nada.
    var pronto: Bool { motor == .apple || whisperBaixado }

    var identificadorDaTranscricao: String {
        motor == .apple ? TranscricaoApple.identificador : WhisperEngine.identificador
    }

    var bytesTotais: Int64 { modelo.peso.bytes }

    var tamanhoDoModelo: String {
        ByteCountFormatter.string(fromByteCount: modelo.peso.bytes, countStyle: .file)
    }

    func atualizar() {
        whisperBaixado = Preflight(pastaDeModelos: pastaDeModelos).pesoValido(modelo.peso, verificarChecksum: false)
        guard !baixando else { return }
        progresso = whisperBaixado ? 1 : 0
        bytesBaixados = whisperBaixado ? modelo.peso.bytes : 0
    }

    func baixar() {
        guard motor == .whisper, !baixando else { return }
        atualizar()
        guard !whisperBaixado else { return }

        let avaliacao = Preflight(pastaDeModelos: pastaDeModelos)
            .avaliar(pesos: [modelo.peso], ramMinima: Preflight.ramMinima(para: .nuvemPrivada))
        guard !avaliacao.bloqueia else {
            erroDownload = avaliacao.mensagem
            return
        }

        erroDownload = nil
        baixando = true
        progresso = 0
        bytesBaixados = 0

        let peso = modelo.peso
        let baixador = baixador
        let minha = UUID()
        senha = minha
        tarefa = Task { [weak self] in
            do {
                let parciais = await baixador.bytesParciais(de: peso)
                guard self?.senha == minha else { return }
                if parciais > 0 { self?.publicar(parciais, de: peso.bytes) }
                _ = try await baixador.baixar(peso) { [weak self] andamento in
                    Task { @MainActor [weak self] in
                        guard let self, self.senha == minha else { return }
                        self.publicar(andamento.bytesRecebidos, de: andamento.bytesTotais)
                    }
                }
                guard let self, self.senha == minha else { return }
                self.encerrar(erro: nil)
                if self.pronto { self.aoFicarPronto() }
            } catch is CancellationError {
                guard let self, self.senha == minha else { return }
                self.encerrar(erro: nil)
            } catch {
                guard let self, self.senha == minha else { return }
                self.encerrar(erro: error.localizedDescription)
            }
        }
    }

    func cancelarDownload() {
        tarefa?.cancel()
        encerrar(erro: nil)
    }

    func remover() async {
        cancelarDownload()
        await motoresLocais.descarregarTranscricao()
        let destino = pastaDeModelos.appendingPathComponent(modelo.peso.nomeArquivo)
        try? FileManager.default.removeItem(at: destino)
        try? FileManager.default.removeItem(at: destino.appendingPathExtension("parcial"))
        atualizar()
    }

    private func publicar(_ recebidos: Int64, de total: Int64) {
        bytesBaixados = recebidos
        // Um por cento é o menor passo que a interface mostra; publicar cada
        // bloco recebido redesenharia os Ajustes centenas de vezes.
        let novo = total > 0 ? min(1, Double(recebidos) / Double(total)) : 0
        if abs(novo - progresso) >= 0.01 || novo == 1 { progresso = novo }
    }

    private func encerrar(erro: String?) {
        senha = nil
        tarefa = nil
        baixando = false
        erroDownload = erro
        atualizar()
    }
}

import Accelerate

/// Cancelador de eco acústico (AEC) em software.
///
/// Quando o usuário **não** está com fones, o áudio do sistema vaza para o
/// microfone: o som dos alto-falantes é capturado junto com a voz.
///
/// Para blocos potência de 2 com `tamanhoBloco >= 256` (incluindo o caso de
/// produção `512/4096`), utiliza um filtro adaptativo particionado no domínio
/// da frequência (**PBFDAF** *overlap-save* via `vDSP_fft_zrip`) com ganho de
/// Kalman diagonalizado por bin (**FDAKF**), protegendo automaticamente contra
/// divergência em *double-talk* e recuperando mudanças bruscas do caminho de
/// eco. Para blocos menores ou não potência de 2, mantém o caminho NLMS
/// escalar no domínio do tempo.
///
/// **Pré-condições de uso:**
/// - Ambos os sinais (microfone e sistema) devem estar em 16 kHz mono.
/// - O sinal do sistema é o *reference*; o do microfone é o *input*.
public final class CanceladorDeEco {

    /// Tamanho do bloco processado por chamada.
    public let tamanhoBloco: Int

    /// Comprimento do filtro adaptativo em amostras. 4096 taps ≈ 256 ms a 16 kHz.
    public let comprimentoFiltro: Int

    /// Passo (learning rate) configurado.
    private let mu: Float

    /// Estado do PBFDAF (ativo quando `tamanhoBloco >= 256` e potência de 2).
    private let estadoPBFDAF: EstadoPBFDAF?

    // MARK: - Estado do fallback NLMS no domínio do tempo

    /// Coeficientes do filtro adaptativo (modo NLMS).
    private var filtros: [Float]

    /// Últimas amostras de referência (sistema), guardadas **em dobro** e da
    /// mais recente para a mais antiga: `refBuffer[posicao ..< posicao + L]`
    /// é sempre a janela do filtro, contígua.
    private var refBuffer: [Float]

    /// Onde está a amostra mais recente dentro da primeira metade do buffer.
    private var posicao: Int = 0

    /// ‖x‖² da janela atual, mantida de forma incremental.
    private var normaQuadrada: Float = 0

    // MARK: - Init

    /// - Parameters:
    ///   - tamanhoBloco: Número de amostras por chamada de `processar()`.
    ///   - comprimentoFiltro: Número de taps do filtro adaptativo.
    ///   - mu: Passo de adaptação (0 < μ ≤ 1).
    public init(
        tamanhoBloco: Int = 512,
        comprimentoFiltro: Int = 4096,
        mu: Float = 0.5
    ) {
        precondition(tamanhoBloco > 0)
        precondition(comprimentoFiltro >= tamanhoBloco)
        precondition(mu > 0 && mu <= 1)

        self.tamanhoBloco = tamanhoBloco
        self.comprimentoFiltro = comprimentoFiltro
        self.mu = mu

        let usarPBFDAF = tamanhoBloco >= 256 && (tamanhoBloco & (tamanhoBloco - 1)) == 0
        if usarPBFDAF {
            self.estadoPBFDAF = EstadoPBFDAF(
                tamanhoBloco: tamanhoBloco,
                comprimentoFiltro: comprimentoFiltro,
                mu: mu
            )
            self.filtros = []
            self.refBuffer = []
        } else {
            self.estadoPBFDAF = nil
            self.filtros = [Float](repeating: 0, count: comprimentoFiltro)
            self.refBuffer = [Float](repeating: 0, count: comprimentoFiltro * 2)
        }
    }

    // MARK: - API pública

    /// Processa um bloco de microfone e retorna o sinal com eco reduzido.
    public func processar(
        blocoMicrofone: [Float],
        blocoSistema: [Float]
    ) -> [Float] {
        guard blocoMicrofone.count == tamanhoBloco,
              blocoSistema.count == tamanhoBloco else {
            return blocoMicrofone
        }

        if let pbfdaf = estadoPBFDAF {
            return pbfdaf.processar(
                blocoMicrofone: blocoMicrofone,
                blocoSistema: blocoSistema
            )
        }

        return processarNLMS(
            blocoMicrofone: blocoMicrofone,
            blocoSistema: blocoSistema
        )
    }

    /// Processa um canal completo sem perder a cauda ou o último bloco parcial.
    /// A referência ausente equivale a silêncio, preservando a memória do filtro.
    ///
    /// Confere o cancelamento da tarefa a cada bloco: uma hora de gravação
    /// precisa responder rapidamente caso o usuário cancele o processamento.
    func processar(microfone: [Float], sistema: [Float]) throws -> [Float] {
        var saida: [Float] = []
        saida.reserveCapacity(microfone.count)

        var mic = [Float](repeating: 0, count: tamanhoBloco)
        var referencia = [Float](repeating: 0, count: tamanhoBloco)
        let tamanhoBlocoAtual = tamanhoBloco

        for inicio in stride(from: 0, to: microfone.count, by: tamanhoBlocoAtual) {
            try Task.checkCancellation()
            let fim = min(inicio + tamanhoBlocoAtual, microfone.count)
            let qtdMic = fim - inicio

            mic.withUnsafeMutableBufferPointer { dst in
                microfone.withUnsafeBufferPointer { src in
                    guard let d = dst.baseAddress, let s = src.baseAddress else { return }
                    d.update(from: s + inicio, count: qtdMic)
                    if qtdMic < tamanhoBlocoAtual {
                        vDSP_vclr(d + qtdMic, 1, vDSP_Length(tamanhoBlocoAtual - qtdMic))
                    }
                }
            }

            referencia.withUnsafeMutableBufferPointer { dst in
                guard let d = dst.baseAddress else { return }
                if inicio < sistema.count {
                    let qtdSis = min(tamanhoBlocoAtual, sistema.count - inicio)
                    sistema.withUnsafeBufferPointer { src in
                        if let s = src.baseAddress {
                            d.update(from: s + inicio, count: qtdSis)
                        }
                    }
                    if qtdSis < tamanhoBlocoAtual {
                        vDSP_vclr(d + qtdSis, 1, vDSP_Length(tamanhoBlocoAtual - qtdSis))
                    }
                } else {
                    vDSP_vclr(d, 1, vDSP_Length(tamanhoBlocoAtual))
                }
            }

            let processado = processar(blocoMicrofone: mic, blocoSistema: referencia)
            saida.append(contentsOf: processado.prefix(qtdMic))
        }
        return saida
    }

    /// Redefine o estado interno do cancelador.
    public func resetar() {
        if let pbfdaf = estadoPBFDAF {
            pbfdaf.resetar()
        } else {
            filtros = [Float](repeating: 0, count: comprimentoFiltro)
            refBuffer = [Float](repeating: 0, count: comprimentoFiltro * 2)
            posicao = 0
            normaQuadrada = 0
        }
    }

    // MARK: - Fallback NLMS escalar

    private func processarNLMS(
        blocoMicrofone: [Float],
        blocoSistema: [Float]
    ) -> [Float] {
        var saida = [Float](repeating: 0, count: tamanhoBloco)
        let comprimento = comprimentoFiltro
        let tamanho = vDSP_Length(comprimento)
        let passo = mu

        filtros.withUnsafeMutableBufferPointer { filtro in
            refBuffer.withUnsafeMutableBufferPointer { referencia in
                guard let w = filtro.baseAddress, let ref = referencia.baseAddress else { return }

                // A norma incremental acumula erro de arredondamento; uma
                // soma exata por bloco o mantém limitado.
                vDSP_svesq(ref + posicao, 1, &normaQuadrada, tamanho)

                for i in 0..<tamanhoBloco {
                    // Avança a janela: a amostra nova entra na frente e a
                    // mais antiga (que ocupava esta posição) sai.
                    posicao = (posicao == 0 ? comprimento : posicao) - 1
                    let nova = blocoSistema[i]
                    let antiga = ref[posicao]
                    ref[posicao] = nova
                    ref[posicao + comprimento] = nova
                    normaQuadrada = max(0, normaQuadrada + nova * nova - antiga * antiga)
                    let x = ref + posicao

                    // Saída do filtro: y = w^T · x
                    var estimativaEcho: Float = 0
                    vDSP_dotpr(w, 1, x, 1, &estimativaEcho, tamanho)

                    let erro = blocoMicrofone[i] - estimativaEcho
                    saida[i] = erro

                    // NLMS: w = w + μ · e · x / (‖x‖² + δ)
                    let norma = normaQuadrada + 1e-6
                    guard norma.isFinite, erro.isFinite else { continue }
                    var escalar = passo * erro / norma
                    vDSP_vsma(x, 1, &escalar, w, 1, w, 1, tamanho)
                }
            }
        }

        return saida
    }
}

// MARK: - PBFDAF Overlap-Save + Kalman Diagonalizado (FDAKF)

/// Estado interno pré-alocado do filtro adaptativo particionado no domínio da
/// frequência (PBFDAF *overlap-save* com `vDSP_fft_zrip`).
///
/// Todos os espectros são mantidos em escala DFT exata (`0.5 * vDSP_fft_zrip`),
/// onde DC e Nyquist ficam empacotados em índice `0` (`realp[0]` = DC,
/// `imagp[0]` = Nyquist, ambos puramente reais) e os bins `1 ..< halfN` são
/// complexos.
private final class EstadoPBFDAF {

    private static let fatorTransicao: Float = 0.9995
    private static let covarianciaInicial: Float = 0.5
    private static let covarianciaMaxima: Float = 4.0
    private static let ruidoProcessoMinimo: Float = 1e-7
    private static let suavizacaoRuidoNearEnd: Float = 0.5
    private static let epsilonRegularizacao: Float = 1e-12

    private let B: Int
    private let L: Int
    private let N: Int
    private let halfN: Int
    private let log2n: vDSP_Length
    private let P: Int
    private let fatorPasso: Float
    private let fftSetup: FFTSetup

    // Histórico temporal do último bloco de referência e energias para by-pass exato
    private let refAnterior: UnsafeMutablePointer<Float>
    private var energiaRefAnterior: Float = 0
    private let energiaParticoes: UnsafeMutablePointer<Float>
    private var cabeca: Int = 0

    // Histórico espectral X_p (anel de P partições, cada uma com halfN bins)
    private let xReal: UnsafeMutablePointer<Float>
    private let xImag: UnsafeMutablePointer<Float>
    private let xPotencia: UnsafeMutablePointer<Float> // índice 0 = DC²; 1..<halfN = |X[k]|²
    private let xPotenciaNyq: UnsafeMutablePointer<Float> // P elementos: Nyquist²

    // Pesos espectrais W_p (P × halfN, com restrição temporal aplicada)
    private let wReal: UnsafeMutablePointer<Float>
    private let wImag: UnsafeMutablePointer<Float>

    // Covariância posterior P_p[k] do filtro de Kalman diagonalizado
    private let cov: UnsafeMutablePointer<Float> // P × halfN (índice 0 = DC)
    private let covNyq: UnsafeMutablePointer<Float> // P elementos (Nyquist)

    // Estimativa suavizada da variância do sinal near-end Ψ_v[k]
    private let psiV: UnsafeMutablePointer<Float> // halfN (índice 0 = DC)
    private var psiVNyq: Float = 0

    // Detector de mudança brusca de caminho de eco / divergência
    private var energiaErroSuave: Float = 0
    private var energiaMicSuave: Float = 0
    private var energiaEcoSuave: Float = 0

    // Buffers de trabalho pré-alocados (zero alocações no caminho quente)
    private let tempoBuf: UnsafeMutablePointer<Float> // N amostras
    private let yReal: UnsafeMutablePointer<Float> // halfN
    private let yImag: UnsafeMutablePointer<Float> // halfN
    private let eReal: UnsafeMutablePointer<Float> // halfN
    private let eImag: UnsafeMutablePointer<Float> // halfN
    private let gReal: UnsafeMutablePointer<Float> // halfN
    private let gImag: UnsafeMutablePointer<Float> // halfN
    private let psiR: UnsafeMutablePointer<Float> // halfN
    private let invDen: UnsafeMutablePointer<Float> // halfN
    private let ePotencia: UnsafeMutablePointer<Float> // halfN

    /// Buffer de saída reutilizado via CoW quando o chamador consome o bloco em streaming.
    private var saida: [Float]

    init(tamanhoBloco: Int, comprimentoFiltro: Int, mu: Float) {
        self.B = tamanhoBloco
        self.L = comprimentoFiltro
        self.N = 2 * tamanhoBloco
        self.halfN = tamanhoBloco
        self.log2n = vDSP_Length(self.N.trailingZeroBitCount)
        self.P = (comprimentoFiltro + tamanhoBloco - 1) / tamanhoBloco
        self.fatorPasso = min(1.0, 2.0 * mu) * (self.P == 1 ? 0.5 : 1.0)

        guard let setup = vDSP_create_fftsetup(self.log2n, FFTRadix(kFFTRadix2)) else {
            preconditionFailure("Falha ao criar FFTSetup para N=\(self.N)")
        }
        self.fftSetup = setup

        let totalBins = self.P * self.halfN
        self.refAnterior = Self.alocar(self.B, valor: 0)
        self.energiaParticoes = Self.alocar(self.P, valor: 0)
        self.xReal = Self.alocar(totalBins, valor: 0)
        self.xImag = Self.alocar(totalBins, valor: 0)
        self.xPotencia = Self.alocar(totalBins, valor: 0)
        self.xPotenciaNyq = Self.alocar(self.P, valor: 0)
        self.wReal = Self.alocar(totalBins, valor: 0)
        self.wImag = Self.alocar(totalBins, valor: 0)
        self.cov = Self.alocar(totalBins, valor: Self.covarianciaInicial)
        self.covNyq = Self.alocar(self.P, valor: Self.covarianciaInicial)
        self.psiV = Self.alocar(self.halfN, valor: 0)

        self.tempoBuf = Self.alocar(self.N, valor: 0)
        self.yReal = Self.alocar(self.halfN, valor: 0)
        self.yImag = Self.alocar(self.halfN, valor: 0)
        self.eReal = Self.alocar(self.halfN, valor: 0)
        self.eImag = Self.alocar(self.halfN, valor: 0)
        self.gReal = Self.alocar(self.halfN, valor: 0)
        self.gImag = Self.alocar(self.halfN, valor: 0)
        self.psiR = Self.alocar(self.halfN, valor: 0)
        self.invDen = Self.alocar(self.halfN, valor: 0)
        self.ePotencia = Self.alocar(self.halfN, valor: 0)

        self.saida = [Float](repeating: 0, count: tamanhoBloco)
    }

    deinit {
        vDSP_destroy_fftsetup(fftSetup)
        refAnterior.deallocate()
        energiaParticoes.deallocate()
        xReal.deallocate()
        xImag.deallocate()
        xPotencia.deallocate()
        xPotenciaNyq.deallocate()
        wReal.deallocate()
        wImag.deallocate()
        cov.deallocate()
        covNyq.deallocate()
        psiV.deallocate()
        tempoBuf.deallocate()
        yReal.deallocate()
        yImag.deallocate()
        eReal.deallocate()
        eImag.deallocate()
        gReal.deallocate()
        gImag.deallocate()
        psiR.deallocate()
        invDen.deallocate()
        ePotencia.deallocate()
    }

    private static func alocar(_ count: Int, valor: Float) -> UnsafeMutablePointer<Float> {
        let ptr = UnsafeMutablePointer<Float>.allocate(capacity: count)
        ptr.initialize(repeating: valor, count: count)
        return ptr
    }

    func resetar() {
        let totalBins = vDSP_Length(P * halfN)
        let halfNLen = vDSP_Length(halfN)
        let pLen = vDSP_Length(P)

        vDSP_vclr(refAnterior, 1, vDSP_Length(B))
        energiaRefAnterior = 0
        vDSP_vclr(energiaParticoes, 1, pLen)
        cabeca = 0

        vDSP_vclr(xReal, 1, totalBins)
        vDSP_vclr(xImag, 1, totalBins)
        vDSP_vclr(xPotencia, 1, totalBins)
        vDSP_vclr(xPotenciaNyq, 1, pLen)

        vDSP_vclr(wReal, 1, totalBins)
        vDSP_vclr(wImag, 1, totalBins)

        var covInit = Self.covarianciaInicial
        vDSP_vfill(&covInit, cov, 1, totalBins)
        vDSP_vfill(&covInit, covNyq, 1, pLen)

        vDSP_vclr(psiV, 1, halfNLen)
        psiVNyq = 0
        energiaErroSuave = 0
        energiaMicSuave = 0
        energiaEcoSuave = 0

        vDSP_vclr(tempoBuf, 1, vDSP_Length(N))
        vDSP_vclr(yReal, 1, halfNLen)
        vDSP_vclr(yImag, 1, halfNLen)
        vDSP_vclr(eReal, 1, halfNLen)
        vDSP_vclr(eImag, 1, halfNLen)
        vDSP_vclr(gReal, 1, halfNLen)
        vDSP_vclr(gImag, 1, halfNLen)
        vDSP_vclr(psiR, 1, halfNLen)
        vDSP_vclr(invDen, 1, halfNLen)
        vDSP_vclr(ePotencia, 1, halfNLen)

        saida = [Float](repeating: 0, count: B)
    }

    @inline(__always)
    private func dftDireta(
        de origemTempo: UnsafePointer<Float>,
        paraReal destinoReal: UnsafeMutablePointer<Float>,
        paraImag destinoImag: UnsafeMutablePointer<Float>
    ) {
        let halfNLen = vDSP_Length(halfN)
        var split = DSPSplitComplex(realp: destinoReal, imagp: destinoImag)
        origemTempo.withMemoryRebound(to: DSPComplex.self, capacity: halfN) { complexo in
            vDSP_ctoz(complexo, 2, &split, 1, halfNLen)
        }
        vDSP_fft_zrip(fftSetup, &split, 1, log2n, FFTDirection(kFFTDirection_Forward))
        var meio: Float = 0.5
        vDSP_vsmul(destinoReal, 1, &meio, destinoReal, 1, halfNLen)
        vDSP_vsmul(destinoImag, 1, &meio, destinoImag, 1, halfNLen)
    }

    @inline(__always)
    private func dftInversaNaoEscalada(
        deReal origemReal: UnsafeMutablePointer<Float>,
        deImag origemImag: UnsafeMutablePointer<Float>,
        paraTempo destinoTempo: UnsafeMutablePointer<Float>
    ) {
        var split = DSPSplitComplex(realp: origemReal, imagp: origemImag)
        vDSP_fft_zrip(fftSetup, &split, 1, log2n, FFTDirection(kFFTDirection_Inverse))
        destinoTempo.withMemoryRebound(to: DSPComplex.self, capacity: halfN) { complexo in
            vDSP_ztoc(&split, 1, complexo, 2, vDSP_Length(halfN))
        }
    }

    func processar(blocoMicrofone: [Float], blocoSistema: [Float]) -> [Float] {
        let bLen = vDSP_Length(B)
        var energiaAtual: Float = 0
        vDSP_svesq(blocoSistema, 1, &energiaAtual, bLen)
        guard energiaAtual.isFinite else { return blocoMicrofone }

        // Avança o anel lógicamente para descartar a partição expirada e checar
        // se toda a linha de atraso está em silêncio absoluto.
        let proximaCabeca = (cabeca == 0) ? (P - 1) : (cabeca - 1)
        let energiaNovaParticao = energiaAtual + energiaRefAnterior

        var energiaLinha = energiaNovaParticao
        for p in 0..<P where p != proximaCabeca {
            energiaLinha += energiaParticoes[p]
        }

        if energiaLinha == 0 {
            cabeca = proximaCabeca
            energiaParticoes[cabeca] = 0
            energiaRefAnterior = 0
            return blocoMicrofone
        }

        cabeca = proximaCabeca
        energiaParticoes[cabeca] = energiaNovaParticao

        let halfNLen = vDSP_Length(halfN)
        let innerLen = vDSP_Length(halfN - 1)

        // 1. Monta janela overlap-save [refAnterior, blocoSistema] e transforma para X[cabeca].
        tempoBuf.update(from: refAnterior, count: B)
        blocoSistema.withUnsafeBufferPointer { sisBuf in
            guard let sisPtr = sisBuf.baseAddress else { return }
            (tempoBuf + B).update(from: sisPtr, count: B)
            refAnterior.update(from: sisPtr, count: B)
        }
        energiaRefAnterior = energiaAtual

        let hOff = cabeca * halfN
        if energiaNovaParticao > 0 {
            let xhR = xReal + hOff
            let xhI = xImag + hOff
            let xhP = xPotencia + hOff
            dftDireta(de: tempoBuf, paraReal: xhR, paraImag: xhI)

            // Bin 0 empacota DC (real) e Nyquist (imag), ambos puramente reais.
            xhP[0] = xhR[0] * xhR[0]
            xPotenciaNyq[cabeca] = xhI[0] * xhI[0]
            var xhInterno = DSPSplitComplex(realp: xhR + 1, imagp: xhI + 1)
            vDSP_zvmags(&xhInterno, 1, xhP + 1, 1, innerLen)
        }

        // 2. Saída do filtro no domínio da frequência: Y[k] = Σ_p W_p[k] · X_p[k].
        vDSP_vclr(yReal, 1, halfNLen)
        vDSP_vclr(yImag, 1, halfNLen)

        for p in 0..<P {
            let xIdx = (cabeca + p) % P
            if energiaParticoes[xIdx] == 0 { continue }
            let xOff = xIdx * halfN
            let wOff = p * halfN

            // DC e Nyquist multiplicados separadamente.
            yReal[0] += wReal[wOff] * xReal[xOff]
            yImag[0] += wImag[wOff] * xImag[xOff]

            var wSplit = DSPSplitComplex(realp: wReal + wOff + 1, imagp: wImag + wOff + 1)
            var xSplit = DSPSplitComplex(realp: xReal + xOff + 1, imagp: xImag + xOff + 1)
            var gSplit = DSPSplitComplex(realp: gReal + 1, imagp: gImag + 1)
            vDSP_zvmul(&wSplit, 1, &xSplit, 1, &gSplit, 1, innerLen, 1)
            vDSP_vadd(yReal + 1, 1, gReal + 1, 1, yReal + 1, 1, innerLen)
            vDSP_vadd(yImag + 1, 1, gImag + 1, 1, yImag + 1, 1, innerLen)
        }

        // IFFT de Y -> segunda metade [B ..< 2B] dividida por N é a convolução linear y[n].
        dftInversaNaoEscalada(deReal: yReal, deImag: yImag, paraTempo: tempoBuf)
        var escalaY = 1.0 / Float(N)
        vDSP_vsmul(tempoBuf + B, 1, &escalaY, tempoBuf + B, 1, bLen)

        // Proteção contra amostras não finitas no microfone.
        var energiaMic: Float = 0
        vDSP_svesq(blocoMicrofone, 1, &energiaMic, bLen)
        guard energiaMic.isFinite else { return blocoMicrofone }

        var energiaEco: Float = 0
        vDSP_svesq(tempoBuf + B, 1, &energiaEco, bLen)
        guard energiaEco.isFinite else {
            redefinirFiltrosECovariancia()
            return blocoMicrofone
        }

        // 3. Erro e[n] = microfone[n] - y[n] e montagem de e_buf = [0...0, e].
        var energiaErro: Float = 0
        saida.withUnsafeMutableBufferPointer { outBuf in
            guard let outPtr = outBuf.baseAddress else { return }
            blocoMicrofone.withUnsafeBufferPointer { micBuf in
                guard let micPtr = micBuf.baseAddress else { return }
                // vDSP_vsub(A, B, C) calcula C = B - A.
                vDSP_vsub(tempoBuf + B, 1, micPtr, 1, outPtr, 1, bLen)
            }
            vDSP_svesq(outPtr, 1, &energiaErro, bLen)
            vDSP_vclr(tempoBuf, 1, bLen)
            (tempoBuf + B).update(from: outPtr, count: B)
        }
        guard energiaErro.isFinite else {
            redefinirFiltrosECovariancia()
            return blocoMicrofone
        }

        // Guarda anti-divergência / mudança brusca de caminho de eco:
        // só dispara quando a estimativa de eco é significativa e piora o sinal de forma persistente.
        energiaErroSuave = 0.85 * energiaErroSuave + 0.15 * energiaErro
        energiaMicSuave = 0.85 * energiaMicSuave + 0.15 * energiaMic
        energiaEcoSuave = 0.85 * energiaEcoSuave + 0.15 * energiaEco
        if energiaEcoSuave > 1e-8
            && energiaEcoSuave > 0.25 * energiaMicSuave
            && energiaErroSuave > 1.35 * energiaMicSuave {
            redefinirFiltrosECovariancia()
            saida.withUnsafeMutableBufferPointer { outBuf in
                blocoMicrofone.withUnsafeBufferPointer { micBuf in
                    guard let outPtr = outBuf.baseAddress, let micPtr = micBuf.baseAddress else { return }
                    outPtr.update(from: micPtr, count: B)
                    (tempoBuf + B).update(from: micPtr, count: B)
                }
            }
        }

        // 4. Espectro do erro E = DFT([0...0, e]) e ganho de Kalman diagonalizado por bin.
        dftDireta(de: tempoBuf, paraReal: eReal, paraImag: eImag)

        ePotencia[0] = eReal[0] * eReal[0]
        let ePotenciaNyq = eImag[0] * eImag[0]
        var eInterno = DSPSplitComplex(realp: eReal + 1, imagp: eImag + 1)
        vDSP_zvmags(&eInterno, 1, ePotencia + 1, 1, innerLen)

        vDSP_vclr(psiR, 1, halfNLen)
        var psiRNyq: Float = 0
        for p in 0..<P {
            let xIdx = (cabeca + p) % P
            if energiaParticoes[xIdx] == 0 { continue }
            let xOff = xIdx * halfN
            let wOff = p * halfN
            psiRNyq += covNyq[p] * xPotenciaNyq[xIdx]
            vDSP_vma(cov + wOff, 1, xPotencia + xOff, 1, psiR, 1, psiR, 1, halfNLen)
        }

        let betaV = Self.suavizacaoRuidoNearEnd
        let umMenosBetaV = 1.0 - betaV
        let eps = Self.epsilonRegularizacao
        let passo = fatorPasso
        let prPtr = psiR
        let pvPtr = psiV
        let epPtr = ePotencia
        let idPtr = invDen
        let grPtr = gReal
        let giPtr = gImag
        let xrBase = xReal
        let xiBase = xImag
        let xpBase = xPotencia
        let wrBase = wReal
        let wiBase = wImag
        let cBase = cov
        let erPtr = eReal
        let eiPtr = eImag
        let tPtr = tempoBuf

        for k in 0..<halfN {
            let psiRk = 0.5 * prPtr[k]
            let instV = max(0, epPtr[k] - psiRk)
            let suaveV = betaV * pvPtr[k] + umMenosBetaV * instV
            pvPtr[k] = suaveV
            let effV = max(suaveV, instV)
            idPtr[k] = passo / (prPtr[k] + 2.0 * effV + eps)
        }
        let instVNyq = max(0, ePotenciaNyq - 0.5 * psiRNyq)
        psiVNyq = betaV * psiVNyq + umMenosBetaV * instVNyq
        let invDenNyq = passo / (psiRNyq + 2.0 * max(psiVNyq, instVNyq) + eps)

        // 5. Atualização dos pesos W_p com restrição temporal overlap-save e atualização da covariância P_p.
        let a2 = Self.fatorTransicao * Self.fatorTransicao
        let umMenosA2 = 1.0 - a2
        let qMin = Self.ruidoProcessoMinimo
        let covMax = Self.covarianciaMaxima
        var inv2N = 1.0 / Float(2 * N)

        for p in 0..<P {
            let xIdx = (cabeca + p) % P
            if energiaParticoes[xIdx] == 0 { continue }
            let xOff = xIdx * halfN
            let wOff = p * halfN

            let cPtr = cBase + wOff
            let xpPtr = xpBase + xOff
            let wrPtr = wrBase + wOff
            let wiPtr = wiBase + wOff

            // DC e Nyquist (puramente reais).
            let kDC = cPtr[0] * idPtr[0]
            let kNyq = covNyq[p] * invDenNyq
            grPtr[0] = kDC * xrBase[xOff] * erPtr[0]
            giPtr[0] = kNyq * xiBase[xOff] * eiPtr[0]

            // Gradiente complexo conj(X_p) * E nos bins 1..<halfN (conjugate: -1 conjuga o primeiro operando).
            var xSplit = DSPSplitComplex(realp: xrBase + xOff + 1, imagp: xiBase + xOff + 1)
            var eSplit = DSPSplitComplex(realp: erPtr + 1, imagp: eiPtr + 1)
            var gSplit = DSPSplitComplex(realp: grPtr + 1, imagp: giPtr + 1)
            vDSP_zvmul(&xSplit, 1, &eSplit, 1, &gSplit, 1, innerLen, -1)

            for k in 1..<halfN {
                let kk = cPtr[k] * idPtr[k]
                grPtr[k] *= kk
                giPtr[k] *= kk
                let reducao = max(0.0, 1.0 - 0.5 * kk * xpPtr[k])
                let wMag2 = wrPtr[k] * wrPtr[k] + wiPtr[k] * wiPtr[k]
                cPtr[k] = min(covMax, a2 * reducao * cPtr[k] + umMenosA2 * wMag2 + qMin)
            }

            let reducaoDC = max(0.0, 1.0 - 0.5 * kDC * xpPtr[0])
            cPtr[0] = min(covMax, a2 * reducaoDC * cPtr[0] + umMenosA2 * (wrPtr[0] * wrPtr[0]) + qMin)

            let reducaoNyq = max(0.0, 1.0 - 0.5 * kNyq * xPotenciaNyq[xIdx])
            covNyq[p] = min(covMax, a2 * reducaoNyq * covNyq[p] + umMenosA2 * (wiPtr[0] * wiPtr[0]) + qMin)

            // Projeção de restrição temporal: IFFT(G_p) -> zera [validTaps..<N] -> FFT -> soma em W_p.
            dftInversaNaoEscalada(deReal: grPtr, deImag: giPtr, paraTempo: tPtr)
            let tapsValidos = min(B, L - p * B)
            vDSP_vclr(tPtr + tapsValidos, 1, vDSP_Length(N - tapsValidos))

            var gCompleto = DSPSplitComplex(realp: grPtr, imagp: giPtr)
            tPtr.withMemoryRebound(to: DSPComplex.self, capacity: halfN) { complexo in
                vDSP_ctoz(complexo, 2, &gCompleto, 1, halfNLen)
            }
            vDSP_fft_zrip(fftSetup, &gCompleto, 1, log2n, FFTDirection(kFFTDirection_Forward))
            vDSP_vsma(grPtr, 1, &inv2N, wrPtr, 1, wrPtr, 1, halfNLen)
            vDSP_vsma(giPtr, 1, &inv2N, wiPtr, 1, wiPtr, 1, halfNLen)
        }

        return saida
    }

    private func redefinirFiltrosECovariancia() {
        let totalBins = vDSP_Length(P * halfN)
        let pLen = vDSP_Length(P)
        vDSP_vclr(wReal, 1, totalBins)
        vDSP_vclr(wImag, 1, totalBins)
        var covInit = Self.covarianciaInicial
        vDSP_vfill(&covInit, cov, 1, totalBins)
        vDSP_vfill(&covInit, covNyq, 1, pLen)
        vDSP_vclr(psiV, 1, vDSP_Length(halfN))
        psiVNyq = 0
        energiaErroSuave = 0
        energiaMicSuave = 0
        energiaEcoSuave = 0
    }
}

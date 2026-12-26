import Foundation
import PapagaioCore

/// Um parágrafo da transcrição: o que uma voz disse, sem interrupção. Fala
/// longa vira vários, porque dez minutos de aula num bloco só não se lê.
struct FalaParaLer: Identifiable, Equatable, Sendable {
    struct Palavra: Equatable, Sendable {
        let id: UUID
        let inicio: TimeInterval
        /// Posição no texto, em bytes UTF-8.
        let faixa: Range<Int>
        /// O quanto quem transcreveu acredita nela, de 0 a 1. A Apple e o que foi corrigido à mão não dizem.
        let confianca: Float?
    }

    let id: UUID
    let voz: VozDaConversa?
    /// A voz mudou aqui: hora de dizer quem fala.
    let abreTurno: Bool
    let inicio: TimeInterval
    let fim: TimeInterval
    let texto: String
    let palavras: [Palavra]
    let trechos: Set<UUID>

    /// A palavra sendo dita: a última que já começou, para o destaque não
    /// piscar no silêncio entre duas.
    func palavra(em tempo: TimeInterval) -> Int? {
        palavras.ultimoQueComecou(em: tempo, \.inicio)
    }

    /// Média das palavras que têm confiança. `nil`: nenhuma tem.
    var confianca: Float? {
        let medidas = palavras.compactMap(\.confianca)
        return medidas.isEmpty ? nil : medidas.reduce(0, +) / Float(medidas.count)
    }

    /// As palavras que vale conferir.
    var duvidosas: [Range<Int>] {
        palavras.filter { ($0.confianca ?? 1) <= 0.5 }.map(\.faixa)
    }
}

/// A transcrição pronta para a tela. Montada fora da `MainActor`, uma vez por
/// leitura do banco.
struct TranscricaoParaLer: Equatable, Sendable {
    var falas: [FalaParaLer] = []
    var vozes: [VozDaConversa] = []

    static let vazia = TranscricaoParaLer()

    private enum Paragrafo {
        /// A partir daqui, o próximo fim de frase fecha o parágrafo.
        static let confortavel = 45
        /// Transcrição sem pontuação também precisa respirar.
        static let maximo = 90
        /// Silêncio que separa duas ideias, se o parágrafo já tem corpo.
        static let pausa: TimeInterval = 2
        static let minimoParaPausa = 15
    }

    nonisolated static func montar(_ trechos: [Trecho], importada: Bool) -> TranscricaoParaLer {
        let ordenados = trechos.sorted { $0.start < $1.start }
        guard let turnos = FalasDaConversa.agrupar(ordenados) else { return porCanal(ordenados) }

        var rotulos: [(rotulo: String, canal: String?)] = []
        for turno in turnos {
            guard let rotulo = turno.falanteAcustico, !rotulos.contains(where: { $0.rotulo == rotulo }) else { continue }
            rotulos.append((rotulo, turno.speaker))
        }
        let vozes = VozDaConversa.identificar(rotulos, importada: importada)
        let porRotulo = Dictionary(uniqueKeysWithValues: vozes.map { ($0.id, $0) })
        return TranscricaoParaLer(
            falas: paragrafos(turnos.map { ($0, $0.falanteAcustico.flatMap { porRotulo[$0] }) }),
            vozes: vozes
        )
    }

    /// Sem vozes separadas, só os dois lados de uma chamada dizem quem fala.
    /// Num canal só, qualquer nome seria chute.
    private nonisolated static func porCanal(_ trechos: [Trecho]) -> TranscricaoParaLer {
        let canais = Set(trechos.compactMap(\.speaker))
        let eu = VozDaConversa(id: Speaker.eu, padrao: "Você".localized, ordem: 0, renomeavel: false)
        let outro = VozDaConversa(id: Speaker.interlocutor, padrao: "Interlocutor".localized, ordem: 1, renomeavel: false)
        let ehChamada = canais.isSuperset(of: [Speaker.eu, Speaker.interlocutor])
        return TranscricaoParaLer(
            falas: paragrafos(trechos.map { trecho in
                let turno = FalaDeFalante(
                    id: trecho.id, falanteAcustico: nil, inicio: trecho.start, fim: trecho.end,
                    palavras: trecho.palavras.enumerated().map {
                        PalavraDeFala(palavra: $1, trechoId: trecho.id, indiceNoTrecho: $0)
                    },
                    texto: trecho.texto, speaker: trecho.speaker, trechoIds: [trecho.id]
                )
                guard ehChamada else { return (turno, nil) }
                return (turno, trecho.speaker == Speaker.eu ? eu : outro)
            }),
            vozes: ehChamada ? [eu, outro] : []
        )
    }

    private nonisolated static func paragrafos(_ turnos: [(FalaDeFalante, VozDaConversa?)]) -> [FalaParaLer] {
        var falas: [FalaParaLer] = []
        var vozAnterior: VozDaConversa??
        for (turno, voz) in turnos {
            guard !turno.palavras.isEmpty else {
                falas.append(FalaParaLer(
                    id: turno.id, voz: voz, abreTurno: vozAnterior != .some(voz),
                    inicio: turno.inicio, fim: turno.fim, texto: turno.texto,
                    palavras: [], trechos: Set(turno.trechoIds)
                ))
                vozAnterior = .some(voz)
                continue
            }
            for (indice, pedaco) in cortar(turno.palavras).enumerated() {
                falas.append(paragrafo(
                    pedaco, voz: voz, id: indice == 0 ? turno.id : pedaco[pedaco.startIndex].palavra.id,
                    abreTurno: indice == 0 && vozAnterior != .some(voz)
                ))
                vozAnterior = .some(voz)
            }
        }
        // Dois canais se cruzam no tempo; a tela e a procura pela fala ativa
        // contam com a ordem.
        return falas.enumerated()
            .sorted { $0.element.inicio == $1.element.inicio ? $0.offset < $1.offset : $0.element.inicio < $1.element.inicio }
            .map(\.element)
    }

    private nonisolated static func cortar(_ palavras: [PalavraDeFala]) -> [ArraySlice<PalavraDeFala>] {
        var pedacos: [ArraySlice<PalavraDeFala>] = []
        var inicio = palavras.startIndex
        for indice in palavras.indices.dropLast() {
            let tamanho = indice - inicio + 1
            let atual = palavras[indice].palavra
            let fimDeFrase = atual.texto.last.map { ".?!…".contains($0) } ?? false
            let pausa = palavras[indice + 1].palavra.start - atual.end
            let corta = tamanho >= Paragrafo.maximo
                || (tamanho >= Paragrafo.confortavel && fimDeFrase)
                || (tamanho >= Paragrafo.minimoParaPausa && pausa >= Paragrafo.pausa)
            guard corta else { continue }
            pedacos.append(palavras[inicio...indice])
            inicio = indice + 1
        }
        pedacos.append(palavras[inicio...])
        return pedacos
    }

    private nonisolated static func paragrafo(
        _ palavras: ArraySlice<PalavraDeFala>, voz: VozDaConversa?, id: UUID, abreTurno: Bool
    ) -> FalaParaLer {
        var texto = ""
        var medidas: [FalaParaLer.Palavra] = []
        medidas.reserveCapacity(palavras.count)
        for item in palavras {
            if !texto.isEmpty { texto += " " }
            let comeco = texto.utf8.count
            texto += item.palavra.texto
            medidas.append(.init(
                id: item.palavra.id, inicio: item.palavra.start, faixa: comeco..<texto.utf8.count,
                confianca: (item.palavra.noSpeechProb ?? 0) < 0.6 ? item.palavra.confianca : nil
            ))
        }
        return FalaParaLer(
            id: id, voz: voz, abreTurno: abreTurno,
            inicio: palavras.first?.palavra.start ?? 0, fim: palavras.last?.palavra.end ?? 0,
            texto: texto, palavras: medidas, trechos: Set(palavras.map(\.trechoId))
        )
    }

    // MARK: - Consulta

    func indice(em tempo: TimeInterval) -> Int? {
        falas.ultimoQueComecou(em: tempo, \.inicio)
    }

    /// Quem disse a citação. O instante do resumo é aproximado: perto de uma
    /// troca de voz, vale a fala que tem as palavras. Se mais de uma tem, a que
    /// o resumo apontou e, por fim, a mais próxima do instante.
    func voz(de citacao: Citacao) -> VozDaConversa? {
        guard let inicio = citacao.start, let indice = indice(em: inicio + 0.05) else {
            return citacao.speaker.flatMap { rotulo in vozes.first { $0.id == rotulo } }
        }
        let perto = falas[max(0, indice - 1)...min(indice + 1, falas.count - 1)]
            .sorted { abs($0.inicio - inicio) < abs($1.inicio - inicio) }
        func com(_ palavras: String) -> [FalaParaLer] {
            palavras.isEmpty ? [] : perto.filter { Self.soPalavras($0.texto).contains(palavras) }
        }
        var donas = com(Self.soPalavras(citacao.texto))
        // Uma citação pode atravessar dois parágrafos da mesma fala.
        if donas.isEmpty { donas = com(Self.soPalavras(String(citacao.texto.prefix(32)))) }
        return (donas.first { $0.voz?.id == citacao.speaker } ?? donas.first ?? falas[indice]).voz
    }

    private static func soPalavras(_ texto: String) -> String {
        texto.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).filter(\.isLetter)
    }
}

extension Array {
    /// Busca binária pelo último item que já começou. Exige a ordem do tempo.
    func ultimoQueComecou(em tempo: TimeInterval, _ inicio: (Element) -> TimeInterval) -> Int? {
        var baixo = 0
        var alto = count
        while baixo < alto {
            let meio = (baixo + alto) / 2
            if inicio(self[meio]) <= tempo { baixo = meio + 1 } else { alto = meio }
        }
        return baixo == 0 ? nil : baixo - 1
    }
}

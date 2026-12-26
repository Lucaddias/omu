import Foundation
import PapagaioCore

/// Troca o texto de um parágrafo pelo que a pessoa escreveu. As palavras que ficaram conservam o tempo delas, e as
/// novas dividem o espaço das que saíram: o destaque continua andando com o áudio, e a voz é a mesma.
enum CorrecaoDaFala {
    /// `nil`: não há o que trocar.
    static func aplicar(_ texto: String, a fala: FalaParaLer, em trechos: [Trecho]) -> [Trecho]? {
        let novas = palavras(de: texto)
        guard !novas.isEmpty, novas != palavras(de: fala.texto) else { return nil }

        // Sem o tempo de cada palavra, o parágrafo é o trecho inteiro.
        guard !fala.palavras.isEmpty else {
            return trechos.map { fala.trechos.contains($0.id) ? $0.com(texto: novas.joined(separator: " "), palavras: []) : $0 }
        }

        var onde: [UUID: NoTrecho] = [:]
        for (indice, trecho) in trechos.enumerated() where fala.trechos.contains(trecho.id) {
            for palavra in trecho.palavras { onde[palavra.id] = (indice, palavra) }
        }
        let antigas = fala.palavras.compactMap { onde[$0.id] }
        guard !antigas.isEmpty else { return nil }

        var porTrecho: [Int: [Palavra]] = [:]
        for (trecho, palavra) in encaixar(novas, no: antigas) { porTrecho[trecho, default: []].append(palavra) }

        let trocadas = Set(antigas.map(\.palavra.id))
        return trechos.enumerated().compactMap { indice, trecho in
            guard let inicio = trecho.palavras.firstIndex(where: { trocadas.contains($0.id) }) else { return trecho }
            // As de outra voz, antes e depois desta fala, ficam onde estavam.
            let depois = trecho.palavras[inicio...].drop { trocadas.contains($0.id) }
            let palavras = trecho.palavras[..<inicio] + (porTrecho[indice] ?? []) + depois
            guard !palavras.isEmpty else { return nil }
            return trecho.com(texto: palavras.map(\.texto).joined(separator: " "), palavras: Array(palavras))
        }
    }

    private typealias NoTrecho = (trecho: Int, palavra: Palavra)

    private static func palavras(de texto: String) -> [String] {
        texto.split(whereSeparator: \.isWhitespace).map(String.init)
    }

    private static func encaixar(_ novas: [String], no antigas: [NoTrecho]) -> [NoTrecho] {
        var sairam: Set<Int> = [], entraram: Set<Int> = []
        for mudanca in novas.difference(from: antigas.map(\.palavra.texto)) {
            switch mudanca {
            case let .remove(indice, _, _): sairam.insert(indice)
            case let .insert(indice, _, _): entraram.insert(indice)
            }
        }
        var ficaram = antigas.indices.filter { !sairam.contains($0) }.makeIterator()
        /// Para cada palavra nova, a antiga que ela continua sendo.
        let origem = novas.indices.map { entraram.contains($0) ? nil : ficaram.next() }

        var saida: [NoTrecho] = []
        while saida.count < novas.count {
            let indice = saida.count
            if let antiga = origem[indice] {
                saida.append(antigas[antiga])
                continue
            }
            let fim = (indice..<novas.count).first { origem[$0] != nil } ?? novas.count
            let anterior = indice > 0 ? origem[indice - 1] : nil
            let comeco = anterior.map { antigas[$0].palavra.end } ?? antigas[0].palavra.start
            let limite = (fim < novas.count ? origem[fim].map { antigas[$0].palavra.start } : antigas.last?.palavra.end) ?? comeco
            // O motor às vezes sobrepõe duas palavras: a que entra no meio não pode passar da seguinte.
            let de = min(comeco, limite)
            let passo = (limite - de) / Double(fim - indice)
            // No trecho da palavra que saiu dali; se nenhuma saiu, no da anterior.
            let lugar = anterior.map { $0 + 1 } ?? 0
            let vizinha = antigas[sairam.contains(lugar) ? lugar : anterior ?? 0]
            for (posicao, texto) in novas[indice..<fim].enumerated() {
                saida.append((vizinha.trecho, Palavra(
                    start: de + passo * Double(posicao), end: de + passo * Double(posicao + 1), texto: texto,
                    falanteAcustico: vizinha.palavra.falanteAcustico
                )))
            }
        }
        return saida
    }

    // MARK: - O que foi corrigido antes

    /// Até aqui, corrigir apagava o tempo das palavras e guardava a voz à parte. Aqui elas voltam, com o tempo
    /// dividido por igual, para o trecho não perder o nome de quem falou.
    static func comVozes(_ trechos: [Trecho], voz: (UUID) -> String?) -> [Trecho] {
        trechos.map { trecho in
            guard trecho.palavras.isEmpty, let falante = voz(trecho.id) else { return trecho }
            let textos = palavras(de: trecho.texto)
            guard !textos.isEmpty else { return trecho }
            let passo = max(0, trecho.end - trecho.start) / Double(textos.count)
            return trecho.comPalavras(textos.enumerated().map { indice, texto in
                Palavra(
                    id: id(indice, de: trecho.id),
                    start: trecho.start + passo * Double(indice), end: trecho.start + passo * Double(indice + 1),
                    texto: texto, falanteAcustico: falante
                )
            })
        }
    }

    /// Sempre o mesmo a cada leitura: com um novo por vez, a tela acharia que o texto mudou.
    private static func id(_ indice: Int, de trecho: UUID) -> UUID {
        var bytes = trecho.uuid
        let numero = UInt16(truncatingIfNeeded: indice + 1)
        bytes.14 ^= UInt8(numero >> 8)
        bytes.15 ^= UInt8(numero & 0xFF)
        return UUID(uuid: bytes)
    }
}

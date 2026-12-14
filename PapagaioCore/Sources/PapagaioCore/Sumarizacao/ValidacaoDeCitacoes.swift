import Foundation

/// Valide cada citação na transcrição literal para descartar paráfrases. Use o tempo do trecho encontrado porque o modelo pode estimar o start incorretamente.
public enum ValidacaoDeCitacoes {
    /// Teto de citações por conversa. Três é o que cabe numa leitura rápida do resumo. Acima disso a seção vira uma segunda
    /// transcrição, e o leitor deixa de distinguir o que era marcante do que era só falado.
    public static let maximo = 3

    /// Faixa de tamanho, em palavras. Abaixo de 8 a frase quase nunca se sustenta fora do contexto ("acho que sim", "isso
    /// mesmo"). Acima de 32 deixa de ser citação e vira parágrafo: o olho pula, e o valor de "frase marcante" se perde.
    public static let minimoDePalavras = 8
    public static let maximoDePalavras = 32

    /// Vícios de fala e interjeições removidos antes de exibir. Só o que é ruído puro de oralidade. Nada que carregue sentido — "tipo" entra na lista porque na fala espontânea brasileira ele é muleta, mas palavras como "olha" ou "veja" ficam, porque marcam o tom de quem fala.
    /// **"é" (verbo ser) não entra**: já entrou, e "isso é muito importante" virava "isso muito importante". As hesitações fonéticas ("eh", "ehh") cobrem o mesmo som sem tocar o verbo. "sabe"/"entende" ficam como muletas porque na fala espontânea aparecem soltos, sem reger nada.
    static let viciosDeFala: Set<String> = [
        "éé", "ééé", "eh", "ehh", "ahn", "ahm", "ah", "hum", "hmm", "hm",
        "putz", "tipo", "né", "ne", "tá", "ta",
        "sabe", "entende", "entendeu", "cara", "pô", "po", "uhum", "aham",
    ]

    /// Vícios de **duas palavras**: a remoção por token único nunca casava com
    /// eles, e ficavam para sempre. Aqui saem como par, na ordem do texto.
    static let viciosDeFalaCompostos: Set<[String]> = [
        ["então", "assim"], ["assim", "ó"],
    ]

    /// Aplica todas as regras e devolve o que sobreviveu, em ordem de tempo. - Parameters: - sugeridas: o que o modelo propôs.
    /// - trechos: a transcrição, fonte de verdade do texto e do tempo.
    public static func validar(_ sugeridas: [Citacao], contra trechos: [Trecho]) -> [Citacao] {
        guard !trechos.isEmpty else { return [] }

        let indice = trechos.map { (trecho: $0, normalizado: normalizar($0.texto)) }
        var aprovadas: [Citacao] = []
        var trechosUsados: Set<UUID> = []

        for sugerida in sugeridas {
            let limpo = removerVicios(de: sugerida.texto)
            guard estaNaFaixaDeTamanho(limpo) else { continue }
            guard let origem = localizar(limpo, em: indice) else { continue }

            // Uma citação por trecho: duas frases do mesmo parágrafo levariam
            // ao mesmo ponto do áudio e diriam quase a mesma coisa.
            guard !trechosUsados.contains(origem.id) else { continue }
            trechosUsados.insert(origem.id)

            aprovadas.append(
                Citacao(
                    texto: apresentar(limpo),
                    // O falante vem do trecho, não do palpite do modelo.
                    speaker: origem.speaker,
                    // E o tempo é o início real do trecho onde a fala está.
                    start: origem.start
                )
            )

            if aprovadas.count == maximo { break }
        }

        return aprovadas.sorted { ($0.start ?? 0) < ($1.start ?? 0) }
    }

    // MARK: - Localização

    /// Acha o trecho que contém a fala, comparando as duas pontas normalizadas. A comparação ignora acento, pontuação, caixa e espaços repetidos: são diferenças que o
    /// modelo introduz sem alterar o que foi dito. Qualquer coisa além disso — palavra trocada, ordem invertida, frase juntada — é paráfrase, e paráfrase é descartada.
    private static func localizar(
        _ texto: String,
        em indice: [(trecho: Trecho, normalizado: String)]
    ) -> Trecho? {
        let alvo = normalizar(texto)
        guard !alvo.isEmpty else { return nil }
        return indice.first { $0.normalizado.contains(alvo) }?.trecho
    }

    /// Forma canônica para comparar: sem acento, sem pontuação, minúscula e com espaços colapsados.
    static func normalizar(_ texto: String) -> String {
        let semAcento = texto.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        let semPontuacao = semAcento.unicodeScalars.map { escalar -> Character in
            CharacterSet.alphanumerics.contains(escalar) ? Character(escalar) : " "
        }
        return String(semPontuacao)
            .split(separator: " ", omittingEmptySubsequences: true)
            .joined(separator: " ")
    }

    // MARK: - Limpeza

    /// Remove vícios de fala isolados ou em par, preservando o resto palavra por palavra. A remoção é por token inteiro, e não por busca de substring: apagar
    /// "né" como texto solto mutilaria "nenhum", e apagar "ta" quebraria "tarde". Os pares (`viciosDeFalaCompostos`) têm precedência sobre o token único.
    static func removerVicios(de texto: String) -> String {
        let palavras = texto.split(whereSeparator: \.isWhitespace)
        var mantidas: [Substring] = []
        var indice = 0
        while indice < palavras.count {
            let atual = tokenNu(palavras[indice])
            if indice + 1 < palavras.count,
               viciosDeFalaCompostos.contains([atual, tokenNu(palavras[indice + 1])]) {
                indice += 2
                continue
            }
            if !viciosDeFala.contains(atual) {
                mantidas.append(palavras[indice])
            }
            indice += 1
        }
        return mantidas.joined(separator: " ")
    }

    /// Forma de comparação de um token: minúsculo, sem pontuação nas bordas,
    /// **com acento** — o par "então assim" precisa casar como é falado.
    private static func tokenNu(_ palavra: Substring) -> String {
        palavra
            .trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
            .lowercased()
    }

    private static func estaNaFaixaDeTamanho(_ texto: String) -> Bool {
        let palavras = texto.split(whereSeparator: \.isWhitespace).count
        return palavras >= minimoDePalavras && palavras <= maximoDePalavras
    }

    /// Ajustes finais de apresentação: espaços colapsados, primeira letra maiúscula e um ponto final quando a frase termina sem
    /// pontuação. Isto é formatação, não reescrita — nenhuma palavra muda.
    private static func apresentar(_ texto: String) -> String {
        var limpo = texto
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        // Vírgula ou conectivo no começo é resto de uma frase cortada ao meio.
        while let primeiro = limpo.first, ",;:-–—".contains(primeiro) {
            limpo.removeFirst()
            limpo = limpo.trimmingCharacters(in: .whitespaces)
        }

        guard let inicial = limpo.first else { return limpo }
        limpo.replaceSubrange(limpo.startIndex...limpo.startIndex, with: inicial.uppercased())

        if let ultimo = limpo.last, !".!?…".contains(ultimo) {
            limpo.append(".")
        }
        return limpo
    }
}

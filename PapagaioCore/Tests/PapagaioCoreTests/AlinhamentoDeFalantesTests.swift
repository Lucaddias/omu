import Foundation
import Testing
@testable import PapagaioCore

// Testes do alinhamento palavra × segmento de diarização. Puro e sem IO:
// só as regras de overlap e empate delas.

private func palavra(
    _ texto: String, _ inicio: TimeInterval, _ fim: TimeInterval
) -> Palavra {
    Palavra(start: inicio, end: fim, texto: texto)
}

@Test("Palavra dentro de um único segmento herda o falante dele")
func alinhamentoAtribuiFalanteUnico() {
    let palavras = [
        palavra("oi", 0, 1),
        palavra("tudo", 1, 2),
        palavra("bem", 2, 3),
    ]
    let segmentos = [
        SegmentoDeFalante(falanteId: "S1", inicio: 0, fim: 3)
    ]

    let atribuidas = AlinhamentoDeFalantes.atribuir(palavras: palavras, a: segmentos)
    #expect(atribuidas.map(\.falanteAcustico) == ["S1", "S1", "S1"])
}

@Test("Atribuir falante preserva confiança da palavra")
func alinhamentoPreservaConfianca() {
    let palavras = [Palavra(
        start: 0, end: 1, texto: "oi", confianca: 0.73, noSpeechProb: 0.04
    )]
    let segmentos = [SegmentoDeFalante(falanteId: "S1", inicio: 0, fim: 1)]

    let atribuida = AlinhamentoDeFalantes.atribuir(palavras: palavras, a: segmentos)[0]
    #expect(atribuida.falanteAcustico == "S1")
    #expect(atribuida.confianca == 0.73)
    #expect(atribuida.noSpeechProb == 0.04)
}

@Test("Palavra cortada pela fronteira dos segmentos fica desconhecida")
func alinhamentoEmpateTecnicoEUnknown() {
    // A palavra 0,95–1,05 é cortada ao meio por S1 (0–1) e S2 (1–2): overlaps
    // de 0,05 cada. Empate claro — atribuir um falante seria chutar.
    let palavraCortada = palavra("e", 0.95, 1.05)
    let palavras = [palavraCortada]
    let segmentos = [
        SegmentoDeFalante(falanteId: "S1", inicio: 0, fim: 1),
        SegmentoDeFalante(falanteId: "S2", inicio: 1, fim: 2),
    ]

    let atribuidas = AlinhamentoDeFalantes.atribuir(palavras: palavras, a: segmentos)
    #expect(atribuidas[0].falanteAcustico == nil)
}

@Test("Palavra cortada na fronteira de segmentos do mesmo falante costura")
func alinhamentoEmpateTecnicoDoMesmoFalanteCostura() {
    // Mesma fronteira, mas os dois segmentos são S1: o turno foi só dividido em
    // dois pedaços — a costura é segura, sem ambiguidade de falante.
    let palavras = [palavra("e", 0.95, 1.05)]
    let segmentos = [
        SegmentoDeFalante(falanteId: "S1", inicio: 0, fim: 1),
        SegmentoDeFalante(falanteId: "S1", inicio: 1, fim: 2),
    ]

    let atribuidas = AlinhamentoDeFalantes.atribuir(palavras: palavras, a: segmentos)
    #expect(atribuidas[0].falanteAcustico == "S1")
}

@Test("Palavra num buraco grande demais fica desconhecida")
func alinhamentoSemOverlapEUnknown() {
    // Buraco de 3s (palavra a partir de 5, segmento termina em 2): acima da
    // ponte máxima de 2s — é pausa real, sem costura.
    let palavras = [palavra("oi", 5, 5.5)]
    let segmentos = [
        SegmentoDeFalante(falanteId: "S1", inicio: 0, fim: 2)
    ]

    let atribuidas = AlinhamentoDeFalantes.atribuir(palavras: palavras, a: segmentos)
    #expect(atribuidas[0].falanteAcustico == nil)
}

@Test("Palavra de duração zero dentro de um segmento ganha o falante dele")
func alinhamentoDuracaoZeroPontoDentroDeSegmento() {
    // O Whisper emite palavras pontuais (start == end). O overlap é sempre 0 —
    // quem decide é o instante da palavra.
    let palavras = [palavra("e", 1.5, 1.5)]
    let segmentos = [
        SegmentoDeFalante(falanteId: "S1", inicio: 0, fim: 2)
    ]

    let atribuidas = AlinhamentoDeFalantes.atribuir(palavras: palavras, a: segmentos)
    #expect(atribuidas[0].falanteAcustico == "S1")
}

@Test("Palavra de duração zero exatamente na fronteira fica desconhecida")
func alinhamentoDuracaoZeroNaFronteiraEAmbiguo() {
    let palavras = [palavra("e", 1, 1)]
    let segmentos = [
        SegmentoDeFalante(falanteId: "S1", inicio: 0, fim: 1),
        SegmentoDeFalante(falanteId: "S2", inicio: 1, fim: 2),
    ]

    let atribuidas = AlinhamentoDeFalantes.atribuir(palavras: palavras, a: segmentos)
    #expect(atribuidas[0].falanteAcustico == nil)
}

@Test("Palavra num buraco pequeno costura até o segmento contíguo mais próximo")
func alinhamentoPonteDeBuracoPequeno() {
    // O diarizador dividiu o turno de S1 em [0–1] e [1.5–2]; a palavra 1.1–1.3
    // cai no buraco de 0.5s — é continuação da mesma fala.
    let palavras = [palavra("isso", 1.1, 1.3)]
    let segmentos = [
        SegmentoDeFalante(falanteId: "S1", inicio: 0, fim: 1),
        SegmentoDeFalante(falanteId: "S1", inicio: 1.5, fim: 2),
    ]

    let atribuidas = AlinhamentoDeFalantes.atribuir(palavras: palavras, a: segmentos)
    #expect(atribuidas[0].falanteAcustico == "S1")
}

@Test("Buraco perto de segmentos de falantes diferentes segue o mais próximo")
func alinhamentoPonteSegueOMaisProximo() {
    let palavras = [palavra("ai", 1.9, 2.0)]
    let segmentos = [
        SegmentoDeFalante(falanteId: "S1", inicio: 0, fim: 2),
        SegmentoDeFalante(falanteId: "S2", inicio: 3, fim: 4),
    ]

    let atribuidas = AlinhamentoDeFalantes.atribuir(palavras: palavras, a: segmentos)
    #expect(atribuidas[0].falanteAcustico == "S1")
}

@Test("Buraco com segmentos a distâncias parecidas é empate e fica desconhecido")
func alinhamentoPonteEquidistanteEAmbiguo() {
    // 1.35–1.45 fica no meio do buraco: a 0.15s de S1 (que termina em 1.2) e a
    // 0.15s de S2 (que começa em 1.6): distância parecida demais — sem
    // evidência, sem chute.
    let palavras = [palavra("isso", 1.35, 1.45)]
    let segmentos = [
        SegmentoDeFalante(falanteId: "S1", inicio: 0, fim: 1.2),
        SegmentoDeFalante(falanteId: "S2", inicio: 1.6, fim: 2),
    ]

    let atribuidas = AlinhamentoDeFalantes.atribuir(palavras: palavras, a: segmentos)
    #expect(atribuidas[0].falanteAcustico == nil)
}

@Test("Empate a distâncias iguais entre o mesmo falante costura sem ambiguidade")
func alinhamentoPonteEquidistanteDoMesmoFalante() {
    // O turno de S1 foi dividido em [0–1] e [1.6–2]; a palavra 1.2–1.3 fica a
    // 0.3s de ambos os pedaços — mas são o MESMO falante: não é ambiguidade.
    let palavras = [palavra("de", 1.2, 1.3)]
    let segmentos = [
        SegmentoDeFalante(falanteId: "S1", inicio: 0, fim: 1),
        SegmentoDeFalante(falanteId: "S1", inicio: 1.6, fim: 2),
    ]

    let atribuidas = AlinhamentoDeFalantes.atribuir(palavras: palavras, a: segmentos)
    #expect(atribuidas[0].falanteAcustico == "S1")
}

@Test("Palavra de duração zero num buraco pequeno também costura")
func alinhamentoPonteComDuracaoZero() {
    let palavras = [palavra("de", 0.9, 0.9)]
    let segmentos = [
        SegmentoDeFalante(falanteId: "S2", inicio: 0.5, fim: 0.6),
        SegmentoDeFalante(falanteId: "S1", inicio: 1.3, fim: 2),
    ]

    // Instante 0.9 fora de qualquer segmento (0.9 > 0.6 e 0.9 < 1.3); buraco de
    // 0.3s para S2 e 0.4s para S1 → segue S2, o mais próximo (distância 0.3
    // contra 0.4 — não é empate: 0.4 > 0.3 × 1.25).
    let atribuidas = AlinhamentoDeFalantes.atribuir(palavras: palavras, a: segmentos)
    #expect(atribuidas[0].falanteAcustico == "S2")
}

@Test("Buraco entre falantes diferentes longe demais é fronteira de turno, sem costura")
func alinhamentoPonteEntreFalantesLongaFicaDesconhecida() {
    // A resposta começa ~1s depois da pergunta, mas o diarizador só abre o
    // segmento de S2 em 14s. A palavra 11.5–12.0 está a 1,5s do fim de S1 e a
    // 2s do início de S2: costurar com a ponte de 2s colaria o começo da
    // resposta na cauda da pergunta — o bug reportado.
    let palavras = [palavra("sim", 11.5, 12.0)]
    let segmentos = [
        SegmentoDeFalante(falanteId: "S1", inicio: 0, fim: 10),
        SegmentoDeFalante(falanteId: "S2", inicio: 14, fim: 20),
    ]

    let atribuidas = AlinhamentoDeFalantes.atribuir(palavras: palavras, a: segmentos)
    #expect(atribuidas[0].falanteAcustico == nil)
}

@Test("Ponte curta entre falantes diferentes segue o segmento quase colado")
func alinhamentoPonteEntreFalantesCurtaCostura() {
    // Resposta começa 0,2s depois do fim da pergunta e 0,1s antes do
    // segmento dela: o mais próximo é S2, sem empate que justifique chute.
    let palavras = [palavra("sim", 10.4, 10.6)]
    let segmentos = [
        SegmentoDeFalante(falanteId: "S1", inicio: 0, fim: 10.2),
        SegmentoDeFalante(falanteId: "S2", inicio: 10.7, fim: 14),
    ]

    let atribuidas = AlinhamentoDeFalantes.atribuir(palavras: palavras, a: segmentos)
    #expect(atribuidas[0].falanteAcustico == "S2")
}

@Test("Overlap germinal (menos da metade da palavra) fica desconhecido")
func alinhamentoOverlapGerminalFicaDesconhecido() {
    // Palavra de 0,1s; S1 cobre só 0,04s (40%): a franja é imprecisão de
    // timestamp ou de fronteira, não evidência. Fica sem falante para a
    // resolução contextual decidir.
    let palavras = [palavra("é", 1.96, 2.06)]
    let segmentos = [
        SegmentoDeFalante(falanteId: "S1", inicio: 0, fim: 2),
    ]

    let atribuidas = AlinhamentoDeFalantes.atribuir(palavras: palavras, a: segmentos)
    #expect(atribuidas[0].falanteAcustico == nil)
}

@Test("Vencedor cobrindo mais da metade da palavra atribui mesmo na fronteira")
func alinhamentoVencedorComMaisDaMetadeAtribui() {
    // Franja de 0,2s no segmento anterior não incomoda: 0,8s dentro de S2 é
    // evidência clara.
    let palavras = [palavra("resposta", 1.8, 2.8)]
    let segmentos = [
        SegmentoDeFalante(falanteId: "S1", inicio: 0, fim: 2),
        SegmentoDeFalante(falanteId: "S2", inicio: 2, fim: 4),
    ]

    let atribuidas = AlinhamentoDeFalantes.atribuir(palavras: palavras, a: segmentos)
    #expect(atribuidas[0].falanteAcustico == "S2")
}

@Test("Sem segmentos, nenhuma palavra muda")
func alinhamentoSemSegmentosNaoMudaNada() {
    let palavras = [palavra("oi", 0, 1)]
    let atribuidas = AlinhamentoDeFalantes.atribuir(palavras: palavras, a: [])
    #expect(atribuidas == palavras)
}

@Test("Vencedor claro ganha mesmo com segundo colocado distante")
func alinhamentoVencedorClaro() {
    // Overlap com S1 = 1,0; com S2 = 0,1 → 10% do primeiro, longe do limiar
    // de empate (80%).
    let palavras = [palavra("oi", 0, 1)]
    let segmentos = [
        SegmentoDeFalante(falanteId: "S1", inicio: 0, fim: 1),
        SegmentoDeFalante(falanteId: "S2", inicio: 1.8, fim: 2.0),
    ]

    let atribuidas = AlinhamentoDeFalantes.atribuir(palavras: palavras, a: segmentos)
    #expect(atribuidas[0].falanteAcustico == "S1")
}

@Test("Trecho deriva o falante acústico dominante das palavras")
func trechoDerivaFalanteDominante() {
    let trecho = Trecho(
        start: 0, end: 3, texto: "oi tudo bem",
        speaker: Speaker.eu,
        palavras: [
            Palavra(start: 0, end: 1, texto: "oi", falanteAcustico: "S1"),
            Palavra(start: 1, end: 2, texto: "tudo", falanteAcustico: nil),
            Palavra(start: 2, end: 3, texto: "bem", falanteAcustico: "S1"),
        ]
    )
    #expect(trecho.falanteAcusticoDominante == "S1")

    let semDiarizacao = Trecho(
        start: 0, end: 3, texto: "oi",
        speaker: Speaker.eu,
        palavras: [Palavra(start: 0, end: 1, texto: "oi")]
    )
    #expect(semDiarizacao.falanteAcusticoDominante == nil)
}

@Test("Busca linear sem alocação preserva todos os casos limítrofes de empate e fronteira")
func alinhamentoCasosLimitrofesEParidadeComOrdenacao() {
    // Oráculo de referência com a lógica original via `.map/.filter/.sorted`.
    func oraculo(_ palavra: Palavra, _ segmentos: [SegmentoDeFalante]) -> String? {
        let coberturas = segmentos
            .map { (segmento: $0, overlap: AlinhamentoDeFalantes.overlap(palavra, $0)) }
            .filter { $0.overlap > 0 }
            .sorted { $0.overlap > $1.overlap }
        if let primeiro = coberturas.first {
            if let segundo = coberturas.dropFirst().first,
               segundo.overlap >= primeiro.overlap * 0.8,
               segundo.segmento.falanteId != primeiro.segmento.falanteId {
                return nil
            }
            let duracao = palavra.end - palavra.start
            if duracao > 0, primeiro.overlap < duracao / 2 {
                return nil
            }
            return primeiro.segmento.falanteId
        }
        let ponto = palavra.start
        let contidos = segmentos.filter { $0.inicio <= ponto && ponto <= $0.fim }
        if contidos.count == 1 { return contidos[0].falanteId }
        if contidos.count > 1 { return nil }

        let distancias = segmentos
            .map { (segmento: $0, distancia: AlinhamentoDeFalantes.distancia(palavra, $0)) }
            .sorted { $0.distancia < $1.distancia }
        guard let maisProximo = distancias.first,
              maisProximo.distancia <= AlinhamentoDeFalantes.ponteMaxima else {
            return nil
        }
        if let segundo = distancias.dropFirst().first,
           segundo.segmento.falanteId != maisProximo.segmento.falanteId {
            guard maisProximo.distancia <= AlinhamentoDeFalantes.ponteCrossFalante else {
                return nil
            }
            if segundo.distancia <= maisProximo.distancia * 1.25 {
                return nil
            }
        }
        return maisProximo.segmento.falanteId
    }

    // 1) Empate exato em 80% de overlap entre falantes diferentes vs mesmo falante.
    let segs80Diferentes = [
        SegmentoDeFalante(falanteId: "S1", inicio: 0.0, fim: 1.0),
        SegmentoDeFalante(falanteId: "S2", inicio: 1.0, fim: 1.8),
    ]
    // Palavra [0.0, 1.8] cobre 1.0 em S1 e 0.8 em S2 → 0.8 == 1.0 * 0.8 → empate técnico.
    let empate80 = AlinhamentoDeFalantes.atribuir(
        palavras: [palavra("a", 0.0, 1.8)], a: segs80Diferentes
    )[0]
    #expect(empate80.falanteAcustico == nil)

    // Abaixo de 80% (0.79 em S2 vs 1.0 em S1) → atribui S1.
    let semEmpate79 = AlinhamentoDeFalantes.atribuir(
        palavras: [palavra("b", 0.0, 1.79)], a: segs80Diferentes
    )[0]
    #expect(semEmpate79.falanteAcustico == "S1")

    // Empate exato em 80% com o MESMO falante → costura segura.
    let segs80Mesmo = [
        SegmentoDeFalante(falanteId: "S1", inicio: 0.0, fim: 1.0),
        SegmentoDeFalante(falanteId: "S1", inicio: 1.0, fim: 1.8),
    ]
    let mesmoFalante80 = AlinhamentoDeFalantes.atribuir(
        palavras: [palavra("c", 0.0, 1.8)], a: segs80Mesmo
    )[0]
    #expect(mesmoFalante80.falanteAcustico == "S1")

    // 2) Buraco exato em 1,25× (empate) vs > 1,25× (atribui) entre falantes diferentes.
    let segsBuraco = [
        SegmentoDeFalante(falanteId: "S1", inicio: 0.0, fim: 1.0),
        SegmentoDeFalante(falanteId: "S2", inicio: 2.0, fim: 3.0),
    ]
    // Palavra [1.25, 1.6875]: dist(S1) = 0.25, dist(S2) = 0.3125 == 0.25 * 1.25 (exato em IEEE-754) → empate.
    let empate125 = AlinhamentoDeFalantes.atribuir(
        palavras: [palavra("d", 1.25, 1.6875)], a: segsBuraco
    )[0]
    #expect(empate125.falanteAcustico == nil)

    // Palavra [1.3, 1.4]: dist(S1) = 0.3, dist(S2) = 0.6 > 0.3 * 1.25 e 0.3 <= 0.5 → S1.
    let claro125 = AlinhamentoDeFalantes.atribuir(
        palavras: [palavra("e", 1.3, 1.4)], a: segsBuraco
    )[0]
    #expect(claro125.falanteAcustico == "S1")

    // 3) Três segmentos com empates idênticos e palavra de duração zero em fronteira do mesmo falante.
    let segsComplexos = [
        SegmentoDeFalante(falanteId: "S3", inicio: 8.0, fim: 10.0),
        SegmentoDeFalante(falanteId: "S1", inicio: 0.0, fim: 1.0),
        SegmentoDeFalante(falanteId: "S1", inicio: 1.0, fim: 2.0),
        SegmentoDeFalante(falanteId: "S2", inicio: 1.0, fim: 2.0),
        SegmentoDeFalante(falanteId: "S2", inicio: 4.0, fim: 5.0),
        SegmentoDeFalante(falanteId: "S1", inicio: 5.5, fim: 6.5),
    ]
    let palavrasTeste: [Palavra] = [
        palavra("p1", 0.5, 1.5),   // empate 0.5/0.5/0.5 (ordem S1, S1, S2)
        palavra("p2", 1.0, 1.0),   // duração zero na fronteira múltipla
        palavra("p3", 0.5, 0.5),   // duração zero dentro de 1 segmento
        palavra("p4", 2.5, 2.5),   // duração zero em buraco entre falantes
        palavra("p5", 2.3, 2.4),   // buraco curto perto de S1/S2 empatados
        palavra("p6", 5.1, 5.2),   // buraco 0.1 de S2 vs 0.3 de S1
        palavra("p7", 5.2, 5.3),   // buraco 0.2 de S2 vs 0.2 de S1
        palavra("p8", 7.0, 7.2),   // buraco 0.5 de S1 vs 0.8 de S3
        palavra("p9", 11.5, 11.8), // buraco 1.5 de S3 (mesmo falante único por perto, mas 2o é S1 distante)
        palavra("p10", 14.0, 14.5),// buraco > ponteMaxima
        palavra("p11", 9.9, 10.2), // overlap germinal (0.1 / 0.3 < 0.5)
    ]

    let resultado = AlinhamentoDeFalantes.atribuir(palavras: palavrasTeste, a: segsComplexos)
    for (p, obtida) in zip(palavrasTeste, resultado) {
        #expect(obtida.falanteAcustico == oraculo(p, segsComplexos), "divergência em \(p.texto)")
    }

    // Mesma matriz com segmentos invertidos para validar estabilidade de desempate.
    let segsInvertidos = Array(segsComplexos.reversed())
    let resultadoInvertido = AlinhamentoDeFalantes.atribuir(palavras: palavrasTeste, a: segsInvertidos)
    for (p, obtida) in zip(palavrasTeste, resultadoInvertido) {
        #expect(obtida.falanteAcustico == oraculo(p, segsInvertidos), "divergência invertida em \(p.texto)")
    }
}

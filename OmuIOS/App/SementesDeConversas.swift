#if DEBUG
import AVFoundation
import Foundation
import PapagaioCore

/// Conversas prontas para testes de interface, capturas e medição. Os nomes e
/// as falas são inventados.
enum SementesDeConversas {
    @MainActor @discardableResult
    static func plantar(
        _ semente: AmbienteOmuIOS.Semente,
        em repositorio: SwiftDataRepository,
        armazenamento: Armazenamento,
        espaco: EspacoID,
        defaults: UserDefaults,
        agora: Date = .now
    ) async throws -> [Arquivo] {
        switch semente {
        case .vazia:
            return []
        case .padrao:
            let arquivos = padrao(espaco: espaco, agora: agora)
            for arquivo in arquivos {
                try await repositorio.salvar(arquivo)
                if arquivo.duracao <= 200, !arquivo.semAudio {
                    try gravarVozSintetica(de: arquivo, em: armazenamento)
                }
            }
            defaults.set(["Clientes", "Faculdade", "Time"], forKey: "pastasDaBiblioteca")
            let pastas = [0: "Time", 1: "Clientes", 3: "Faculdade", 5: "Clientes", 6: "Time", 8: "Faculdade"]
            for (indice, pasta) in pastas where arquivos.indices.contains(indice) {
                defaults.set(pasta, forKey: "arquivoPasta.\(arquivos[indice].id.rawValue.uuidString)")
            }
            return arquivos
        case .grande:
            let arquivos = grande(espaco: espaco, agora: agora, quantidade: 300, trechosPorConversa: 120)
            for arquivo in arquivos { try await repositorio.salvar(arquivo) }
            return arquivos
        }
    }

    // MARK: - Biblioteca padrão

    private static func padrao(espaco: EspacoID, agora: Date) -> [Arquivo] {
        let calendario = Calendar.current
        func ha(dias: Int, hora: Int, minuto: Int) -> Date {
            let dia = calendario.date(byAdding: .day, value: -dias, to: agora) ?? agora
            let data = calendario.date(bySettingHour: hora, minute: minuto, second: 0, of: dia) ?? dia
            return min(data, agora.addingTimeInterval(-60))
        }

        var lista: [Arquivo] = []
        func acrescentar(
            _ titulo: String,
            em data: Date,
            duracao: TimeInterval,
            falas: [(String, String)] = [],
            resumo: Resumo? = nil,
            notas: [NotaDaConversa] = [],
            manual: Bool = false,
            semAudio: Bool = false,
            importado: Bool = false
        ) {
            let id = ArquivoID()
            lista.append(Arquivo(
                id: id,
                titulo: titulo,
                criadoEm: data,
                duracao: duracao,
                pastaRelativa: semAudio ? "" : Armazenamento.caminhoRelativo(id: id.rawValue),
                espaco: espaco,
                trechos: trechos(falas, duracao: duracao),
                notas: notas,
                resumo: resumo,
                engineTranscricao: falas.isEmpty ? nil : TranscricaoApple.identificador,
                engineResumo: resumo == nil ? nil : NuvemPrivadaEngine.identificador,
                importadoEm: importado ? data : nil,
                tituloManual: manual ? true : nil
            ))
        }

        acrescentar(
            "Gravação de hoje",
            em: agora.addingTimeInterval(-40 * 60),
            duracao: 96,
            falas: falasDoLancamento,
            resumo: resumoDoLancamento,
            notas: [
                NotaDaConversa(texto: "Conferir com a Marina se o texto da loja já foi revisado", start: 21),
                NotaDaConversa(texto: "Prazo final: sexta, 18h", start: 58, critica: true),
                NotaDaConversa(texto: "", start: 80, tipo: .marcador),
            ]
        )
        acrescentar(
            "Reunião com a Padaria Aurora",
            em: ha(dias: 0, hora: 9, minuto: 5),
            duracao: 132,
            falas: falasDaPadaria,
            resumo: resumoDaPadaria,
            manual: true
        )
        acrescentar(
            "Gravação de 14:20",
            em: ha(dias: 1, hora: 14, minuto: 20),
            duracao: 74,
            falas: falasDoMedico
        )
        acrescentar(
            "Aula de Compiladores: análise sintática",
            em: ha(dias: 1, hora: 10, minuto: 0),
            duracao: 5_412,
            falas: falasDaAula,
            resumo: resumoDaAula,
            notas: [NotaDaConversa(texto: "Cai na prova: tabela LL(1)", start: 1_320)],
            manual: true
        )
        acrescentar("Gravação de 08:12", em: ha(dias: 2, hora: 8, minuto: 12), duracao: 48)
        acrescentar(
            "Entrevista com usuária: Dona Célia",
            em: ha(dias: 4, hora: 16, minuto: 45),
            duracao: 1_864,
            falas: falasDaEntrevista,
            resumo: resumoDaEntrevista,
            manual: true
        )
        acrescentar(
            "Retrospectiva da sprint 12",
            em: ha(dias: 5, hora: 11, minuto: 30),
            duracao: 2_710,
            falas: falasDaRetro,
            resumo: resumoDaRetro
        )
        acrescentar(
            "Ideias para o podcast",
            em: ha(dias: 12, hora: 21, minuto: 10),
            duracao: 640,
            falas: falasDoPodcast,
            manual: true
        )
        acrescentar(
            "Orientação do TCC",
            em: ha(dias: 18, hora: 13, minuto: 0),
            duracao: 2_205,
            falas: falasDoTCC,
            resumo: resumoDoTCC,
            semAudio: true
        )
        acrescentar(
            "Áudio do WhatsApp: tia Regina",
            em: ha(dias: 41, hora: 19, minuto: 33),
            duracao: 187,
            falas: falasDaTia,
            manual: true,
            importado: true
        )
        acrescentar(
            "Planejamento do semestre",
            em: ha(dias: 75, hora: 9, minuto: 40),
            duracao: 3_120,
            falas: falasDaRetro,
            resumo: resumoDaRetro,
            manual: true
        )
        acrescentar(
            "Visita ao espaço de eventos",
            em: ha(dias: 400, hora: 15, minuto: 15),
            duracao: 905,
            falas: falasDoPodcast
        )
        return lista
    }

    // MARK: - Biblioteca grande

    static func grande(
        espaco: EspacoID,
        agora: Date,
        quantidade: Int,
        trechosPorConversa: Int
    ) -> [Arquivo] {
        let bases = [falasDoLancamento, falasDaPadaria, falasDaAula, falasDaEntrevista, falasDaRetro, falasDoTCC]
        let resumos: [Resumo?] = [resumoDoLancamento, resumoDaPadaria, nil, resumoDaEntrevista, resumoDaRetro, resumoDoTCC]
        return (0..<quantidade).map { indice in
            let base = bases[indice % bases.count]
            let falas = (0..<trechosPorConversa).map { base[$0 % base.count] }
            let id = ArquivoID()
            let resumo = resumos[indice % resumos.count].map {
                Resumo(
                    titulo: "\($0.titulo) nº \(indice + 1)", visaoGeral: $0.visaoGeral,
                    temas: $0.temas, citacoes: $0.citacoes, proximosPassos: $0.proximosPassos
                )
            }
            return Arquivo(
                id: id,
                titulo: "Conversa \(indice + 1)",
                criadoEm: agora.addingTimeInterval(-Double(indice) * 7 * 3_600),
                duracao: Double(trechosPorConversa) * 14,
                pastaRelativa: Armazenamento.caminhoRelativo(id: id.rawValue),
                espaco: espaco,
                trechos: trechos(falas, duracao: Double(trechosPorConversa) * 14),
                notas: indice % 5 == 0 ? [NotaDaConversa(texto: "Voltar aqui depois", start: 30)] : [],
                resumo: resumo,
                engineTranscricao: TranscricaoApple.identificador,
                engineResumo: resumo == nil ? nil : NuvemPrivadaEngine.identificador
            )
        }
    }

    // MARK: - Montagem

    /// Distribui as falas na duração, com tempo próprio por palavra e a voz
    /// de cada uma, como a transcrição com separação de vozes entrega.
    static func trechos(_ falas: [(String, String)], duracao: TimeInterval) -> [Trecho] {
        guard !falas.isEmpty else { return [] }
        let totalDePalavras = falas.reduce(0) { $0 + $1.1.split(separator: " ").count }
        let porPalavra = duracao / Double(max(1, totalDePalavras) + falas.count)
        var cursor: TimeInterval = 0
        return falas.map { voz, texto in
            let inicio = cursor
            let palavras = texto.split(separator: " ").map { palavra -> Palavra in
                defer { cursor += porPalavra }
                return Palavra(
                    start: cursor, end: cursor + porPalavra * 0.92,
                    texto: String(palavra), confianca: 0.94, falanteAcustico: voz
                )
            }
            let fim = cursor
            cursor += porPalavra
            return Trecho(start: inicio, end: fim, texto: texto, speaker: Speaker.eu, palavras: palavras)
        }
    }

    /// WAV mono de 16 kHz com "sílabas" moduladas nos trechos falados e
    /// silêncio nas pausas: dá para tocar, medir a onda e navegar.
    static func gravarVozSintetica(de arquivo: Arquivo, em armazenamento: Armazenamento) throws {
        let url = try armazenamento.criarArquivoDeAudio(
            id: arquivo.id.rawValue, nome: Armazenamento.Nome.microfone
        )
        try gravarVozSintetica(em: url, duracao: arquivo.duracao) { tempo in
            arquivo.trechos.isEmpty || arquivo.trechos.contains { $0.start <= tempo && tempo < $0.end }
        }
    }

    static func gravarVozSintetica(
        em url: URL, duracao: TimeInterval, falando: (TimeInterval) -> Bool = { _ in true }
    ) throws {
        let arquivo = try AVAudioFile(
            forWriting: url, settings: Voz.formato.settings, commonFormat: .pcmFormatInt16, interleaved: true
        )
        let total = Int((duracao / Voz.bloco).rounded(.up))
        for indice in 0..<total {
            let tempo = Double(indice) * Voz.bloco
            try arquivo.write(from: falando(tempo) ? Voz.fala[(indice * 7 + indice / 5) % Voz.fala.count] : Voz.silencio)
        }
    }

    /// Quartos de segundo prontos, em alturas diferentes. Calcular amostra
    /// por amostra deixaria cada teste segundos mais lento.
    private enum Voz {
        static let bloco = 0.25
        static let formato = AVAudioFormat(
            commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: true
        )!
        nonisolated(unsafe) static let silencio = buffer(volume: 0)
        nonisolated(unsafe) static let fala = [0.35, 0.55, 0.8, 1, 0.65, 0.45].map(buffer(volume:))

        private static func buffer(volume: Double) -> AVAudioPCMBuffer {
            let quadros = AVAudioFrameCount(formato.sampleRate * bloco)
            let buffer = AVAudioPCMBuffer(pcmFormat: formato, frameCapacity: quadros)!
            buffer.frameLength = quadros
            let canal = buffer.int16ChannelData![0]
            for i in 0..<Int(quadros) {
                let t = Double(i) / formato.sampleRate
                let silaba = pow(sin(.pi * t / bloco), 1.4)
                let onda = sin(2 * .pi * 176 * t) * 0.6 + sin(2 * .pi * 352 * t) * 0.25 + sin(2 * .pi * 704 * t) * 0.15
                canal[i] = Int16(onda * silaba * volume * 9_000)
            }
            return buffer
        }
    }
}

// MARK: - Textos

private let falasDoLancamento: [(String, String)] = [
    ("S1", "Bom dia, pessoal. Hoje a gente precisa fechar o que falta para o lançamento da versão nova."),
    ("S2", "Do meu lado, a tela de abertura ficou pronta ontem e já está no teste interno."),
    ("S1", "Ótimo. E o texto da loja, quem está com ele?"),
    ("S2", "A Marina escreveu, falta só revisar. Ela me prometeu para hoje à tarde."),
    ("S3", "Eu fecho as capturas de tela assim que o texto estiver aprovado, porque a legenda depende dele."),
    ("S1", "Combinado. Então o prazo de tudo é sexta, às seis da tarde. Depois disso não entra mais nada."),
    ("S2", "Só um risco: se a revisão da loja demorar mais de um dia, a gente perde a janela de segunda."),
    ("S1", "Por isso eu quero enviar na sexta mesmo. O Bruno cuida do envio e me avisa quando estiver em revisão."),
    ("S3", "Fechado. Eu aviso no grupo quando as capturas estiverem prontas."),
]

private let resumoDoLancamento = Resumo(
    titulo: "Fechamento do lançamento da versão nova",
    visaoGeral: "O time revisou o que falta para lançar a versão nova. A tela de abertura está pronta e em teste interno. O texto da loja depende da revisão da Marina e as capturas dependem do texto. O envio para a loja ficou para sexta, às 18h.",
    temas: [
        Tema(titulo: "Texto da loja", detalhe: "Escrito pela Marina; falta a revisão, prometida para hoje à tarde."),
        Tema(titulo: "Capturas de tela", detalhe: "Só podem ser fechadas depois do texto, porque as legendas dependem dele."),
        Tema(titulo: "Risco de atraso", detalhe: "Se a loja demorar mais de um dia para revisar, a janela de segunda se perde."),
    ],
    citacoes: [
        Citacao(texto: "O prazo de tudo é sexta, às seis da tarde.", speaker: "S1", start: 50),
        Citacao(texto: "Se a revisão da loja demorar mais de um dia, a gente perde a janela de segunda.", speaker: "S2", start: 62),
    ],
    proximosPassos: [
        ProximoPasso(descricao: "Revisar o texto da loja", responsavel: "Marina"),
        ProximoPasso(descricao: "Fechar as capturas de tela depois do texto aprovado"),
        ProximoPasso(descricao: "Enviar a versão para a loja na sexta e avisar quando entrar em revisão", responsavel: "Bruno"),
    ]
)

private let falasDaPadaria: [(String, String)] = [
    ("S1", "Obrigado por receber a gente. Queria entender como vocês controlam os pedidos hoje."),
    ("S2", "Hoje é tudo no caderno. Quando enche de encomenda, alguém sempre esquece de anotar o horário da retirada."),
    ("S1", "E isso acontece com que frequência?"),
    ("S2", "Toda semana. No Natal passado foram onze bolos na mesma hora e só um forno funcionando."),
    ("S1", "O que ajudaria mais: um aviso antes da retirada ou um limite de pedidos por horário?"),
    ("S2", "O limite por horário. Se eu souber que lotou, eu já ofereço outro horário para o cliente."),
    ("S1", "Perfeito. A gente traz um protótipo na semana que vem para você testar no balcão."),
]

private let resumoDaPadaria = Resumo(
    titulo: "Reunião com a Padaria Aurora",
    visaoGeral: "A padaria controla encomendas num caderno e toda semana esquece horários de retirada. O maior problema é concentrar pedidos na mesma hora. A cliente prefere um limite de pedidos por horário a um aviso de retirada.",
    temas: [
        Tema(titulo: "Controle atual", detalhe: "Caderno no balcão, sem conferência de horário."),
        Tema(titulo: "Pico de Natal", detalhe: "Onze bolos marcados para a mesma hora com um único forno."),
    ],
    citacoes: [Citacao(texto: "Se eu souber que lotou, eu já ofereço outro horário para o cliente.", speaker: "S2", start: 98)],
    proximosPassos: [ProximoPasso(descricao: "Levar um protótipo para teste no balcão na semana que vem")]
)

private let falasDoMedico: [(String, String)] = [
    ("S1", "Então o exame veio bom, só a vitamina D que está um pouco baixa."),
    ("S2", "Preciso tomar alguma coisa?"),
    ("S1", "Uma cápsula por semana, por oito semanas. E vinte minutos de sol de manhã, sem pressa."),
    ("S2", "E eu volto quando?"),
    ("S1", "Daqui a três meses a gente repete o exame."),
]

private let falasDaAula: [(String, String)] = [
    ("S1", "Na aula passada a gente viu gramáticas livres de contexto. Hoje o assunto é análise sintática descendente."),
    ("S1", "A ideia é simples: a partir do símbolo inicial, escolher a produção certa olhando só o próximo token."),
    ("S2", "Professor, e quando duas produções começam com o mesmo token?"),
    ("S1", "Aí a gramática não é LL um. A saída mais comum é fatorar à esquerda."),
    ("S1", "Montem a tabela com os conjuntos first e follow. Quem errar o follow erra a tabela inteira."),
    ("S2", "Isso cai na prova?"),
    ("S1", "Cai. E cai pedindo a tabela completa, não só o conjunto."),
]

private let resumoDaAula = Resumo(
    titulo: "Aula de Compiladores: análise sintática",
    visaoGeral: "Introdução à análise sintática descendente: escolha de produções pelo próximo token, conflito quando duas produções começam igual, fatoração à esquerda e construção da tabela LL(1) com os conjuntos first e follow.",
    temas: [
        Tema(titulo: "Tabela LL(1)", detalhe: "Construída com first e follow; um erro no follow compromete a tabela inteira."),
        Tema(titulo: "Fatoração à esquerda", detalhe: "Resolve produções que começam com o mesmo token."),
    ],
    proximosPassos: [ProximoPasso(descricao: "Praticar a montagem da tabela completa para a prova")]
)

private let falasDaEntrevista: [(String, String)] = [
    ("S1", "Dona Célia, me conta como a senhora usa o celular no dia a dia."),
    ("S2", "Uso mais para falar com meus netos. Áudio, porque digitar me cansa a vista."),
    ("S1", "E quando a senhora precisa lembrar de alguma coisa que combinaram?"),
    ("S2", "Aí é que está. Eu escuto o áudio de novo, inteiro, até achar a parte que eu queria."),
    ("S1", "O que seria perfeito para a senhora?"),
    ("S2", "Que ele me mostrasse só o pedaço em que falaram o dia e a hora."),
]

private let resumoDaEntrevista = Resumo(
    titulo: "Entrevista com usuária: Dona Célia",
    visaoGeral: "Dona Célia prefere áudio porque digitar cansa a vista. Para achar uma combinação, ela escuta o áudio inteiro de novo. O ideal seria ver só o trecho com dia e hora.",
    temas: [Tema(titulo: "Reencontrar informação", detalhe: "Reouvir o áudio inteiro é a maior dor.")],
    citacoes: [Citacao(texto: "Que ele me mostrasse só o pedaço em que falaram o dia e a hora.", speaker: "S2", start: 1_610)]
)

private let falasDaRetro: [(String, String)] = [
    ("S1", "Vamos começar pelo que funcionou. A divisão por frentes deixou a semana bem mais leve."),
    ("S2", "Concordo. Mas a revisão de código atrasou, porque todo mundo deixou para sexta."),
    ("S3", "A gente podia combinar revisão até o meio-dia do dia seguinte."),
    ("S1", "Boa. Vale a partir de segunda. E eu quero testes no iPhone pequeno antes de cada entrega."),
    ("S2", "Eu cuido disso."),
]

private let resumoDaRetro = Resumo(
    titulo: "Retrospectiva da sprint 12",
    visaoGeral: "Dividir o trabalho por frentes deixou a semana mais leve. As revisões de código atrasaram por se acumularem na sexta. O time combinou revisar até o meio-dia do dia seguinte e testar no iPhone pequeno antes de cada entrega.",
    temas: [Tema(titulo: "Revisão de código", detalhe: "Novo combinado: até o meio-dia do dia seguinte.")],
    proximosPassos: [ProximoPasso(descricao: "Testar no iPhone pequeno antes de cada entrega", responsavel: "Rafa")]
)

private let falasDoPodcast: [(String, String)] = [
    ("S1", "Ideia para o primeiro episódio: como cada pessoa do time aprendeu a programar."),
    ("S1", "Segundo episódio, os erros que a gente cometeu no primeiro projeto. Precisa ser curto, vinte minutos."),
    ("S1", "E no final de cada um, uma dica de ferramenta. Nada de propaganda."),
]

private let falasDoTCC: [(String, String)] = [
    ("S1", "O capítulo de trabalhos relacionados está bom, mas falta comparar os métodos numa tabela."),
    ("S2", "Eu coloco as métricas de cada artigo?"),
    ("S1", "Coloca, com a base de dados usada. Sem isso os números não são comparáveis."),
    ("S2", "Mando a versão nova até dia quinze."),
]

private let resumoDoTCC = Resumo(
    titulo: "Orientação do TCC",
    visaoGeral: "O capítulo de trabalhos relacionados foi aprovado com um pedido: uma tabela comparando métodos, métricas e bases de dados. A nova versão sai até o dia 15.",
    proximosPassos: [ProximoPasso(descricao: "Enviar a versão com a tabela comparativa até o dia 15")]
)

private let falasDaTia: [(String, String)] = [
    ("S1", "Oi, meu amor, é a tia Regina. O almoço de domingo mudou para uma hora, tá?"),
    ("S1", "Traz a sobremesa, mas nada com amendoim, que o Pedrinho tem alergia."),
]
#endif

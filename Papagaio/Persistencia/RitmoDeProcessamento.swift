import Foundation

/// A média recente da razão entre tempo de processamento e duração do áudio calibra a previsão para
/// carga, temperatura, chip e modelo residente.
enum RitmoDeProcessamento {
    private static let chave = "ritmoDeProcessamento.amostras"

    /// Quantas execuções entram na média. Cinco equilibra os dois.
    private static let amostrasConsideradas = 5

    /// Palpite inicial, para a primeira conversa de todas. Vale só para a primeira execução; da segunda em
    /// diante manda a medição.
    private static let razaoInicial: Double = 0.25

    /// Piso de tempo, para áudios curtos. Sem o piso, um áudio de 20 segundos prometeria terminar em 20 e
    /// ficaria travado em 95% durante um minuto.
    private static let pisoEmSegundos: TimeInterval = 45

    /// Tempo provável, em segundos, para processar um áudio desta duração.
    static func estimativa(paraAudioDe duracao: TimeInterval) -> TimeInterval {
        max(pisoEmSegundos, duracao * razaoMedia)
    }

    /// Guarda o resultado de uma execução concluída.
    static func registrar(decorrido: TimeInterval, paraAudioDe duracao: TimeInterval) {
        guard duracao > 0, decorrido > 0 else { return }

        // Descarta absurdos: uma execução interrompida e retomada, ou o Mac
        // dormindo no meio, produz razões que não descrevem máquina nenhuma.
        let razao = decorrido / duracao
        guard razao > 0.05, razao < 20 else { return }

        var amostras = UserDefaults.standard.array(forKey: chave) as? [Double] ?? []
        amostras.append(razao)
        if amostras.count > amostrasConsideradas {
            amostras.removeFirst(amostras.count - amostrasConsideradas)
        }
        UserDefaults.standard.set(amostras, forKey: chave)
    }

    /// Razão média medida, ou o palpite inicial enquanto não há histórico.
    static var razaoMedia: Double {
        let amostras = UserDefaults.standard.array(forKey: chave) as? [Double] ?? []
        guard !amostras.isEmpty else { return razaoInicial }
        return amostras.reduce(0, +) / Double(amostras.count)
    }
}

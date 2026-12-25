import Foundation

/// Tempo escrito para gente ler, ver correr ou ouvir pelo VoiceOver.
enum FormatadorDeTempoIOS {
    private static func partes(_ segundos: TimeInterval) -> (horas: Int, minutos: Int, segundos: Int) {
        // `Int(.nan)` e `Int(.infinity)` encerram o processo.
        let total = segundos.isFinite ? Int(min(max(0, segundos), 359_999)) : 0
        return (total / 3_600, (total % 3_600) / 60, total % 60)
    }

    /// Relógio que corre: "01:05", "1:01:01". Para o player e a gravação.
    static func relogio(_ segundos: TimeInterval) -> String {
        let (h, m, s) = partes(segundos)
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
    }

    /// Duração de uma conversa: "48 s", "1 min 36 s", "12 min", "1 h 30 min".
    /// Nunca parece um horário.
    static func duracao(_ segundos: TimeInterval) -> String {
        let (h, m, s) = partes(segundos)
        if h > 0 { return m > 0 ? "\(h) h \(m) min" : "\(h) h" }
        if m >= 10 || (m > 0 && s == 0) { return "\(m) min" }
        if m > 0 { return "\(m) min \(s) s" }
        return "\(s) s"
    }

    /// "1 minuto e 5 segundos": para o VoiceOver.
    static func falado(_ segundos: TimeInterval) -> String {
        let (h, m, s) = partes(segundos)
        var partes: [String] = []
        if h > 0 { partes.append(h == 1 ? "1 hora" : "\(h) horas") }
        if m > 0 { partes.append(m == 1 ? "1 minuto" : "\(m) minutos") }
        if s > 0 || partes.isEmpty { partes.append(s == 1 ? "1 segundo" : "\(s) segundos") }
        return partes.formatted(.list(type: .and).locale(locale))
    }

    /// "14:20".
    static func hora(_ data: Date) -> String {
        data.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(locale))
    }

    /// "Hoje, 14:20", "Ontem, 9:05", "Terça, 15 de dezembro, 14:20",
    /// "3 de março de 2025, 14:20".
    static func dataComHora(_ data: Date, agora: Date = .now, calendario: Calendar = .current) -> String {
        "\(dia(data, agora: agora, calendario: calendario)), \(hora(data))"
    }

    static func dia(_ data: Date, agora: Date = .now, calendario: Calendar = .current) -> String {
        if calendario.isDate(data, inSameDayAs: agora) { return "Hoje" }
        if let ontem = calendario.date(byAdding: .day, value: -1, to: agora),
           calendario.isDate(data, inSameDayAs: ontem) { return "Ontem" }
        let mesmoAno = calendario.isDate(data, equalTo: agora, toGranularity: .year)
        let texto = mesmoAno
            ? data.formatted(.dateTime.weekday(.abbreviated).day().month(.wide).locale(locale))
            : data.formatted(.dateTime.day().month(.wide).year().locale(locale))
        return texto.prefix(1).uppercased(with: locale) + texto.dropFirst()
    }

    /// O app ainda só existe em português; o formato acompanha o texto.
    private static let locale = Locale(identifier: "pt_BR")
}

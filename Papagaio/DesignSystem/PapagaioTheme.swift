import AppKit
import SwiftUI

/// Cor que troca sozinha entre claro e escuro. O app inteiro era travado em `.preferredColorScheme(.light)`
/// porque as cores eram valores RGB fixos.
private func corAdaptativa(
    claro: (Double, Double, Double),
    escuro: (Double, Double, Double)
) -> Color {
    Color(nsColor: NSColor(name: nil) { aparencia in
        let ehEscuro = aparencia.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let (r, g, b) = ehEscuro ? escuro : claro
        return NSColor(srgbRed: r, green: g, blue: b, alpha: 1)
    })
}

/// Tokens visuais compartilhados por todas as telas. Os valores abaixo são a única fonte — quem precisar
/// de um número novo acrescenta aqui em vez de escrever o literal na view.
enum PapagaioTema {
    // MARK: - Cores

    static let fundo = corAdaptativa(
        claro: (0.980, 0.976, 0.969),
        escuro: (0.086, 0.080, 0.075)
    )
    static let superficie = corAdaptativa(
        claro: (1.000, 1.000, 1.000),
        escuro: (0.137, 0.129, 0.122)
    )
    static let superficieSuave = corAdaptativa(
        claro: (0.949, 0.945, 0.937),
        escuro: (0.196, 0.184, 0.176)
    )
    static let texto = corAdaptativa(
        claro: (0.125, 0.118, 0.114),
        escuro: (0.960, 0.953, 0.945)
    )
    static let textoSecundario = corAdaptativa(
        claro: (0.385, 0.331, 0.306),
        escuro: (0.706, 0.671, 0.647)
    )
    static let borda = corAdaptativa(
        claro: (0.910, 0.796, 0.761),
        escuro: (0.286, 0.247, 0.227)
    )

    /// Coral da identidade. Só para superfícies e traços — nunca atrás de texto branco: a razão de
    /// contraste dá 2,3:1, abaixo do mínimo de 4,5:1. Texto sobre destaque usa `destaqueEscuro`.
    static let destaque = corAdaptativa(
        claro: (1.000, 0.537, 0.392),
        escuro: (1.000, 0.576, 0.435)
    )
    /// Variante legível para texto e símbolos sobre o fundo.
    static let destaqueEscuro = corAdaptativa(
        claro: (0.663, 0.278, 0.161),
        escuro: (1.000, 0.678, 0.549)
    )

    static let sucesso = corAdaptativa(
        claro: (0.207, 0.485, 0.329),
        escuro: (0.400, 0.749, 0.545)
    )
    static let perigo = corAdaptativa(
        claro: (0.730, 0.176, 0.176),
        escuro: (0.902, 0.412, 0.396)
    )

    // MARK: - Espaçamento

    /// Escala de 4 em 4. Todo `spacing:` e `padding:` sai daqui.
    enum Espaco {
        /// 4 — separação entre rótulo e valor.
        static let minimo: CGFloat = 4
        /// 8 — itens muito ligados.
        static let curto: CGFloat = 8
        /// 12 — dentro de um controle ou linha.
        static let medio: CGFloat = 12
    }

    // MARK: - Altura de controles

    /// Antes existiam catorze alturas (24, 28, 30, 32, 34, 36, 38, 40, 42, 46…).
    /// Três bastam, e é o que mantém botão, campo e menu alinhados numa linha.
    enum Altura {
        static let padrao: CGFloat = 36
    }

    static let raioDeControle: CGFloat = 8
}

/// Leitura de data digitada, compartilhada por todo campo que aceita texto. Aceita o que a pessoa costuma
/// escrever: 15/08/2026, 15-08-2026, 15082026, 15/08/26 e 15/08 (assume o ano corrente).
enum DataDigitada {
    private static var mesVemAntesDoDia: Bool {
        let formato = DateFormatter.dateFormat(
            fromTemplate: "yMd",
            options: 0,
            locale: LocalizacaoDoApp.localeAtual
        ) ?? "dd/MM/yyyy"
        let indiceDoMes = formato.firstIndex(of: "M") ?? formato.endIndex
        let indiceDoDia = formato.firstIndex(of: "d") ?? formato.endIndex
        return indiceDoMes < indiceDoDia
    }

    private static var formatos: [(padrao: String, semAno: Bool)] {
        let prefixo = mesVemAntesDoDia ? "MM/dd" : "dd/MM"
        let compactado = mesVemAntesDoDia ? "MMddyyyy" : "ddMMyyyy"
        return [
            ("\(prefixo)/yyyy", false),
            (prefixo.replacingOccurrences(of: "/", with: "-") + "-yyyy", false),
            (compactado, false),
            ("\(prefixo)/yy", false),
            (prefixo.replacingOccurrences(of: "/", with: "-") + "-yy", false),
            (prefixo, true),
        ]
    }

    static var exemploDeFormato: String {
        mesVemAntesDoDia ? "mm/dd/yyyy" : "dd/mm/yyyy"
    }

    /// Um formatador só, reconfigurado a cada leitura. Antes cada chamada
    /// criava um `DateFormatter` novo — e ele é notoriamente caro de construir.
    private static let formatador: DateFormatter = {
        let f = DateFormatter()
        f.locale = LocalizacaoDoApp.localeAtual
        f.calendar = .autoupdatingCurrent
        return f
    }()

    /// - Parameter anterior: a data que o campo tinha. A digitação só informa o dia; hora e minuto vêm
    /// daqui, para que confirmar o campo não transforme 14:32 em 00:00.
    static func lendo(_ texto: String, preservandoHoraDe anterior: Date? = nil) -> Date? {
        let limpo = texto.trimmingCharacters(in: .whitespaces)
        guard !limpo.isEmpty else { return nil }
        let calendario = Calendar.autoupdatingCurrent

        for formato in formatos {
            formatador.locale = LocalizacaoDoApp.localeAtual
            formatador.calendar = .autoupdatingCurrent
            formatador.dateFormat = formato.padrao
            guard let lida = formatador.date(from: limpo) else { continue }

            // Os números lidos têm de ser os digitados, e um ano de quatro dígitos tem de ter quatro
            // dígitos — senão a tentativa segue para o próximo formato (`yy` soma o século).
            guard numeros(em: formatador.string(from: lida)) == numeros(em: limpo) else { continue }
            if !formato.semAno, formato.padrao.contains("yyyy"),
               calendario.component(.year, from: lida) < 1000 {
                continue
            }

            var partes = calendario.dateComponents([.day, .month, .year], from: lida)
            // Uma data sem ano cai no ano de referência do formatador; joga
            // para o ano corrente, preservando a ordem que a região usa.
            if formato.semAno {
                partes.year = calendario.component(.year, from: Date())
            }
            if let anterior {
                let hora = calendario.dateComponents([.hour, .minute, .second], from: anterior)
                partes.hour = hora.hour
                partes.minute = hora.minute
                partes.second = hora.second
            }
            guard let data = calendario.date(from: partes) else { continue }
            // 29/02 sem ano num ano não bissexto viraria 01/03.
            let conferida = calendario.dateComponents([.day, .month], from: data)
            guard conferida.day == partes.day, conferida.month == partes.month else { continue }
            return data
        }

        return nil
    }

    /// Os grupos de dígitos do texto, como números: "01/02/2026" e "1/2/2026" são a mesma digitação.
    private static func numeros(em texto: String) -> [Int] {
        texto.split { !$0.isNumber }.compactMap { Int($0) }
    }

    static func texto(de data: Date) -> String {
        data.formatted(.dateTime.day(.twoDigits).month(.twoDigits).year())
    }

    /// Data e hora da conversa na ordem e no relógio da região do sistema. Mês por extenso ocupava três
    /// vezes mais largura, empurrava o rodapé do cartão para uma segunda linha e desalinhava a fileira.
    static func textoComHora(de data: Date) -> String {
        data.formatted(.dateTime.day(.twoDigits).month(.twoDigits).year().hour().minute())
    }
}

enum EstiloDoStatus {
    case destaque
    case sucesso
    case aviso
    case erro
    case neutro
}

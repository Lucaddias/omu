import SwiftUI
import UIKit

/// Cor adaptativa equivalente à paleta do macOS (`PapagaioTheme.swift`),
/// respondendo automaticamente ao modo claro e escuro no iOS/iPadOS.
private func corAdaptativa(
    claro: (CGFloat, CGFloat, CGFloat),
    escuro: (CGFloat, CGFloat, CGFloat)
) -> Color {
    Color(uiColor: UIColor { traits in
        let (r, g, b) = traits.userInterfaceStyle == .dark ? escuro : claro
        return UIColor(red: r, green: g, blue: b, alpha: 1)
    })
}

/// Tokens visuais do Ōmu para iOS — mesma identidade quente do macOS.
enum OmuIOSTema {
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

    static let destaque = corAdaptativa(
        claro: (1.000, 0.537, 0.392),
        escuro: (1.000, 0.576, 0.435)
    )
    static let destaqueEscuro = corAdaptativa(
        claro: (0.663, 0.278, 0.161),
        escuro: (1.000, 0.678, 0.549)
    )
    static let destaqueSuave = corAdaptativa(
        claro: (0.992, 0.882, 0.847),
        escuro: (0.247, 0.169, 0.137)
    )

    static let sucesso = corAdaptativa(
        claro: (0.207, 0.485, 0.329),
        escuro: (0.400, 0.749, 0.545)
    )
    static let aviso = corAdaptativa(
        claro: (0.733, 0.435, 0.078),
        escuro: (0.925, 0.667, 0.286)
    )
    static let perigo = corAdaptativa(
        claro: (0.730, 0.176, 0.176),
        escuro: (0.902, 0.412, 0.396)
    )

    static let amarelo = corAdaptativa(
        claro: (0.702, 0.549, 0.008),
        escuro: (0.945, 0.784, 0.278)
    )
    static let laranja = corAdaptativa(
        claro: (0.788, 0.396, 0.086),
        escuro: (0.976, 0.573, 0.278)
    )

    static let preenchimentoPrimario = corAdaptativa(
        claro: (0.663, 0.278, 0.161),
        escuro: (1.000, 0.576, 0.435)
    )
    static let textoSobrePrimario = corAdaptativa(
        claro: (1.000, 1.000, 1.000),
        escuro: (0.086, 0.080, 0.075)
    )

    // MARK: - Espaçamento e raios

    enum Espaco {
        static let minimo: CGFloat = 4
        static let curto: CGFloat = 8
        static let medio: CGFloat = 12
        static let largo: CGFloat = 16
        static let secao: CGFloat = 24
    }

    static let raioDeCard: CGFloat = 16
    static let raioDeControle: CGFloat = 10
}

// MARK: - Helpers visuais

extension View {
    func cartaoOmu(
        raio: CGFloat = OmuIOSTema.raioDeCard,
        borda: Color = OmuIOSTema.borda
    ) -> some View {
        background(
            OmuIOSTema.superficie,
            in: RoundedRectangle(cornerRadius: raio, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: raio, style: .continuous)
                .stroke(borda, lineWidth: 1)
        }
    }
}

enum EstiloDeSeloIOS {
    case destaque
    case sucesso
    case aviso
    case perigo
    case neutro

    var cor: Color {
        switch self {
        case .destaque: OmuIOSTema.destaqueEscuro
        case .sucesso: OmuIOSTema.sucesso
        case .aviso: OmuIOSTema.aviso
        case .perigo: OmuIOSTema.perigo
        case .neutro: OmuIOSTema.textoSecundario
        }
    }

    var fundo: Color {
        switch self {
        case .destaque: OmuIOSTema.destaqueSuave
        case .sucesso: OmuIOSTema.sucesso.opacity(0.14)
        case .aviso: OmuIOSTema.aviso.opacity(0.15)
        case .perigo: OmuIOSTema.perigo.opacity(0.14)
        case .neutro: OmuIOSTema.superficieSuave
        }
    }
}

struct SeloDeStatusIOS: View {
    let texto: String
    let simbolo: String
    let estilo: EstiloDeSeloIOS

    var body: some View {
        Label(texto, systemImage: simbolo)
            .font(.caption.weight(.semibold))
            .foregroundStyle(estilo.cor)
            .lineLimit(1)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(estilo.fundo, in: Capsule())
    }
}

enum FormatadorDeTempoIOS {
    static func duracao(_ segundos: TimeInterval) -> String {
        let total = max(0, Int(segundos.rounded(.down)))
        let horas = total / 3600
        let minutos = (total % 3600) / 60
        let segs = total % 60
        if horas > 0 {
            return String(format: "%d:%02d:%02d", horas, minutos, segs)
        }
        return String(format: "%02d:%02d", minutos, segs)
    }

    static func dataComHora(_ data: Date) -> String {
        data.formatted(.dateTime.day(.twoDigits).month(.twoDigits).year().hour().minute())
    }
}

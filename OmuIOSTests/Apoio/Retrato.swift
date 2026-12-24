import SwiftUI
import Testing
import UIKit
@testable import OmuIOS

/// Fotografa uma tela dentro do teste, no tamanho e nas condições pedidas, e
/// guarda o PNG para alguém olhar. Não compara com nada: serve para ver muitos
/// estados de uma vez, sem percorrer o app à mão.
///
/// As imagens vão para a pasta em `OMU_RETRATOS`; sem ela, nada é gravado.
@MainActor
enum Retrato {
    enum Aparelho {
        case iPhone, iPhonePequeno, iPhoneDeitado, iPad

        var tamanho: CGSize {
            switch self {
            case .iPhone: CGSize(width: 402, height: 874)
            case .iPhonePequeno: CGSize(width: 375, height: 667)
            case .iPhoneDeitado: CGSize(width: 874, height: 402)
            case .iPad: CGSize(width: 834, height: 1_210)
            }
        }

        /// Áreas seguras parecidas com as do aparelho real.
        var margens: UIEdgeInsets {
            switch self {
            case .iPhone: UIEdgeInsets(top: 62, left: 0, bottom: 34, right: 0)
            case .iPhonePequeno: UIEdgeInsets(top: 20, left: 0, bottom: 0, right: 0)
            case .iPhoneDeitado: UIEdgeInsets(top: 0, left: 62, bottom: 20, right: 62)
            case .iPad: UIEdgeInsets(top: 32, left: 0, bottom: 20, right: 0)
            }
        }
    }

    static var pasta: URL? {
        ProcessInfo.processInfo.environment["OMU_RETRATOS"].map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    @discardableResult
    static func tirar(
        _ nome: String,
        em aparelho: Aparelho = .iPhone,
        escuro: Bool = false,
        texto: DynamicTypeSize = .large,
        espera: Duration = .milliseconds(500),
        @ViewBuilder de tela: () -> some View
    ) async throws -> UIImage {
        let cena = try #require(
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first,
            "O app hospedeiro precisa estar aberto."
        )
        let janela = UIWindow(windowScene: cena)
        janela.frame = CGRect(origin: .zero, size: aparelho.tamanho)
        janela.overrideUserInterfaceStyle = escuro ? .dark : .light
        janela.windowLevel = .alert + 1
        // Primeiro uma tela vazia, para saber as margens que a janela já tem:
        // mudar a área segura depois recolhe o título grande das listas.
        janela.rootViewController = UIViewController()
        janela.isHidden = false
        janela.layoutIfNeeded()
        let atuais = janela.safeAreaInsets
        let controlador = UIHostingController(rootView: tela().dynamicTypeSize(texto))
        controlador.additionalSafeAreaInsets = UIEdgeInsets(
            top: aparelho.margens.top - atuais.top, left: aparelho.margens.left - atuais.left,
            bottom: aparelho.margens.bottom - atuais.bottom, right: aparelho.margens.right - atuais.right
        )
        janela.rootViewController = controlador
        janela.layoutIfNeeded()
        try await Task.sleep(for: espera)

        let formato = UIGraphicsImageRendererFormat()
        formato.scale = 2
        let imagem = UIGraphicsImageRenderer(size: aparelho.tamanho, format: formato).image { _ in
            janela.drawHierarchy(in: janela.bounds, afterScreenUpdates: true)
        }
        janela.isHidden = true
        janela.rootViewController = nil

        if let pasta, let dados = imagem.pngData() {
            try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
            try dados.write(to: pasta.appendingPathComponent("\(nome).png"))
        }
        return imagem
    }
}

import SwiftUI
import UniformTypeIdentifiers

extension View {
    /// Recebe o que vem do Finder e também o que não é arquivo: uma imagem do navegador, uma captura de tela, um
    /// anexo do Mail.
    func receberMidias(_ recebendo: Binding<Bool>, _ aoReceber: @escaping @MainActor (URL) -> Void) -> some View {
        onDrop(of: MidiaSolta.tipos, isTargeted: recebendo) { provedores in
            guard !provedores.isEmpty else { return false }
            Task { @MainActor in
                for provedor in provedores {
                    if let url = await MidiaSolta.arquivo(de: provedor) { aoReceber(url) }
                }
            }
            return true
        }
    }
}

@MainActor
enum MidiaSolta {
    static let tipos: [UTType] = [.fileURL, .image, .pdf, .movie, .audio, .data]

    /// O próprio arquivo ou, para o que veio sem um, uma cópia temporária com nome legível.
    static func arquivo(de provedor: NSItemProvider) async -> URL? {
        if provedor.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            return await dados(de: provedor, tipo: .fileURL).flatMap { URL(dataRepresentation: $0, relativeTo: nil) }
        }
        let oferecidos = provedor.registeredTypeIdentifiers.compactMap { UTType($0) }
        // "public.png", e não "public.image": só o tipo exato sabe a extensão.
        guard let tipo = tipos.lazy.compactMap({ aceito in oferecidos.first { $0.conforms(to: aceito) } }).first,
              let dados = await dados(de: provedor, tipo: tipo)
        else { return nil }
        let pasta = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        let destino = pasta.appending(path: nome(sugerido: provedor.suggestedName, tipo: tipo))
        do {
            try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
            try dados.write(to: destino)
            return destino
        } catch {
            return nil
        }
    }

    private static func dados(de provedor: NSItemProvider, tipo: UTType) async -> Data? {
        await withCheckedContinuation { continuacao in
            _ = provedor.loadDataRepresentation(forTypeIdentifier: tipo.identifier) { dados, _ in
                continuacao.resume(returning: dados)
            }
        }
    }

    static func nome(sugerido: String?, tipo: UTType, agora: Date = .now) -> String {
        let extensao = tipo.preferredFilenameExtension ?? "dat"
        // Barra e dois-pontos separam pastas no nome de um arquivo.
        let limpo = (sugerido ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: ".")
        guard limpo.isEmpty else {
            return (limpo as NSString).pathExtension.isEmpty ? "\(limpo).\(extensao)" : limpo
        }
        let rotulo = if tipo.conforms(to: .image) { "Imagem".localized }
            else if tipo.conforms(to: .pdf) { "PDF" }
            else if tipo.conforms(to: .movie) { "Vídeo".localized }
            else if tipo.conforms(to: .audio) { "Áudio".localized }
            else { "Arquivo".localized }
        let quando = agora.formatted(.verbatim(
            "\(day: .twoDigits)-\(month: .twoDigits)-\(year: .defaultDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)).\(minute: .twoDigits).\(second: .twoDigits)",
            timeZone: .current, calendar: .current
        ))
        return "\(rotulo) \(quando).\(extensao)"
    }
}

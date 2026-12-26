import ImageIO
import QuickLookThumbnailing
import SwiftUI

/// Um anexo: a prévia do que ele é e o nome. Clicar mostra com o Visualizar do sistema; arrastar leva para onde
/// a pessoa quiser.
struct CartaoDeMidia: View {
    let anexo: AnexoDeMidiaDaConversa
    /// Em que conversa está. Dentro dela, dizer seria repetir o título.
    var conversa: String?
    let aoVer: () -> Void
    var aoAbrirConversa: (() -> Void)?
    let aoApagar: () -> Void

    @State private var miniatura: CGImage?

    var body: some View {
        Button(action: aoVer) {
            VStack(alignment: .leading, spacing: 3) {
                previa
                    .frame(maxWidth: .infinity)
                    .frame(height: 108)
                    .background(OmuTema.superficieSuave)
                    .clipShape(.rect(cornerRadius: 14, style: .continuous))
                    .padding(.bottom, 4)
                Text(anexo.nome)
                    .font(OmuTema.Tipo.apoio.weight(.medium))
                    .foregroundStyle(OmuTema.texto)
                    .truncationMode(.middle)
                Text(conversa ?? detalhes)
                    .font(OmuTema.Tipo.nota)
                    .foregroundStyle(OmuTema.textoSecundario)
            }
            .lineLimit(1)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .draggable(anexo.url)
        .contextMenu {
            Button("Ver".localized, systemImage: "eye", action: aoVer)
            Button("Mostrar no Finder".localized, systemImage: "folder") { AberturaDeMidia.abrir(anexo.url) }
            if let aoAbrirConversa { Button("Abrir a conversa".localized, systemImage: "text.bubble", action: aoAbrirConversa) }
            Divider()
            Button("Apagar".localized, systemImage: "trash", role: .destructive, action: aoApagar)
        }
        .help("\(anexo.nome)\n\(detalhes)")
        .accessibilityLabel(anexo.nome)
        .accessibilityValue(anexo.tipoVisual.localized)
        .task(id: anexo.url) { miniatura = await Self.miniatura(de: anexo) }
    }

    private var detalhes: String {
        let peso = anexo.tamanho.formatted(.byteCount(style: .file).locale(FormatadorDeTempo.locale))
        return "\(peso) · \(FormatadorDeTempo.dia(anexo.data))"
    }

    private var previa: some View {
        ZStack {
            if let miniatura {
                Color.clear.overlay { Image(decorative: miniatura, scale: 2).resizable().scaledToFill() }
            } else {
                Image(systemName: anexo.simbolo)
                    .font(.system(size: 26, weight: .regular))
                    .foregroundStyle(OmuTema.destaqueEscuro)
            }
        }
    }

    /// Imagem se lê direto do arquivo, já reduzida; o resto quem sabe desenhar é o sistema.
    private static func miniatura(de anexo: AnexoDeMidiaDaConversa) async -> CGImage? {
        let url = anexo.url
        switch anexo.tipoVisual {
        case "Áudio":
            return nil
        case "Imagem":
            return await Task.detached {
                let opcoes: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 640,
                ]
                return CGImageSourceCreateWithURL(url as CFURL, nil)
                    .flatMap { CGImageSourceCreateThumbnailAtIndex($0, 0, opcoes as CFDictionary) }
            }.value
        default:
            let pedido = QLThumbnailGenerator.Request(
                fileAt: url, size: CGSize(width: 320, height: 220), scale: 2, representationTypes: .thumbnail
            )
            return try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: pedido).cgImage
        }
    }
}

/// As colunas da grade de anexos, iguais na conversa e na página de todas.
enum GradeDeMidias {
    static let colunas = [GridItem(.adaptive(minimum: 156, maximum: 240), spacing: OmuTema.Espaco.largo, alignment: .top)]
}

import AppKit

/// Revela um anexo da aba Mídia no Finder, em vez de abri-lo. Mas o pedido de quem usa a aba Mídia não é
/// ouvir ali dentro — é achar o arquivo no Mac, para arrastar, anexar num e-mail ou abrir com outra coisa.
/// `activateFileViewer` faz exatamente isso: abre o Finder já na pasta certa, com o arquivo selecionado.
enum AberturaDeMidia {
    static func abrir(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}

import Foundation

extension PrazoDaLixeira {
    static func rotuloDaExclusao(de apagadoEm: Date?) -> String {
        guard let apagadoEm,
              let limite = limite(de: apagadoEm)
        else { return "Exclui em 30 dias".localized }

        let dias = Calendar.current.dateComponents([.day], from: Date(), to: limite).day ?? 0
        if dias <= 0 { return "Exclui hoje".localized }
        if dias == 1 { return "Exclui em 1 dia".localized }
        return String(format: "Exclui em %d dias".localized, dias)
    }
}

func dataCurtaDaLixeira(_ data: Date) -> String {
    data.formatted(.dateTime.locale(LocalizacaoDoApp.localeAtual).day().month(.abbreviated))
        .uppercased()
        .replacingOccurrences(of: ".", with: "")
}

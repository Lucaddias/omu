import Foundation

extension String {
    /// Compara ignorando acento e maiúscula/minúscula. A busca não pode dar zero resultado por causa
    /// disso.
    func casaComBusca(_ termo: String) -> Bool {
        range(of: termo, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }
}

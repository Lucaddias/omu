import Foundation

struct GravacaoDoRelogio: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    let criadaEm: Date
    var duracao: TimeInterval = 0
    var marcas: [MarcaDoRelogio] = []
    var formato: FormatoDeAudioDoRelogio = .wav
}

struct MarcaDoRelogio: Codable, Equatable, Sendable {
    let id: UUID
    let criadaEm: Date
    let instante: TimeInterval
}

enum FormatoDeAudioDoRelogio: String, Codable, Sendable {
    case wav, m4a
}

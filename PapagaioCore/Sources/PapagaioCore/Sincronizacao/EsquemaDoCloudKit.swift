import CloudKit
import CoreData
import Foundation
import SwiftData

/// Em Debug, use banco temporário vazio e áudio de um byte para criar CD_* e AudioDaConversa sem enviar
/// dados reais. A primeira gravação provisiona os tipos para deploy do schema pelo CloudKit Console; o
/// áudio de teste é apagado.
public enum EsquemaDoCloudKit {
    public static func inicializar(containerDoICloud: String) async throws {
        try inicializarTiposDoSwiftData(containerDoICloud: containerDoICloud)
        try await inicializarTipoDoAudio(containerDoICloud: containerDoICloud)
    }

    static func inicializarTiposDoSwiftData(containerDoICloud: String) throws {
        guard let modelo = NSManagedObjectModel.makeManagedObjectModel(for: [
            ArquivoPersistido.self,
            TrechoPersistido.self,
            InsightPersistido.self,
            NotaPersistida.self,
            EspacoPersistido.self,
        ]) else { throw CocoaError(.coderInvalidValue) }

        let pasta = FileManager.default.temporaryDirectory
            .appendingPathComponent("omu-esquema-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: pasta) }

        let descricao = NSPersistentStoreDescription(url: pasta.appendingPathComponent("esquema.sqlite"))
        descricao.shouldAddStoreAsynchronously = false
        descricao.cloudKitContainerOptions = NSPersistentCloudKitContainerOptions(
            containerIdentifier: containerDoICloud
        )
        descricao.setOption(true as NSNumber, forKey: NSPersistentHistoryTrackingKey)
        descricao.setOption(true as NSNumber, forKey: NSPersistentStoreRemoteChangeNotificationPostOptionKey)

        let container = NSPersistentCloudKitContainer(name: "EsquemaOmu", managedObjectModel: modelo)
        container.persistentStoreDescriptions = [descricao]
        var erroAoCarregar: (any Error)?
        container.loadPersistentStores { _, erro in erroAoCarregar = erro }
        if let erroAoCarregar { throw erroAoCarregar }
        try container.initializeCloudKitSchema(options: [])
        for loja in container.persistentStoreCoordinator.persistentStores {
            try container.persistentStoreCoordinator.remove(loja)
        }
    }

    static func inicializarTipoDoAudio(containerDoICloud: String) async throws {
        let transporte = TransporteDeAudioNoICloudReal(identificadorDoContainer: containerDoICloud)
        let id = "esquema-\(UUID().uuidString)"
        let arquivo = FileManager.default.temporaryDirectory.appendingPathComponent("\(id).m4a")
        try Data([0]).write(to: arquivo)
        defer { try? FileManager.default.removeItem(at: arquivo) }
        try await transporte.enviar(id: id, arquivo: arquivo)
        try await transporte.remover(id: id)
    }
}

import CloudKit
import CoreData
import Foundation
import SwiftData

/// Cria, no ambiente de desenvolvimento do CloudKit, os tipos de registro que
/// a biblioteca no iCloud usa, sem enviar nenhuma conversa real.
///
/// O espelho do SwiftData só cria os tipos `CD_*` quando grava algo, e o tipo
/// `AudioDaConversa` só nasce com o primeiro áudio. Para levar o esquema à
/// produção (CloudKit Console → Deploy Schema Changes) sem espelhar a
/// biblioteca de alguém no ambiente de desenvolvimento, este caminho usa um
/// banco vazio e temporário e um áudio de um byte, apagado em seguida.
///
/// Só existe em Debug: a produção não fala com o ambiente de desenvolvimento.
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

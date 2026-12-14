import Foundation

/// Verifica que a transcrição roda no próprio processo, como exige o App Sandbox.
enum ContagemDeProcessos {
    static func filhos() -> Int {
        let processo = Process()
        processo.executableURL = URL(fileURLWithPath: "/bin/ps")
        processo.arguments = ["-o", "pid=", "--ppid", "\(ProcessInfo.processInfo.processIdentifier)"]
        let tubo = Pipe()
        processo.standardOutput = tubo
        processo.standardError = FileHandle.nullDevice
        do {
            try processo.run()
            let dados = tubo.fileHandleForReading.readDataToEndOfFile()
            processo.waitUntilExit()
            return String(decoding: dados, as: UTF8.self)
                .split(separator: "\n")
                .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
                .count
        } catch {
            return -1
        }
    }
}

import PapagaioCore
import SwiftUI

/// Tudo o que foi apagado nos últimos 30 dias, numa lista só, com a volta a um clique.
struct ApagadasNoMac: View {
    let biblioteca: Biblioteca
    let googleCalendar: GoogleCalendarViewModel?
    let aoMudar: () -> Void

    @State private var termo = ""

    /// Anexos, pastas e tarefas moram no `UserDefaults`, que não avisa ninguém.
    @State private var geracao = 0
    @State private var confirmandoEsvaziar = false
    @State private var apagandoDeVez: Item?
    @State private var erro: String?

    private struct Item: Identifiable {
        let id: String
        let simbolo: String
        let titulo: String
        let origem: String
        let apagadoEm: Date?
        /// Só o que é um arquivo no disco.
        var revelar: (@MainActor () -> Void)?
        let restaurar: @MainActor () async -> Void
        let apagar: @MainActor () async -> Void
    }

    var body: some View {
        let apagados = apagados
        let todos = apagados + ignoradas
        let itens = todos.filter { termo.isEmpty || $0.titulo.casaComBusca(termo) || $0.origem.casaComBusca(termo) }
        PaginaDoMac(
            titulo: "Apagadas".localized,
            subtitulo: apagados.isEmpty ? nil : "Ficam aqui por %d dias. Depois, somem de vez.".localized(PrazoDaLixeira.dias),
            busca: todos.isEmpty ? nil : $termo
        ) {
            // Reunião ignorada não foi apagada: volta e some uma a uma.
            if !apagados.isEmpty {
                Button("Trazer tudo de volta".localized) { Task { await restaurarTudo() } }.buttonStyle(.omuSecundario)
                Button("Esvaziar…".localized) { confirmandoEsvaziar = true }.buttonStyle(.omuSecundario)
            }
        } conteudo: {
            if itens.isEmpty, !todos.isEmpty {
                EstadoVazio(titulo: "Nada com “%@”".localized(termo), mensagem: "Tente outra palavra.".localized, simbolo: "magnifyingglass")
                    .frame(maxWidth: .infinity)
                    .padding(.top, 80)
            } else if itens.isEmpty {
                EstadoVazio(
                    titulo: "Nada apagado".localized,
                    mensagem: "O que você apagar fica guardado aqui por 30 dias, com a volta a um clique.".localized, simbolo: "trash"
                )
                .frame(maxWidth: .infinity)
                .padding(.top, 80)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(itens) { item in
                        linha(item)
                        OmuTema.borda.opacity(0.45).frame(height: 0.5)
                    }
                }
            }
        }
        .confirmationDialog("Esvaziar as apagadas?".localized, isPresented: $confirmandoEsvaziar) {
            Button("Apagar tudo de vez".localized, role: .destructive) { Task { await esvaziar() } }
        } message: {
            Text("Áudios, transcrições e anexos saem deste Mac e do seu iCloud. Não dá para desfazer.".localized)
        }
        .confirmationDialog(
            "Apagar “%@” de vez?".localized(apagandoDeVez?.titulo ?? ""),
            isPresented: Binding { apagandoDeVez != nil } set: { if !$0 { apagandoDeVez = nil } }
        ) {
            Button("Apagar de vez".localized, role: .destructive) {
                guard let item = apagandoDeVez else { return }
                apagandoDeVez = nil
                Task { await item.apagar(); mudou() }
            }
        } message: {
            Text("Não dá para desfazer.".localized)
        }
        .alert("Não foi possível concluir".localized, isPresented: Binding { erro != nil } set: { if !$0 { erro = nil } }) {
            Button("OK".localized, role: .cancel) { erro = nil }
        } message: {
            Text(erro ?? "")
        }
        .onChange(of: biblioteca.erroDaLixeira) { _, novo in
            guard let novo else { return }
            erro = novo.localized
            biblioteca.dispensarErroDaLixeira()
        }
        .onReceive(NotificationCenter.default.publisher(for: PrazoDaLixeira.mudou).receive(on: RunLoop.main)) { _ in
            geracao += 1
        }
    }

    private func linha(_ item: Item) -> some View {
        HStack(spacing: OmuTema.Espaco.medio) {
            Image(systemName: item.simbolo)
                .font(.system(size: 15))
                .foregroundStyle(OmuTema.destaqueEscuro)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.titulo).font(OmuTema.Tipo.destaque).foregroundStyle(OmuTema.texto).lineLimit(1)
                Text(item.apagadoEm.map { "\(item.origem) · \(prazo($0))" } ?? item.origem)
                    .font(OmuTema.Tipo.nota)
                    .foregroundStyle(OmuTema.textoSecundario)
                    .lineLimit(1)
            }
            Spacer(minLength: OmuTema.Espaco.largo)
            Button("Trazer de volta".localized) { Task { await item.restaurar(); mudou() } }
                .buttonStyle(EstiloDeBotaoNaLinha())
            Button("Apagar de vez".localized, systemImage: "trash") { apagandoDeVez = item }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .foregroundStyle(OmuTema.textoSecundario)
                .help("Apagar de vez".localized)
        }
        .padding(.vertical, 11)
        .contentShape(.rect)
        .contextMenu {
            Button("Trazer de volta".localized, systemImage: "arrow.uturn.backward") { Task { await item.restaurar(); mudou() } }
            if let revelar = item.revelar { Button("Mostrar no Finder".localized, systemImage: "folder", action: revelar) }
            Divider()
            Button("Apagar de vez…".localized, systemImage: "trash", role: .destructive) { apagandoDeVez = item }
        }
    }

    private func prazo(_ apagadoEm: Date) -> String {
        let limite = PrazoDaLixeira.limite(de: apagadoEm) ?? apagadoEm
        return switch Calendar.current.dateComponents([.day], from: .now, to: limite).day ?? 0 {
        case ...0: "some hoje".localized
        case 1: "some em 1 dia".localized
        case let dias: "some em %d dias".localized(dias)
        }
    }

    private func mudou() {
        geracao += 1
        aoMudar()
    }

    // MARK: - De onde vem cada coisa

    private var apagados: [Item] {
        _ = geracao
        let espaco = biblioteca.espaco
        let pastas = LixeiraDePastas.itens(no: espaco)
        let pastaPorConversa = Dictionary(
            pastas.flatMap { pasta in pasta.conversas.map { ($0, pasta.nome) } },
            uniquingKeysWith: { maisRecente, _ in maisRecente }
        )
        var todos: [Item] = pastas.map { pasta in
            Item(
                id: "pasta-\(pasta.id)", simbolo: "folder", titulo: pasta.nome,
                origem: pasta.conversas.count == 1 ? "Pasta com 1 conversa".localized : "Pasta com %d conversas".localized(pasta.conversas.count),
                apagadoEm: pasta.apagadaEm,
                restaurar: { await PastasDaBiblioteca.restaurar(pasta, biblioteca: biblioteca) },
                apagar: { LixeiraDePastas.remover(pasta) }
            )
        }
        todos += biblioteca.arquivosNaLixeira.map { arquivo in
            let pasta = pastaPorConversa[arquivo.id.rawValue]
            let origem = pasta.map { "Pasta apagada “%@”".localized($0) } ?? "%@ · %@".localized(
                FormatadorDeTempo.dataComHora(arquivo.criadoEm), FormatadorDeTempo.duracao(arquivo.duracao)
            )
            return Item(
                id: "conversa-\(arquivo.id.rawValue)", simbolo: "waveform", titulo: CartaoDaConversa(arquivo).titulo,
                origem: origem, apagadoEm: arquivo.apagadoEm,
                restaurar: {
                    if pasta != nil {
                        await PastasDaBiblioteca.restaurarConversa(arquivo, biblioteca: biblioteca)
                    } else {
                        await biblioteca.restaurarDaLixeira(arquivo)
                    }
                },
                apagar: { await biblioteca.apagarDefinitivamente(arquivo) }
            )
        }
        todos += LixeiraDeMidia.itens(no: espaco).map { midia in
            Item(
                id: "midia-\(midia.id)", simbolo: "paperclip", titulo: midia.nome,
                origem: (midia.daGravacao ? "Áudio de %@" : "Anexo de %@").localized(midia.conversaTitulo), apagadoEm: midia.apagadoEm,
                revelar: { LixeiraDeMidia.revelarNoFinder(midia) },
                restaurar: {
                    if !LixeiraDeMidia.restaurar(midia) {
                        erro = "Não foi possível devolver “%@” para a conversa. O arquivo pode ter sido movido ou apagado por fora do app.".localized(midia.nome)
                    }
                },
                apagar: {
                    do { try LixeiraDeMidia.remover(midia) } catch { erro = error.localizedDescription }
                }
            )
        }
        todos += LixeiraDeTarefas.itens(no: espaco).map { tarefa in
            Item(
                id: "tarefa-\(tarefa.id)", simbolo: "checklist", titulo: tarefa.tarefa.titulo,
                origem: "Tarefa de %@".localized(tarefa.conversaTitulo), apagadoEm: tarefa.apagadoEm,
                restaurar: { LixeiraDeTarefas.restaurar(tarefa, arquivos: biblioteca.arquivos + biblioteca.arquivosNaLixeira) },
                apagar: { LixeiraDeTarefas.remover(tarefa) }
            )
        }
        return todos.sorted { ($0.apagadoEm ?? .distantPast) > ($1.apagadoEm ?? .distantPast) }
    }

    private var ignoradas: [Item] {
        (googleCalendar?.reunioesIgnoradas ?? []).map { reuniao in
            Item(
                id: "reuniao-\(reuniao.id)", simbolo: "calendar", titulo: reuniao.titulo,
                origem: "Reunião ignorada, %@".localized(FormatadorDeTempo.dataComHora(reuniao.dataHora)), apagadoEm: nil,
                restaurar: { googleCalendar?.restaurarPendente(reuniao) },
                apagar: { googleCalendar?.apagarPendenteDefinitivamente(reuniao) }
            )
        }
    }

    private func restaurarTudo() async {
        let espaco = biblioteca.espaco
        await PastasDaBiblioteca.restaurarTudo(biblioteca: biblioteca)
        // Uma conversa que não conseguiu sair não pode recuperar as tarefas antes dela.
        LixeiraDeTarefas.restaurarTudo(arquivos: biblioteca.arquivos, no: espaco)
        if !LixeiraDeMidia.restaurarTudo(no: espaco) {
            erro = "Um ou mais anexos não puderam ser restaurados. Revise os itens restantes na lixeira.".localized
        }
        mudou()
    }

    private func esvaziar() async {
        let espaco = biblioteca.espaco
        await biblioteca.esvaziarLixeira()
        defer { mudou() }
        // Se uma conversa falhou, tarefas e anexos ainda podem depender dela: fica tudo para a próxima.
        guard biblioteca.erroDaLixeira == nil else { return }
        LixeiraDeTarefas.esvaziar(no: espaco)
        do { try LixeiraDeMidia.esvaziar(no: espaco) } catch { erro = error.localizedDescription }
        LixeiraDePastas.esvaziar(no: espaco)
    }
}

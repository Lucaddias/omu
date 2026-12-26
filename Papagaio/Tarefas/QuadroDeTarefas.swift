import PapagaioCore
import SwiftUI

/// As tarefas de todas as conversas num quadro: arrastar um cartão muda o andamento, clicar abre.
struct QuadroDeTarefas: View {
    let loja: LojaDoMac
    let responsaveis: [ResponsavelDaTarefa]
    let aoAbrirConversa: (ArquivoID) -> Void

    @State private var vm = TarefasDoPainelViewModel()
    @State private var filtro = FiltroDoQuadro(comOcultas: UserDefaults.standard.bool(forKey: "mostrarTarefasOcultas"))
    @State private var rascunho: RascunhoDeTarefa?
    @State private var ocultas = TarefasOcultasStore.carregar()
    @State private var recolhidas = Set(ColunaDoQuadro.allCases.filter { UserDefaults.standard.bool(forKey: $0.rawValue) })

    private struct ChaveDeConversas: Equatable {
        struct Item: Equatable {
            let id: ArquivoID
            let revisao: Int
        }
        let itens: [Item]
    }

    private var conversas: [Arquivo] { loja.biblioteca.arquivos }

    private var chaveDeConversas: ChaveDeConversas {
        ChaveDeConversas(
            itens: conversas.map {
                .init(id: $0.id, revisao: loja.biblioteca.revisao(de: $0.id.rawValue))
            }
        )
    }

    /// Sem as sugestões que ninguém aceitou ainda.
    private var todas: [TarefaGeral] {
        conversas.flatMap { arquivo in
            vm.tarefas(de: arquivo).filter { !$0.pendenteDeRevisao }.map {
                TarefaGeral(arquivo: arquivo, conversa: loja.cartao(de: arquivo).titulo, tarefa: $0)
            }
        }
    }

    var body: some View {
        let todas = todas
        let visiveis = todas.filter { filtro.inclui($0, ocultas: ocultas) }.sorted { OrdenacaoDeTarefas.porDeadline($0.tarefa, $1.tarefa) }
        PaginaDoMac(
            titulo: "Tarefas".localized, subtitulo: resumo(todas), rola: false,
            busca: todas.isEmpty ? nil : $filtro.termo
        ) {
            if !todas.isEmpty { menuDoFiltro(todas) }
            if !conversas.isEmpty {
                Button("Nova tarefa".localized, systemImage: "plus") {
                    rascunho = RascunhoDeTarefa(conversa: filtro.conversas.first ?? conversas.first?.id)
                }
                .buttonStyle(.omuSecundario)
            }
        } conteudo: {
            if todas.isEmpty {
                vazio(
                    "Nenhuma tarefa ainda".localized,
                    conversas.isEmpty
                        ? "Elas nascem das conversas: grave a primeira, e o resumo sugere os próximos passos.".localized
                        : "O resumo sugere os próximos passos de cada conversa. Aceite os que valem na aba Tarefas dela, ou crie uma aqui.".localized,
                    "checklist"
                ) {}
            } else if visiveis.isEmpty {
                vazio("Nada com este filtro".localized, "As tarefas continuam guardadas.".localized, "line.3.horizontal.decrease.circle") {
                    Button("Limpar o filtro".localized) { filtro = FiltroDoQuadro() }.buttonStyle(.omuSecundario)
                }
            } else if colunas(com: visiveis).isEmpty {
                vazio("As colunas estão escondidas".localized, "Você as escondeu no menu Filtrar.".localized, "rectangle.split.3x1") {
                    Button("Mostrar as colunas".localized) { ColunaDoQuadro.allCases.forEach { aVista($0).wrappedValue = true } }
                        .buttonStyle(.omuSecundario)
                }
            } else {
                quadro(visiveis)
            }
        }
        .onChange(of: filtro.comOcultas) { _, mostrar in UserDefaults.standard.set(mostrar, forKey: "mostrarTarefasOcultas") }
        .task(id: chaveDeConversas) {
            vm.recarregar(conversas: conversas)
            #if DEBUG
            if Demonstracao.ativa, Demonstracao.abrir == .tarefa, rascunho == nil {
                rascunho = todas.first.map { RascunhoDeTarefa($0.tarefa, conversa: $0.arquivo.id) }
                    ?? RascunhoDeTarefa(conversa: conversas.first?.id)
            }
            #endif
        }
        .sheet(item: $rascunho) { rascunho in
            EditorDeTarefa(
                rascunho: rascunho, conversas: conversas.map { ($0.id, loja.cartao(de: $0).titulo) }, responsaveis: responsaveis,
                aoGuardar: { guardar(rascunho) },
                aoExcluir: todas.first { $0.tarefa.id == rascunho.original?.id }.map { geral in { excluir(geral) } }
            )
        }
    }

    private func resumo(_ todas: [TarefaGeral]) -> String? {
        guard !todas.isEmpty else { return nil }
        let abertas = todas.count { $0.tarefa.status != .concluida }
        let atrasadas = todas.count(where: \.tarefa.atrasada)
        let texto = abertas == 1 ? "1 aberta".localized : "%d abertas".localized(abertas)
        return atrasadas == 0 ? texto : "\(texto) · \(atrasadas == 1 ? "1 atrasada".localized : "%d atrasadas".localized(atrasadas))"
    }

    // MARK: - Quadro

    private func vazio(_ titulo: String, _ mensagem: String, _ simbolo: String, @ViewBuilder _ acoes: @escaping () -> some View) -> some View {
        EstadoVazio(titulo: titulo, mensagem: mensagem, simbolo: simbolo, acoes: acoes)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// A de atrasadas só existe quando há o que decidir.
    private func colunas(com visiveis: [TarefaGeral]) -> [ColunaDoQuadro] {
        ColunaDoQuadro.allCases.filter { coluna in
            !recolhidas.contains(coluna) && (coluna != .atrasadas || visiveis.contains(where: \.tarefa.atrasada))
        }
    }

    private func quadro(_ visiveis: [TarefaGeral]) -> some View {
        let colunas = colunas(com: visiveis)
        return ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: OmuTema.Espaco.medio) {
                ForEach(colunas) { coluna in
                    ColunaDeTarefas(coluna: coluna, tarefas: visiveis.filter { coluna.recebe($0.tarefa) }, aoSoltar: soltar) { geral in
                        CartaoDeTarefa(
                            geral: geral, oculta: ocultas.contains(geral.id),
                            aoAlternar: { mudarNoQuadro { vm.alternarConclusao(geral.tarefa, em: geral.arquivo) } },
                            aoEditar: { rascunho = RascunhoDeTarefa(geral.tarefa, conversa: geral.arquivo.id) },
                            aoMover: { status in mudarNoQuadro { vm.mover(geral.tarefa.id, para: status, em: geral.arquivo) } },
                            aoAbrirConversa: { aoAbrirConversa(geral.arquivo.id) },
                            aoOcultar: { ocultar(geral) }, aoExcluir: { excluir(geral) }
                        )
                    }
                    .containerRelativeFrame(.horizontal) { largura, _ in
                        max(216, (largura - OmuTema.Espaco.medio * CGFloat(colunas.count - 1)) / CGFloat(max(1, colunas.count)))
                    }
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .scrollIndicators(.never)
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
    }

    private func mudarNoQuadro(_ mudanca: () -> Void) { withAnimation(OmuTema.Movimento.padrao, mudanca) }

    private func soltar(_ ids: [String], em coluna: ColunaDoQuadro) -> Bool {
        guard let status = coluna.status else { return false }
        let movidas = todas.filter { ids.contains($0.id) }
        mudarNoQuadro { movidas.forEach { vm.mover($0.tarefa.id, para: status, em: $0.arquivo) } }
        return !movidas.isEmpty
    }

    private func guardar(_ rascunho: RascunhoDeTarefa) {
        guard let conversa = conversas.first(where: { $0.id == rascunho.conversa }),
              let tarefa = rascunho.tarefa(origem: loja.cartao(de: conversa).titulo)
        else { return }
        mudarNoQuadro { vm.salvar(tarefa, em: conversa, substituindo: rascunho.original != nil) }
        self.rascunho = nil
    }

    private func excluir(_ geral: TarefaGeral) {
        rascunho = nil
        mudarNoQuadro { vm.excluir(geral.tarefa, em: geral.arquivo, conversaTitulo: geral.conversa) }
        loja.avisar("Tarefa apagada".localized, simbolo: "trash.fill") {
            guard let guardada = LixeiraDeTarefas.itens(no: geral.arquivo.espaco)
                .first(where: { $0.tarefa.id == geral.tarefa.id })
            else { return }
            LixeiraDeTarefas.restaurar(guardada, arquivos: conversas)
            mudarNoQuadro { vm.recarregar(conversas: conversas) }
        }
    }

    private func ocultar(_ geral: TarefaGeral) {
        withAnimation(OmuTema.Movimento.padrao) {
            if ocultas.remove(geral.id) == nil { ocultas.insert(geral.id) }
        }
        TarefasOcultasStore.salvar(ocultas)
    }

    // MARK: - Filtro

    private func menuDoFiltro(_ todas: [TarefaGeral]) -> some View {
        Menu {
            Picker("Prazo".localized, selection: $filtro.prazo) {
                ForEach(FiltroDePrazo.allCases, id: \.self) { Text($0.titulo).tag($0) }
            }
            .pickerStyle(.inline)
            Picker("Prioridade".localized, selection: $filtro.prioridade) {
                Text("Qualquer prioridade".localized).tag(PrioridadeDaTarefa?.none)
                ForEach(PrioridadeDaTarefa.allCases, id: \.self) { Text($0.titulo).tag(Optional($0)) }
            }
            .pickerStyle(.inline)
            Menu("Conversas".localized) {
                ForEach(conversas.filter { arquivo in todas.contains { $0.arquivo.id == arquivo.id } }) { conversa in
                    Toggle(loja.cartao(de: conversa).titulo, isOn: escolhida(conversa.id))
                }
            }
            Menu("Colunas".localized) {
                ForEach(ColunaDoQuadro.allCases) { coluna in Toggle(coluna.titulo, isOn: aVista(coluna)) }
            }
            if !ocultas.isEmpty { Toggle("Mostrar as ocultas".localized, isOn: $filtro.comOcultas) }
            if filtro.ativo {
                Divider()
                Button("Limpar o filtro".localized) { filtro = FiltroDoQuadro(termo: filtro.termo) }
            }
        } label: {
            Label("Filtrar".localized, systemImage: filtro.ativo ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(.omuSecundario)
        .fixedSize()
    }

    private func escolhida(_ id: ArquivoID) -> Binding<Bool> {
        Binding { filtro.conversas.contains(id) } set: { if $0 { filtro.conversas.insert(id) } else { filtro.conversas.remove(id) } }
    }

    private func aVista(_ coluna: ColunaDoQuadro) -> Binding<Bool> {
        Binding { !recolhidas.contains(coluna) } set: { mostrar in
            withAnimation(OmuTema.Movimento.padrao) { if mostrar { recolhidas.remove(coluna) } else { recolhidas.insert(coluna) } }
            UserDefaults.standard.set(!mostrar, forKey: coluna.rawValue)
        }
    }
}

/// Uma coluna rola sozinha: levar um cartão de uma ponta a outra do quadro não depende de rolar a página junto.
private struct ColunaDeTarefas<Cartao: View>: View {
    let coluna: ColunaDoQuadro
    let tarefas: [TarefaGeral]
    let aoSoltar: ([String], ColunaDoQuadro) -> Bool
    @ViewBuilder let cartao: (TarefaGeral) -> Cartao

    @State private var recebendo = false
    @Environment(\.colorScheme) private var esquema

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: coluna.status?.simbolo ?? "exclamationmark.circle")
                    .foregroundStyle(coluna.status?.cor ?? OmuTema.perigo)
                Text(coluna.titulo).foregroundStyle(OmuTema.texto)
                Text("\(tarefas.count)").foregroundStyle(OmuTema.textoSecundario).monospacedDigit()
            }
            .font(OmuTema.Tipo.apoio.weight(.semibold))
            .padding(OmuTema.Espaco.medio)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            ScrollView {
                LazyVStack(spacing: OmuTema.Espaco.curto) {
                    ForEach(tarefas) { geral in cartao(geral).draggable(geral.id) }
                }
                .padding(.horizontal, OmuTema.Espaco.curto)
                .padding(.bottom, OmuTema.Espaco.curto)
            }
            .scrollIndicators(.never)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(
            esquema == .dark ? OmuTema.superficie.opacity(0.7) : OmuTema.superficieSuave.opacity(0.7), in: .rect(cornerRadius: 18, style: .continuous)
        )
        .overlay {
            if recebendo, coluna.status != nil {
                RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(OmuTema.destaque, lineWidth: 2)
            }
        }
        .contentShape(.rect)
        .dropDestination(for: String.self) { ids, _ in aoSoltar(ids, coluna) } isTargeted: { recebendo = $0 }
    }
}

private struct CartaoDeTarefa: View {
    let geral: TarefaGeral
    let oculta: Bool
    let aoAlternar: () -> Void
    let aoEditar: () -> Void
    let aoMover: (StatusDaTarefa) -> Void
    let aoAbrirConversa: () -> Void
    let aoOcultar: () -> Void
    let aoExcluir: () -> Void

    @Environment(\.colorScheme) private var esquema
    private var concluida: Bool { geral.tarefa.status == .concluida }

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            CirculoDaTarefa(tarefa: geral.tarefa, aoAlternar: aoAlternar).padding(.top, -2)
            VStack(alignment: .leading, spacing: 5) {
                Text(geral.tarefa.titulo)
                    .font(OmuTema.Tipo.destaque.weight(.medium))
                    .foregroundStyle(concluida ? OmuTema.textoSecundario : OmuTema.texto)
                    .strikethrough(concluida)
                    .lineLimit(4)
                    .fixedSize(horizontal: false, vertical: true)
                Button(action: aoAbrirConversa) {
                    Text(geral.conversa).font(OmuTema.Tipo.nota).foregroundStyle(OmuTema.textoSecundario).lineLimit(1)
                }
                .buttonStyle(.plain)
                .help("Abrir a conversa".localized)
                let detalhes = DetalhesDaTarefa(tarefa: geral.tarefa, compacto: true)
                if !detalhes.vazio { detalhes }
            }
            Spacer(minLength: 0)
        }
        .padding(OmuTema.Espaco.medio)
        .background(
            esquema == .dark ? OmuTema.superficieSuave : OmuTema.superficie, in: .rect(cornerRadius: OmuTema.Raio.controle, style: .continuous)
        )
        .contentShape(.rect)
        .onTapGesture(perform: aoEditar)
        .opacity(oculta ? 0.5 : 1)
        .contextMenu {
            MenuDaTarefa(tarefa: geral.tarefa, aoEditar: aoEditar, aoMover: aoMover, aoExcluir: aoExcluir)
            Divider()
            Button("Abrir a conversa".localized, systemImage: "text.bubble", action: aoAbrirConversa)
            Button(oculta ? "Mostrar no quadro".localized : "Ocultar do quadro".localized, systemImage: oculta ? "eye" : "eye.slash", action: aoOcultar)
        }
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: Text("Editar".localized), aoEditar)
    }
}

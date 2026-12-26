import PapagaioCore
import SwiftUI

/// As tarefas de uma conversa: escrever uma nova, decidir o que o resumo sugeriu e tocar as que ficaram.
struct TarefasNaConversa: View {
    let modelo: ModeloDoDetalhe
    let loja: LojaDoMac
    let responsaveis: [ResponsavelDaTarefa]
    let aoNotificar: (String, String) -> Void

    @State private var vm: TarefasDaConversaViewModel
    @State private var nova = ""
    @State private var ocultas = TarefasOcultasStore.carregar()
    @FocusState private var escrevendo: Bool

    init(modelo: ModeloDoDetalhe, loja: LojaDoMac, responsaveis: [ResponsavelDaTarefa], aoNotificar: @escaping (String, String) -> Void) {
        self.modelo = modelo
        self.loja = loja
        self.responsaveis = responsaveis
        self.aoNotificar = aoNotificar
        _vm = State(initialValue: TarefasDaConversaViewModel(arquivoID: modelo.id, espaco: loja.biblioteca.espaco))
    }

    private var abertas: [TarefaDaConversa] {
        vm.tarefasAceitas.filter { $0.status != .concluida }.sorted(by: OrdenacaoDeTarefas.porDeadline)
    }
    private var concluidas: [TarefaDaConversa] { vm.tarefasAceitas.filter { $0.status == .concluida } }

    var body: some View {
        VStack(alignment: .leading, spacing: OmuTema.Espaco.secao) {
            campo
            if !vm.sugestoes.isEmpty { sugestoes }
            if !abertas.isEmpty { lista(abertas) }
            if !concluidas.isEmpty { grupo("Concluídas".localized) { lista(concluidas) } }
            if vm.tarefas.isEmpty {
                Text("Escreva acima e aperte ⏎. Quando a conversa tem resumo, os próximos passos aparecem aqui como sugestão.".localized)
                    .font(OmuTema.Tipo.apoio)
                    .foregroundStyle(OmuTema.textoSecundario)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .paginaDoDetalhe()
        .onAppear {
            vm.aoNotificar = aoNotificar
            carregar()
        }
        .onChange(of: modelo.conversa?.id) { carregar() }
        .onChange(of: modelo.conversa?.resumo?.proximosPassos) { carregar() }
        .onReceive(NotificationCenter.default.publisher(for: TarefasDaConversa.mudaram).receive(on: RunLoop.main)) {
            guard ($0.object as? ArquivoID) == modelo.id else { return }
            carregar()
        }
        .sheet(item: $vm.rascunho) { rascunho in
            EditorDeTarefa(
                rascunho: rascunho, responsaveis: responsaveis,
                aoGuardar: { mudar { vm.guardar(rascunho, origem: modelo.titulo) } },
                aoExcluir: rascunho.original.map { tarefa in { excluir(tarefa) } }
            )
        }
    }

    private func carregar() {
        guard let conversa = modelo.conversa else { return }
        vm.carregar(base: conversa.resumo?.proximosPassos ?? [], tituloDaConversa: modelo.titulo, dataDaConversa: conversa.criadoEm)
    }

    private func mudar(_ mudanca: () -> Void) { withAnimation(OmuTema.Movimento.padrao, mudanca) }

    // MARK: - Escrever

    private var campo: some View {
        HStack(spacing: OmuTema.Espaco.curto) {
            Image(systemName: "plus").foregroundStyle(OmuTema.destaqueEscuro).accessibilityHidden(true)
            TextField("Nova tarefa".localized, text: $nova, prompt: Text("Escreva uma tarefa".localized).foregroundStyle(OmuTema.textoSecundario))
                .textFieldStyle(.plain)
                .focused($escrevendo)
                .onSubmit {
                    mudar { vm.adicionar(nova, origem: modelo.titulo) }
                    nova = ""
                    escrevendo = true
                }
        }
        .font(OmuTema.Tipo.leitura)
        .padding(.horizontal, OmuTema.Espaco.largo)
        .frame(minHeight: 46)
        .background(OmuTema.superficieSuave, in: .rect(cornerRadius: OmuTema.Raio.cartao))
        .contentShape(.rect)
        .onTapGesture { escrevendo = true }
    }

    // MARK: - Sugestões

    private var sugestoes: some View {
        grupo("Sugestões do resumo".localized) {
            VStack(spacing: 0) {
                ForEach(vm.sugestoes) { tarefa in
                    HStack(alignment: .firstTextBaseline, spacing: OmuTema.Espaco.medio) {
                        Image(systemName: "sparkles").foregroundStyle(OmuTema.destaqueEscuro).accessibilityHidden(true)
                        texto(tarefa)
                        Spacer(minLength: OmuTema.Espaco.curto)
                        Button("Aceitar".localized) { mudar { vm.aceitarSugestao(tarefa) } }
                            .buttonStyle(EstiloDeBotaoNaLinha())
                        Button("Descartar a sugestão".localized, systemImage: "xmark") { mudar { vm.rejeitarSugestao(tarefa) } }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.plain)
                            .foregroundStyle(OmuTema.textoSecundario)
                            .help("Descartar a sugestão".localized)
                    }
                    .padding(.vertical, 10)
                    .contentShape(.rect)
                    .onTapGesture { vm.editar(tarefa) }
                    .help("Clique para acertar antes de aceitar".localized)
                    if tarefa.id != vm.sugestoes.last?.id { divisa }
                }
            }
            .padding(.horizontal, OmuTema.Espaco.largo)
            .cartaoOmu(raio: 18)
        }
    }

    // MARK: - Lista

    private func lista(_ tarefas: [TarefaDaConversa]) -> some View {
        VStack(spacing: 0) {
            ForEach(tarefas) { tarefa in
                HStack(alignment: .top, spacing: OmuTema.Espaco.curto) {
                    CirculoDaTarefa(tarefa: tarefa) { mudar { vm.alternarConclusao(tarefa) } }
                    texto(tarefa).padding(.top, 3)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 8)
                .contentShape(.rect)
                .onTapGesture { vm.editar(tarefa) }
                .contextMenu {
                    MenuDaTarefa(
                        tarefa: tarefa, aoEditar: { vm.editar(tarefa) },
                        aoMover: { status in mudar { vm.mover(tarefa.id, para: status) } }, aoExcluir: { excluir(tarefa) }
                    )
                    let id = TarefaGeral.id(da: tarefa, em: modelo.id)
                    Divider()
                    Button(
                        ocultas.contains(id) ? "Mostrar no quadro".localized : "Ocultar do quadro".localized,
                        systemImage: ocultas.contains(id) ? "eye" : "eye.slash"
                    ) {
                        if ocultas.remove(id) == nil { ocultas.insert(id) }
                        TarefasOcultasStore.salvar(ocultas)
                    }
                }
                if tarefa.id != tarefas.last?.id { divisa }
            }
        }
    }

    private func texto(_ tarefa: TarefaDaConversa) -> some View {
        let concluida = tarefa.status == .concluida
        let detalhes = DetalhesDaTarefa(tarefa: tarefa)
        return VStack(alignment: .leading, spacing: 4) {
            Text(tarefa.titulo)
                .font(OmuTema.Tipo.leitura)
                .foregroundStyle(concluida ? OmuTema.textoSecundario : OmuTema.texto)
                .strikethrough(concluida)
                .fixedSize(horizontal: false, vertical: true)
            if !detalhes.vazio { detalhes }
        }
    }

    private var divisa: some View { OmuTema.borda.opacity(0.45).frame(height: 0.5) }

    private func grupo(_ titulo: String, @ViewBuilder _ conteudo: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: OmuTema.Espaco.curto) {
            Text(titulo)
                .font(OmuTema.Tipo.apoio.weight(.semibold))
                .foregroundStyle(OmuTema.textoSecundario)
                .accessibilityAddTraits(.isHeader)
            conteudo()
        }
    }

    private func excluir(_ tarefa: TarefaDaConversa) {
        mudar { vm.excluir(tarefa, conversaTitulo: modelo.titulo) }
        loja.avisar("Tarefa apagada".localized, simbolo: "trash.fill") {
            guard let guardada = LixeiraDeTarefas.itens(no: loja.biblioteca.espaco)
                .first(where: { $0.tarefa.id == tarefa.id })
            else { return }
            LixeiraDeTarefas.restaurar(guardada, arquivos: loja.biblioteca.arquivos)
            mudar(carregar)
        }
    }
}

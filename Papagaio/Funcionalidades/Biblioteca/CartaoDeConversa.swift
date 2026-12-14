import AppKit
import PapagaioCore
import SwiftUI

struct CartaoDeConversa: View {
    let arquivo: Arquivo
    let estado: EstadoDoArquivo
    /// `nil` quando não há processamento em andamento.
    let progresso: (inicio: Date, estimativa: TimeInterval)?
    /// Veio de um arquivo escolhido pela pessoa, e não do microfone.
    let importado: Bool
    let processando: Bool
    let naFila: Bool
    let emOperacaoDeLixeira: Bool
    let fichaPendente: Bool
    let seloDeConclusaoRevelado: Bool
    let aoAbrirFicha: () -> Void
    let aoReprocessar: @MainActor @Sendable () -> Void
    let aoDiarizar: @MainActor @Sendable () -> Void
    let aoRenomear: (String) -> Void
    let aoAtualizarMetadados: (String, Date, TimeInterval) -> Void
    let aoDuplicar: @MainActor @Sendable () -> Void
    let urlDeAudio: URL
    let menuAberto: Bool
    let aoAlternarMenu: () -> Void
    let aoFecharMenu: @MainActor @Sendable () -> Void
    let aoAlterarPreferenciasVisuais: () -> Void
    let aoMoverParaLixeira: @MainActor @Sendable () -> Void
    let aoAbrirPasta: (String) -> Void

    /// Preferência da grade inteira. `@AppStorage` porque um inteiro em `UserDefaults` faz todos os cartões se redesenharem
    /// quando ela muda, sem carregar um objeto observável por todo o caminho até aqui.
    @AppStorage(CamposDoCartao.chave) private var camposBrutos = CamposDoCartao.padrao.rawValue
    @AppStorage(ModeloDeCartao.chave) private var modeloBruto = ModeloDeCartao.padrao.rawValue

    @State private var editandoInformacoes = false
    @State private var mostrandoParticipantes = false
    @State private var escolhendoPastaDestino = false
    /// O picker não retém o delegate; sem esta referência "Salvar em…" some.
    @State private var delegadoDeCompartilhamento: OpcoesDeCompartilhamento?
    @State private var criandoPastaParaMover = false
    @State private var tituloEditado = ""
    @State private var entrevistadoEditado = ""
    @State private var emailDoEntrevistadoEditado = ""
    @State private var entrevistadoresEditados = ""
    @State private var emailDosEntrevistadoresEditado = ""
    @State private var descricaoEditada = ""
    @State private var formatoEditado = ""
    @State private var participantesEditados = ""
    @State private var dataEditada = Date()
    @State private var duracaoEditada = ""
    @State private var nomeDaPasta = ""
    @State private var favorito: Bool
    @State private var pasta: String?
    @State private var corDaFaixaEscolhida: Color?
    @State private var faixaSemCor: Bool
    @State private var pairandoNaEstrela = false
    @State private var pairandoNaPasta = false
    @State private var pairandoNoMenu = false
    @State private var pairandoNaInfoDeData = false
    @State private var bannerURL: URL?
    @State private var editandoAparencia = false
    @State private var ajusteDaImagem: AjusteDeImagem = .preencher
    @State private var metadados: MetadadosVisuaisDoArquivo

    init(
        arquivo: Arquivo,
        estado: EstadoDoArquivo,
        progresso: (inicio: Date, estimativa: TimeInterval)?,
        importado: Bool,
        processando: Bool,
        naFila: Bool,
        emOperacaoDeLixeira: Bool,
        fichaPendente: Bool,
        seloDeConclusaoRevelado: Bool,
        aoAbrirFicha: @escaping () -> Void,
        aoReprocessar: @escaping @MainActor @Sendable () -> Void,
        aoDiarizar: @escaping @MainActor @Sendable () -> Void,
        aoRenomear: @escaping (String) -> Void,
        aoAtualizarMetadados: @escaping (String, Date, TimeInterval) -> Void,
        aoDuplicar: @escaping @MainActor @Sendable () -> Void,
        urlDeAudio: URL,
        menuAberto: Bool,
        aoAlternarMenu: @escaping () -> Void,
        aoFecharMenu: @escaping @MainActor @Sendable () -> Void,
        aoAlterarPreferenciasVisuais: @escaping () -> Void,
        aoMoverParaLixeira: @escaping @MainActor @Sendable () -> Void,
        aoAbrirPasta: @escaping (String) -> Void
    ) {
        self.arquivo = arquivo
        self.estado = estado
        self.progresso = progresso
        self.importado = importado
        self.processando = processando
        self.naFila = naFila
        self.emOperacaoDeLixeira = emOperacaoDeLixeira
        self.fichaPendente = fichaPendente
        self.seloDeConclusaoRevelado = seloDeConclusaoRevelado
        self.aoAbrirFicha = aoAbrirFicha
        self.aoReprocessar = aoReprocessar
        self.aoDiarizar = aoDiarizar
        self.aoRenomear = aoRenomear
        self.aoAtualizarMetadados = aoAtualizarMetadados
        self.aoDuplicar = aoDuplicar
        self.urlDeAudio = urlDeAudio
        self.menuAberto = menuAberto
        self.aoAlternarMenu = aoAlternarMenu
        self.aoFecharMenu = aoFecharMenu
        self.aoAlterarPreferenciasVisuais = aoAlterarPreferenciasVisuais
        self.aoMoverParaLixeira = aoMoverParaLixeira
        self.aoAbrirPasta = aoAbrirPasta
        _favorito = State(initialValue: PreferenciasVisuaisDoArquivo.favorito(arquivo.id))
        _pasta = State(initialValue: PreferenciasVisuaisDoArquivo.pasta(arquivo.id))
        _corDaFaixaEscolhida = State(initialValue: AparenciaDoCartao.cor(arquivo.id))
        _faixaSemCor = State(initialValue: AparenciaDoCartao.semCor(arquivo.id))
        _bannerURL = State(initialValue: AparenciaDoCartao.banner(arquivo.id))
        _ajusteDaImagem = State(initialValue: AparenciaDoCartao.ajuste(arquivo.id))
        _metadados = State(initialValue: PreferenciasVisuaisDoArquivo.metadados(arquivo.id))
    }

    private var titulo: String { arquivo.resumo?.titulo ?? arquivo.titulo }

/// Arquivos gravados antes da diarização existir têm palavras com
    /// timestamp, mas sem falante acústico: dá para distingui-los sem re-transcrever. Sem palavras não há o que alinhar.
    private var podeDiarizar: Bool {
        arquivo.possuiPalavrasComTimestamp
            ?? arquivo.trechos.contains { !$0.palavras.isEmpty }
    }

    /// Altura de todo cartão da biblioteca, independente dos campos ligados. 264 e não os 318 da grade de Mídia: sem a faixa de capa ocupando 88pt no topo, o
    /// conteúdo cabe folgado em menos altura — e o que sobrava virava vazio no meio do cartão. Mais achatado, entra uma fileira a mais na tela sem rolagem.
    static let alturaDoCartao: CGFloat = 336

    // As três medidas saem das proporções do cartão do Classroom, medidas na captura: faixa 36% da altura, rodapé 16%, círculo
    // 26% — daí 106, 48 e 78 num cartão de 300.

    /// A faixa de atalhos no pé do cartão.
    static let alturaDaBarra: CGFloat = 48

    /// A faixa colorida do topo.
    static let alturaDaFaixa: CGFloat = 124

    /// A largura da tarja lateral do modelo compacto, no seu estado mais grosso (em processamento). Serve de recuo para o que
    /// não pode ficar atrás dela, como a linha sob o cabeçalho.
    static let larguraMaximaDaTarja: CGFloat = 16

    /// Duas linhas fixas de 25 pt mantêm a divisória alinhada entre cartões, inclusive com títulos truncados.
    static let alturaDoTituloCompacto: CGFloat = 50

    /// A altura reservada para a descrição no cabeçalho do modelo compacto — duas linhas a 20pt cada, sempre a mesma, tenha a
    /// descrição de fato duas linhas, uma linha só, ou esteja em branco.
    static let alturaDaDescricaoCompacta: CGFloat = 40

    private var campos: CamposDoCartao {
        get { CamposDoCartao(rawValue: camposBrutos) }
        nonmutating set { camposBrutos = newValue.rawValue }
    }

    private var modelo: ModeloDeCartao {
        ModeloDeCartao(rawValue: modeloBruto) ?? .padrao
    }

    /// Omita campos vazios para destacar nomes preenchidos. Sem nomes, um único aviso discreto convida a preencher.
    private var pessoasDoCard: [(simbolo: String, rotulo: String, valor: String)] {
        let entrevistado = listaDePessoas(metadados.entrevistado)
        let entrevistadores = listaDePessoas(metadados.entrevistadores)

        var linhas: [(simbolo: String, rotulo: String, valor: String)] = []
        if !entrevistadores.isEmpty {
            linhas.append((
                "person.crop.circle.badge.checkmark",
                rotuloDeEntrevistadores(nomesDePessoas(metadados.entrevistadores)).localized,
                entrevistadores
            ))
        }
        if !entrevistado.isEmpty {
            linhas.append((
                "person",
                rotuloDeEntrevistados(nomesDePessoas(metadados.entrevistado)).localized,
                entrevistado
            ))
        }
        return linhas
    }

    /// Zero quando ninguém foi informado e a transcrição não separou falantes. O piso em 1 dizia "1 participante" para conversa nenhuma preenchida — um
    /// dado inventado, e que a pessoa não tem como corrigir, já que o número é calculado. Mesma regra da ficha, para as duas telas não discordarem.
    private var participantes: Int {
        metadados.participantes ?? participantesDetectados
    }

    /// A pasta, quando há uma e o campo está ligado na personalização.
    private var pastaVisivel: String? {
        campos.contains(.pasta) ? pasta : nil
    }

    private var participantesDetectados: Int {
        Set(arquivo.trechos.compactMap(\.speaker).filter { !$0.isEmpty }).count
    }

    var body: some View {
        NavigationLink(value: arquivo.id.rawValue) {
            VStack(alignment: .leading, spacing: 0) {
                if modelo == .comCapa {
                    faixaDoTopo
                } else {
                    cabecalhoCompacto

                    // A régua do compacto separa o cabeçalho dos dados e usa maxWidth infinito para chegar às bordas.
                    // Durante o processamento, recue pela largura máxima da tarja para a régua não aparecer sob o fundo translúcido de opacidade 0,22.
                    Rectangle()
                        .fill(progresso != nil ? PapagaioTema.borda : corDeAcento.opacity(0.28))
                        .frame(maxWidth: .infinity)
                        .frame(height: 1)
                        .padding(.leading, progresso != nil ? Self.larguraMaximaDaTarja : 0)
                }

                // Com spacing zero, os vãos dividem a altura excedente entre as linhas do cartão para evitar concentrá-las no topo.
                VStack(alignment: .leading, spacing: 0) {
                    // Mostre selo em fila, processamento ou falha, estados que mudam as ações disponíveis. O compacto o desloca para liberar espaço para os dados.
                    if estado != .transcritoEResumido, modelo == .comCapa {
                        HStack(spacing: PapagaioTema.Espaco.curto) {
                            SeloDeStatus(
                                texto: estado.descricao,
                                simbolo: estado.simbolo,
                                estilo: estado.estilo
                            )
                        }
                        vao
                    }

                    // No modelo compacto o andamento já aparece na tarja lateral, subindo de baixo pra cima — repetir numa
                    // barra horizontal aqui seria dizer a mesma coisa duas vezes no mesmo cartão.
                    if let progresso, modelo == .comCapa {
                        BarraDeProgressoDoProcessamento(
                            inicio: progresso.inicio,
                            estimativa: progresso.estimativa
                        )
                        vao
                    }

                    if campos.contains(.participantes) {
                        botaoDeParticipantes
                        vao
                    }

                    if campos.contains(.data) {
                        HStack(spacing: PapagaioTema.Espaco.curto) {
                            linhaDoCorpo("calendar", DataDigitada.textoComHora(de: arquivo.criadoEm))
                            botaoInformacoesDeData
                        }
                        vao
                    }

                    if campos.contains(.duracao) {
                        linhaDoCorpo("clock", arquivo.duracao.comoDuracaoPorExtenso)
                    }

                    // A folga fixa deixa o espaço elástico entre as linhas e evita cortar o rótulo sob os rostos.
                    Spacer(minLength: 0)
                        .frame(height: PapagaioTema.Espaco.medio)
                }
                .padding(PapagaioTema.Espaco.largo)
                // O recuo de 28 pt alinha os dados ao título e deixa espaço para a tarja de até 16 pt.
                .padding(.leading, modelo == .compacto ? PapagaioTema.Espaco.medio : 0)
                // A barra de atalhos é uma camada sobre o rodapé; sem esta reserva o último dado passaria por baixo dela.
                .padding(.bottom, Self.alturaDaBarra)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                // A altura é fixa. O corte impede que conteúdo excedente invada a barra de atalhos.
                .clipped()
            }
            // Como o fundo fica fora do link, a área explícita de toque inclui os vazios entre texto e capa.
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(String(format: "Conversa %@. %@".localized, titulo, estado.descricao))
        // A altura fixa estabiliza a grade conforme os campos visíveis e usa os mesmos 318 pt da aba Mídia.
        .frame(
            maxWidth: .infinity,
            minHeight: Self.alturaDoCartao,
            maxHeight: Self.alturaDoCartao,
            alignment: .top
        )
        // Aplique as camadas após o frame para alinhá-las ao cartão inteiro.
        .overlay(alignment: .bottom) { barraDeAtalhos }
        // O véu cobre o cartão para destacar o progresso no centro e mantém os atalhos acessíveis no rodapé.
        // Só “Cancelar” recebe toque na camada para preservar o clique do NavigationLink.
        .overlay {
            if modelo == .compacto, estado != .transcritoEResumido {
                ZStack {
                    PapagaioTema.fundo.opacity(0.6)
                        .allowsHitTesting(false)

                    VStack(spacing: PapagaioTema.Espaco.medio) {
                        SeloDeStatus(
                            texto: estado.descricao,
                            simbolo: estado.simbolo,
                            estilo: estado.estilo
                        )
                        .allowsHitTesting(false)

                        // Só aparece enquanto há de fato algo para interromper — uma conversa que falhou já parou sozinha, não
                        // faz sentido "cancelar" o que não está mais rodando.
                        if estado.ocupado {
                            botaoCancelarProcessamento
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.bottom, Self.alturaDaBarra)
            }
        }
        .overlay {
            if fichaPendente, seloDeConclusaoRevelado {
                ZStack {
                    PapagaioTema.fundo.opacity(0.6)
                        .allowsHitTesting(false)

                    VStack(spacing: PapagaioTema.Espaco.medio) {
                        SeloDeStatus(
                            texto: "Concluído".localized,
                            simbolo: "checkmark.circle.fill",
                            estilo: .sucesso
                        )
                        .allowsHitTesting(false)

                        botaoAbrirFicha
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.bottom, Self.alturaDaBarra)
            }
        }
        // A tarja do modelo compacto: sem faixa de capa, é ela que carrega a cor da conversa/pasta — o mesmo papel que a faixa tinha no modelo com capa, só que reduzido a
        // uma lateral. Encostada nos quatro cantos do cartão, do topo à base — o `.clipShape` logo abaixo é quem arredonda as pontas dela junto com o resto do cartão.
        .overlay(alignment: .leading) {
            if modelo == .compacto {
                tarjaLateral
            }
        }
        // Recorta antes da moldura: sem isto a faixa colorida sai por cima dos
        // cantos arredondados e o cartão fica com dois cantos vivos no topo.
        .clipShape(RoundedRectangle(cornerRadius: PapagaioTema.raioDeCard, style: .continuous))
        // Use um contorno menos intenso que os ícones. No processamento, a moldura neutra deixa a tarja como único sinal de cor.
        .cartaoPapagaio(borda: progresso != nil ? PapagaioTema.borda : corDeAcento.opacity(0.35))
        .onAppear(perform: sincronizarPreferenciasVisuais)
        .onChange(of: arquivo.id.rawValue) { _, _ in
            sincronizarPreferenciasVisuais()
        }
        .onReceive(NotificationCenter.default.publisher(for: PreferenciasVisuaisDoArquivo.metadadosDidChange)) { notification in
            if let uuid = notification.object as? UUID, uuid == arquivo.id.rawValue {
                sincronizarPreferenciasVisuais()
            }
        }
        .sheet(isPresented: $editandoInformacoes) {
            EditorDeInformacoesDoCard(
                modo: .edicao,
                titulo: $tituloEditado,
                entrevistado: $entrevistadoEditado,
                emailDoEntrevistado: $emailDoEntrevistadoEditado,
                entrevistadores: $entrevistadoresEditados,
                emailDosEntrevistadores: $emailDosEntrevistadoresEditado,
                descricao: $descricaoEditada,
                formato: $formatoEditado,
                participantes: $participantesEditados,
                data: $dataEditada,
                duracao: $duracaoEditada,
                importadoEm: arquivo.importadoEm,
                aoCancelar: { editandoInformacoes = false },
                aoSalvar: salvarInformacoesDoCard
            )
        }
        .alert("Criar pasta e mover".localized, isPresented: $criandoPastaParaMover) {
            TextField("Nome da pasta".localized, text: $nomeDaPasta)
            Button("Criar e mover".localized) {
                let limpa = nomeDaPasta.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !limpa.isEmpty else { return }
                moverParaPasta(limpa)
            }
            Button("Cancelar".localized, role: .cancel) {}
        } message: {
            Text("Crie uma pasta nova e esta conversa será movida para ela.".localized)
        }
        .overlay {
            if emOperacaoDeLixeira {
                ProgressView("Movendo para a lixeira…".localized)
                    .font(.callout.weight(.medium))
                    .padding(PapagaioTema.Espaco.largo)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: PapagaioTema.raioDeControle, style: .continuous))
            }
        }
        .opacity(emOperacaoDeLixeira ? 0.72 : 1)
    }

    /// Título, referência temporal e pessoa identificam a conversa. A cor da pasta agrupa conversas do mesmo projeto sem rótulos extras.
    private var faixaDoTopo: some View {
        // Título no alto, e as linhas de apoio empurradas para a base da
            // faixa — é o que dá ao cartão do Classroom aquele bloco de texto ancorado embaixo, e não centralizado.
            VStack(alignment: .leading, spacing: PapagaioTema.Espaco.minimo) {
                // Sem reticências: em vez de cortar o nome da conversa, o título quebra em duas linhas e encolhe até caber.
                // Título truncado obriga a abrir a conversa para saber qual é — exatamente o que a grade existe para evitar.
                Text(titulo)
                    .font(.system(size: 20, weight: .regular))
                    .foregroundStyle(corDoTextoDaFaixa)
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .help(titulo)

                Spacer(minLength: PapagaioTema.Espaco.medio)

                // Só título e descrição na faixa. Os nomes desceram para o corpo, atrás do contador de participantes: eram
                // quatro linhas de texto branco disputando a mesma área, e nomes próprios longos empurravam tudo para fora.
                if campos.contains(.descricao), !metadados.descricao.isEmpty {
                    Text(metadados.descricao)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(corDoTextoDaFaixa)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, PapagaioTema.Espaco.largo)
            .padding(.vertical, PapagaioTema.Espaco.medio)
            .frame(
                maxWidth: .infinity,
                minHeight: Self.alturaDaFaixa,
                maxHeight: Self.alturaDaFaixa,
                alignment: .topLeading
            )
            // A imagem entra como **fundo**, e não como irmã do texto num `ZStack`. Com `scaledToFill` dentro do ZStack, a foto passa a ser o maior filho e define o tamanho da
            // pilha: o bloco de texto ia parar no centro dessa área enorme e sumia no recorte. Como fundo, ela não participa do layout — o texto fica sempre sobre a faixa.
            .background(fundoDaFaixa)
            .clipped()
    }

    /// O compacto usa o texto do tema porque o acento fica na tarja lateral, fora do fundo do título.
    private var cabecalhoCompacto: some View {
        VStack(alignment: .leading, spacing: PapagaioTema.Espaco.minimo) {
            Text(titulo)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(PapagaioTema.texto)
                // Duas linhas, com reticências passando disso — não mais altura livre. Título comprido empurrava a linha divisória (e tudo abaixo dela) para baixo,
                // cartão a cartão numa altura diferente; a `.help(titulo)` continua mostrando o título inteiro ao passar o mouse, para quem precisar ler.
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(height: Self.alturaDoTituloCompacto, alignment: .top)
                .help(titulo)

            // Reserve duas linhas com a descrição habilitada, inclusive vazia, para alinhar a divisória entre cartões. Trunque o excedente.
            if campos.contains(.descricao) {
                Text(metadados.descricao)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(PapagaioTema.textoSecundario)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .frame(height: Self.alturaDaDescricaoCompacta, alignment: .top)
            }
        }
        // Recuo maior da esquerda: a tarja de cor mora bem na borda, e rente a ela o título ficava com menos respiro que
        // qualquer outra linha do cartão.
        .padding(.leading, PapagaioTema.Espaco.largo + PapagaioTema.Espaco.medio)
        .padding(.trailing, PapagaioTema.Espaco.largo)
        .padding(.top, PapagaioTema.Espaco.largo + PapagaioTema.Espaco.minimo)
        .padding(.bottom, PapagaioTema.Espaco.medio)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// A tarja também mostra avanço de baixo para cima durante o processamento sem ocupar espaço dos metadados.
    @ViewBuilder
    private var tarjaLateral: some View {
        if let progresso {
            TarjaDeProgressoDoCartao(
                cor: corDaTarjaLateral,
                inicio: progresso.inicio,
                estimativa: progresso.estimativa
            )
        } else if naFila {
            // Ainda não começou: a tarja fica visível, mas apagada — a cor
            // plena é reservada para quem já está em andamento ou pronto.
            Rectangle()
                .fill(corDaTarjaLateral.opacity(0.35))
                .frame(width: 4)
        } else {
            Rectangle()
                .fill(corDaTarjaLateral)
                .frame(width: 4)
        }
    }

    /// Ao mover para a lixeira, cancela o Task em andamento. O gesto prioritário impede que o NavigationLink capture o toque.
    private var botaoCancelarProcessamento: some View {
        HStack(spacing: PapagaioTema.Espaco.minimo) {
            Image(systemName: "xmark.circle.fill")
                .font(.system(size: 13, weight: .semibold))
            Text("Cancelar".localized)
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .foregroundStyle(PapagaioTema.perigo)
        .padding(.horizontal, PapagaioTema.Espaco.medio)
        .padding(.vertical, PapagaioTema.Espaco.curto)
        .background(PapagaioTema.superficie, in: Capsule())
        .overlay {
            Capsule().stroke(PapagaioTema.perigo.opacity(0.4), lineWidth: 1)
        }
        .contentShape(Capsule())
        .highPriorityGesture(TapGesture().onEnded(aoMoverParaLixeira))
        .help("Cancelar o processamento e mover para a lixeira".localized)
    }

    /// O popover confirma o horário da gravação e, para arquivos importados, também a data de importação.
    /// Abre por hover para evitar disputar o clique com o NavigationLink.
    private var botaoInformacoesDeData: some View {
        Image(systemName: "info.circle")
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(corDeAcento.opacity(pairandoNaInfoDeData ? 1 : 0.65))
            .frame(width: 20, height: 20)
            .contentShape(Circle())
            .onHover { pairandoNaInfoDeData = $0 }
            .popover(isPresented: $pairandoNaInfoDeData, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: PapagaioTema.Espaco.curto) {
                    colunaDeInformacaoDeData(
                        rotulo: "Gravado em".localized,
                        valor: DataDigitada.textoComHora(de: arquivo.criadoEm)
                    )
                    if let importadoEm = arquivo.importadoEm {
                        colunaDeInformacaoDeData(
                            rotulo: "Importado em".localized,
                            valor: DataDigitada.textoComHora(de: importadoEm)
                        )
                    }
                }
                .padding(PapagaioTema.Espaco.largo)
                .frame(width: 240, alignment: .leading)
            }
            .accessibilityLabel("Datas da conversa".localized)
            .help(
                importado && arquivo.importadoEm != nil
                    ? String(format: "Gravado em %@ · Importado em %@".localized, DataDigitada.texto(de: arquivo.criadoEm), DataDigitada.texto(de: arquivo.importadoEm!))
                    : String(format: "Gravado em %@".localized, DataDigitada.texto(de: arquivo.criadoEm))
            )
    }

    private func colunaDeInformacaoDeData(rotulo: String, valor: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(rotulo)
                .font(.caption.weight(.bold))
                .foregroundStyle(corDeAcento)
                .textCase(.uppercase)
            Text(valor)
                .font(.callout)
                .foregroundStyle(PapagaioTema.texto)
        }
    }

    /// Ícone e texto com a mesma largura de ícone em todas as linhas. `Label` deixava cada linha com um recuo diferente, porque
    /// o glifo do calendário e o do relógio não têm a mesma largura — e três linhas levemente desalinhadas leem como descuido.
    private func linhaDoCorpo(_ simbolo: String, _ texto: String) -> some View {
        HStack(spacing: PapagaioTema.Espaco.curto) {
            Image(systemName: simbolo)
                .font(.system(size: 16))
                .frame(width: 20, alignment: .leading)

            Text(texto)
                // 16pt: o corpo do cartão tem três linhas e espaço de sobra —
                // 14 era tamanho de nota de rodapé para o conteúdo principal.
                .font(.system(size: 16))
                .lineLimit(1)
                    .minimumScaleFactor(0.82)
        }
        .foregroundStyle(PapagaioTema.textoSecundario)
    }

    private var botaoAbrirFicha: some View {
        HStack(spacing: PapagaioTema.Espaco.minimo) {
            Image(systemName: "arrow.right.circle.fill")
                .font(.system(size: 13, weight: .semibold))
            Text("Clique para ver a conversa".localized)
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .foregroundStyle(PapagaioTema.sucesso)
        .padding(.horizontal, PapagaioTema.Espaco.medio)
        .padding(.vertical, PapagaioTema.Espaco.curto)
        .background(PapagaioTema.superficie, in: Capsule())
        .overlay {
            Capsule().stroke(PapagaioTema.sucesso.opacity(0.4), lineWidth: 1)
        }
        .contentShape(Capsule())
        .highPriorityGesture(TapGesture().onEnded(aoAbrirFicha))
        .help("Ver a conversa".localized)
    }

    /// Os participantes, e o clique que abre a ficha com os nomes. O ícone tem a mesma largura fixa das linhas de data e duração, e o bloco é alinhado ao topo: com
    /// os rostos em 30pt e o texto em 16, o alinhamento central deslocava o ícone para baixo e a coluna da esquerda deixava de bater com as outras duas linhas.
    @ViewBuilder
    private var botaoDeParticipantes: some View {
        if mostraParticipantes {
            HStack(alignment: .top, spacing: PapagaioTema.Espaco.curto) {
                HStack(spacing: 3) {
                    Image(systemName: "person.2")
                        .font(.system(size: 16))
                        .frame(width: 20, alignment: .leading)

                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                }
                .padding(.top, 5)
                // A ficha nasce **no chevron**, e não na linha inteira. Ancorada na linha, ela saía do meio de um bloco que pode ter quatro
                // rostos de largura, e aparecia longe do que foi clicado — com a seta apontando para o vazio entre dois avatares.
                .popover(isPresented: $mostrandoParticipantes, arrowEdge: .bottom) {
                    fichaDoCartao
                }

                if nomesDosParticipantes.isEmpty {
                    // Ninguém nomeado na ficha, mas a transcrição separou vozes.
                    Text(participantes == 1 ? "1 participante".localized : String(format: "%d participantes".localized, participantes))
                        .font(.system(size: 16))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .padding(.top, 3)
                } else {
                    PilhaDeParticipantes(nomes: nomesDosParticipantes)
                        .padding(.leading, PapagaioTema.Espaco.minimo)
                }
            }
            .foregroundStyle(PapagaioTema.textoSecundario)
            .contentShape(Rectangle())
            // `highPriorityGesture`, e não um `Button`: esta linha mora dentro do `NavigationLink` do cartão, e um botão
            // aninhado ali perde o clique para o link — a conversa abriria em vez do popover.
            .highPriorityGesture(TapGesture().onEnded { mostrandoParticipantes = true })
            .help("Ver quem participou".localized)
        } else if campos.contains(.lacunas) && !emProcessamento {
            linhaDoCorpo("person.badge.plus", "Participantes não informados".localized)
        }
    }

    /// O intervalo entre duas linhas do corpo. Tem um piso — as linhas nunca encostam — e cresce até um teto quando há altura sobrando. O teto existe
    /// porque sem ele, num cartão com um campo só ligado, o intervalo viraria metade do cartão e a linha solitária flutuaria no meio do nada.
    private var vao: some View {
        Spacer(minLength: PapagaioTema.Espaco.medio)
            .frame(maxHeight: 34)
    }

    /// Com altura fixa, omita as linhas de dados ausentes para abrir espaço ao selo e ao progresso.
    private var emProcessamento: Bool {
        processando || naFila || progresso != nil
    }

    /// Omitir a contagem de uma voz sem nome evita prometer uma identificação. A partir de duas vozes, a contagem indica diálogo.
    private var mostraParticipantes: Bool {
        !nomesDosParticipantes.isEmpty || participantes > 1
    }

    /// A mesma ficha das outras telas, em miniatura. Quem participou, de onde veio o áudio e como a conversa aconteceu são dados de contexto: você olha uma vez ao abrir a
    /// conversa e não de novo. Na face do cartão gastavam três linhas em todos os cartões da grade; aqui ficam a um clique, agrupados como na ficha da tela de detalhe.
    private var fichaDoCartao: some View {
        VStack(alignment: .leading, spacing: PapagaioTema.Espaco.largo) {
            grupoDePessoas(
                rotuloDeEntrevistadores(nomesDePessoas(metadados.entrevistadores)).localized,
                nomesDePessoas(metadados.entrevistadores)
            )
            grupoDePessoas(
                rotuloDeEntrevistados(nomesDePessoas(metadados.entrevistado)).localized,
                nomesDePessoas(metadados.entrevistado)
            )

            if pessoasDoCard.isEmpty {
                Text("Ninguém informado na ficha.".localized)
                    .font(.callout)
                    .foregroundStyle(PapagaioTema.textoSecundario)
            }
        }
        .padding(PapagaioTema.Espaco.largo)
        .frame(width: 280, alignment: .leading)
    }

    /// Cada pessoa numa linha, com o rosto ao lado do nome. Nome corrido separado por vírgula obrigava a ler tudo para achar
    /// alguém. Em linhas, com a foto à esquerda, encontra-se pelo rosto.
    @ViewBuilder
    private func grupoDePessoas(_ rotulo: String, _ nomes: [String]) -> some View {
        if !nomes.isEmpty {
            VStack(alignment: .leading, spacing: PapagaioTema.Espaco.curto) {
                Text(rotulo)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(PapagaioTema.destaqueEscuro)
                    .textCase(.uppercase)

                ForEach(Array(nomes.enumerated()), id: \.offset) { _, nome in
                    HStack(spacing: PapagaioTema.Espaco.curto) {
                        AvatarDePessoa(nome: nome, diametro: 32)

                        Text(nome)
                            .font(.callout)
                            .foregroundStyle(PapagaioTema.texto)
                            .lineLimit(1)
                    .minimumScaleFactor(0.82)
                    }
                }
            }
        }
    }

    /// Entrevistadores primeiro, entrevistados depois — a mesma ordem da ficha.
    private var nomesDosParticipantes: [String] {
        nomesDePessoas(metadados.entrevistadores) + nomesDePessoas(metadados.entrevistado)
    }

    @ViewBuilder
    private var fundoDaFaixa: some View {
        ZStack {
            if let imagem = imagemDaFaixa {
                // Em "ajustar", a cor da faixa entra atrás e preenche as sobras —
                // uma foto retrato numa faixa deitada deixaria duas tarjas vazias.
                ImagemDeFundo(imagem: imagem, ajuste: ajusteDaImagem, corDeFundo: corDaFaixa)
            } else {
                corDaFaixa
            }

            TexturaDaFaixa()
        }
    }

    /// `bannerURL` responde "tem imagem?" sem tocar o cache — ausência não é
    /// cacheável — e é o que faz o SwiftUI redesenhar quando a imagem troca.
    private var imagemDaFaixa: NSImage? {
        guard bannerURL != nil else { return nil }
        return AparenciaDoCartao.imagem(arquivo.id)
    }

    /// A cor da pasta é o padrão; a escolha manual vence quando existe.
    private var corPadraoDaFaixa: Color {
        guard let pasta else { return PapagaioTema.destaque }
        return AparenciaDasPastas.corResolvida(de: pasta)
    }

    /// “Sem cor” é uma escolha explícita que prevalece sobre as fontes de cor e evita o contorno apagado de uma faixa branca.
    private var corDaFaixa: Color {
        if faixaSemCor { return PapagaioTema.superficieSuave }
        return corDaFaixaEscolhida ?? corPadraoDaFaixa
    }

    /// Derive o acento da capa quando a conversa não tem cor declarada. Ajuste-o para contraste com a superfície branca do cartão.
    private var corDeAcento: Color {
        if let imagem = imagemDaFaixa,
           let dominante = CorDominanteDeImagem.cor(de: imagem, chave: arquivo.id.rawValue.uuidString) {
            return dominante.acentoSobreSuperficie
        }
        // “Sem cor” esvazia a faixa do modelo com capa. No compacto, ícones e borda acompanham a tarja lateral.
        if modelo == .comCapa {
            if faixaSemCor {
                if let pasta { return AparenciaDasPastas.corResolvida(de: pasta).acentoSobreSuperficie }
                return PapagaioTema.destaqueEscuro
            }
            return corDaFaixa.acentoSobreSuperficie
        }
        // No compacto, a cor da pasta prevalece sobre a escolhida e mantém os ícones e a borda alinhados à tarja.
        // Leia as cores diretamente porque corDaFaixa fica cinza com faixaSemCor.
        if let pasta { return AparenciaDasPastas.corResolvida(de: pasta).acentoSobreSuperficie }
        return (corDaFaixaEscolhida ?? PapagaioTema.destaque).acentoSobreSuperficie
    }

    /// A cor da tarja lateral do modelo compacto. Numa pasta, a tarja segue a cor **da pasta**, mesmo que a conversa tenha uma cor ou capa próprias — é
    /// o que faz todo cartão da mesma pasta se reconhecer de longe na grade, com a mesma cor da pastilha no rodapé. Sem pasta, cai no acento de sempre.
    private var corDaTarjaLateral: Color {
        if let pasta {
            return AparenciaDasPastas.corResolvida(de: pasta).acentoSobreSuperficie
        }
        return corDeAcento
    }

    /// Branco ou escuro, conforme a cor da faixa. Com imagem é sempre branco: o véu escuro em degradê já garante o contraste, e
    /// a foto pode ter regiões claras e escuras na mesma faixa.
    private var corDoTextoDaFaixa: Color {
        if bannerURL != nil { return .white }
        // Sem cor a faixa é a própria superfície do tema, que já vira escura no modo escuro. `textoLegivel` mede uma cor fixa e
        // não enxerga isso — aqui o certo é a cor de texto do tema, que acompanha a aparência.
        if faixaSemCor { return PapagaioTema.texto }
        return corDaFaixa.textoLegivel
    }

    /// O rodapé separa as ações do título. Mantenha-o fora do NavigationLink para que seus cliques não abram a conversa.
    private var barraDeAtalhos: some View {
        VStack(spacing: 0) {
            // A divisória usa a cor do cartão. Recue durante o processamento para que ela não apareça sob a tarja translúcida.
            Rectangle()
                .fill(progresso != nil ? PapagaioTema.borda : corDeAcento.opacity(0.28))
                .frame(height: 1)
                .padding(.leading, progresso != nil ? Self.larguraMaximaDaTarja : 0)

            // Alinhados à direita, como no Classroom: são ações secundárias, e
            // à esquerda competiriam com a leitura do conteúdo acima.
            HStack(spacing: PapagaioTema.Espaco.medio) {
                // No modelo compacto, o selo de status agora mora no centro do cartão (ver overlay do corpo) enquanto processa
                // — o rodapé, nesse momento, fica só com os ícones à direita.
                if modelo == .compacto, estado != .transcritoEResumido {
                    EmptyView()
                } else if let pastaVisivel {
                    // A pasta ocupa o canto esquerdo do rodapé: é rótulo, não ação, e aqui ela fica na mesma linha do ícone que
                    // a muda, à direita — o que se lê e o que se altera, lado a lado.
                    SeloDaPastaDoCartao(nome: pastaVisivel) { aoAbrirPasta(pastaVisivel) }
                        .padding(.leading, PapagaioTema.Espaco.largo)
                }

                Spacer(minLength: 0)

                Button(action: alternarFavorito) {
                    Image(systemName: favorito ? "star.fill" : "star")
                        .font(.system(size: 16, weight: .regular))
                        // Favoritada fica acesa na cor do cartão; sob o cursor, a mesma cor antecipa o que o clique vai fazer.
                        .foregroundStyle(favorito || pairandoNaEstrela ? corDeAcento : PapagaioTema.textoSecundario)
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(favorito ? "Desfavoritar".localized : "Favoritar".localized)
                .onHover { pairandoNaEstrela = $0 }

                Button {
                    abrirMoverParaPasta()
                } label: {
                    // Sempre no mesmo estado: a pastilha logo acima já diz em qual pasta a conversa está. Um ícone preenchido e
                    // colorido repetia a informação e ainda parecia um botão ligado.
                    Image(systemName: "folder")
                        .font(.system(size: 16, weight: .regular))
                        .foregroundStyle(pairandoNaPasta || escolhendoPastaDestino ? corDeAcento : PapagaioTema.textoSecundario)
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { pairandoNaPasta = $0 }
                .help(pasta.map { String(format: "Na pasta %@".localized, $0) } ?? "Mover para pasta".localized)
                // Popover, e não `confirmationDialog`: o diálogo do macOS empilha um botão por pasta, sem rolagem, e a partir
                // de umas poucas pastas simplesmente para de mostrar o resto — foi o que escondeu metade da lista.
                .popover(isPresented: $escolhendoPastaDestino, arrowEdge: .bottom) {
                    seletorDePasta
                }

                menuDoCard
            }
            .padding(.trailing, PapagaioTema.Espaco.largo)
            .frame(height: Self.alturaDaBarra)
        }
        .animation(.easeOut(duration: 0.12), value: pairandoNaEstrela)
        .animation(.easeOut(duration: 0.12), value: pairandoNaPasta)
        .animation(.easeOut(duration: 0.12), value: pairandoNoMenu)
        .animation(.easeOut(duration: 0.12), value: favorito)
    }

    /// O popover tem janela própria e escapa ao recorte das fileiras e à sobreposição dos cartões vizinhos. zIndex só muda a ordem.
    private var menuDoCard: some View {
        Button {
            if menuAberto {
                aoFecharMenu()
            } else {
                aoAlternarMenu()
            }
        } label: {
            // Vertical, como nos cartões do Classroom: no rodapé, os três
            // pontos deitados leriam como um traço de separação a mais.
            Image(systemName: "ellipsis")
                .font(.system(size: 15, weight: .semibold))
                .rotationEffect(.degrees(90))
                .foregroundStyle(menuAberto || pairandoNoMenu ? corDeAcento : PapagaioTema.textoSecundario)
                .frame(width: 32, height: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { pairandoNoMenu = $0 }
        .accessibilityLabel(String(format: "Ações de %@".localized, titulo))
        .popover(isPresented: $editandoAparencia, arrowEdge: .bottom) {
            EditorDeAparenciaDoCartao(
                arquivoID: arquivo.id,
                corPadrao: corPadraoDaFaixa,
                cor: $corDaFaixaEscolhida,
                semCor: $faixaSemCor,
                banner: $bannerURL,
                ajuste: $ajusteDaImagem,
                mostrarImagem: modelo == .comCapa
            )
        }
        .popover(isPresented: menuVisivel, arrowEdge: .bottom) {
            MenuDeArquivoAberto(
                bloqueioDeEdicao: processando || naFila || emOperacaoDeLixeira,
                bloqueioDeLixeira: emOperacaoDeLixeira,
                cancelavel: estado.ocupado,
                podeDiarizar: podeDiarizar,
                podeReprocessar: !arquivo.semAudio,
                aoDiarizar: executarMenu(aoDiarizar),
                aoReprocessar: executarMenu(aoReprocessar),
                aoRenomear: executarMenu(abrirEditorDeInformacoes),
                aoBaixar: executarMenu(baixar),
                aoCompartilhar: executarMenu(compartilhar),
                aoDuplicar: executarMenu(aoDuplicar),
                aoEditarAparencia: executarMenu { editandoAparencia = true },
                aoMoverParaLixeira: executarMenu(aoMoverParaLixeira)
            )
        }
    }

    /// O estado de aberto continua morando na biblioteca, que garante um menu por vez; o popover só precisa saber avisar quando
    /// o próprio sistema o fecha — clique fora, `Esc`, rolagem.
    private var menuVisivel: Binding<Bool> {
        Binding(
            get: { menuAberto },
            set: { aberto in
                if !aberto, menuAberto { aoFecharMenu() }
            }
        )
    }

    private func executarMenu(
        _ acao: @escaping @MainActor @Sendable () -> Void
    ) -> @MainActor @Sendable () -> Void {
        {
            aoFecharMenu()
            // Um salto de runloop antes de agir: apresentar uma folha ou um painel no mesmo ciclo em que o popover se fecha faz
            // o AppKit descartar uma das duas apresentações, e a folha simplesmente não abre. O atraso é invisível.
            DispatchQueue.main.async(execute: acao)
        }
    }

    private func quantidadeDeNomes(_ texto: String) -> Int {
        texto
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .count
    }

    private func abrirEditorDeInformacoes() {
        tituloEditado = titulo
        entrevistadoEditado = metadados.entrevistado
        emailDoEntrevistadoEditado = metadados.emailDoEntrevistado
        entrevistadoresEditados = metadados.entrevistadores
        emailDosEntrevistadoresEditado = metadados.emailDosEntrevistadores
        descricaoEditada = metadados.descricao
        formatoEditado = metadados.formato
        participantesEditados = "\(participantes)"
        dataEditada = arquivo.criadoEm
        duracaoEditada = arquivo.duracao.comoDuracaoPorExtenso
        editandoInformacoes = true
    }

    private func salvarInformacoesDoCard() {
        let tituloLimpo = tituloEditado.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !tituloLimpo.isEmpty else { return }

        // Conte os nomes atuais ao salvar. participantesEditados conserva o valor da abertura e pode divergir da lista editada.
        let quantidade = quantidadeDeNomes(entrevistadoEditado)
            + quantidadeDeNomes(entrevistadoresEditados)
        let novosMetadados = MetadadosVisuaisDoArquivo(
            entrevistado: entrevistadoEditado.trimmingCharacters(in: .whitespacesAndNewlines),
            emailDoEntrevistado: emailDoEntrevistadoEditado.trimmingCharacters(in: .whitespacesAndNewlines),
            entrevistadores: entrevistadoresEditados.trimmingCharacters(in: .whitespacesAndNewlines),
            emailDosEntrevistadores: emailDosEntrevistadoresEditado.trimmingCharacters(in: .whitespacesAndNewlines),
            descricao: descricaoEditada.trimmingCharacters(in: .whitespacesAndNewlines),
            formato: formatoEditado.trimmingCharacters(in: .whitespacesAndNewlines),
            // `nil` quando ninguém foi informado: guardar zero afirmaria que a conversa não teve participantes, e o certo é
            // dizer que não se sabe. É o `nil` que faz o cartão cair na detecção por falante.
            participantes: quantidade > 0 ? quantidade : nil
        )

        // Antes de sobrescrever: depois, `metadados` já não tem o nome antigo
        // para comparar, e a foto ficaria presa numa chave que nada mais lê.
        FotosDePessoas.migrarAoEditarNomes(de: metadados.entrevistado, para: novosMetadados.entrevistado)
        FotosDePessoas.migrarAoEditarNomes(de: metadados.entrevistadores, para: novosMetadados.entrevistadores)

        metadados = novosMetadados
        PreferenciasVisuaisDoArquivo.definirMetadados(novosMetadados, para: arquivo.id)
        // A duração não é editável no formulário: vem do próprio áudio.
        aoAtualizarMetadados(tituloLimpo, dataEditada, arquivo.duracao)
        aoAlterarPreferenciasVisuais()
        editandoInformacoes = false
    }

    private func abrirMoverParaPasta() {
        let pastas = PreferenciasVisuaisDoArquivo.pastas()
        if pastas.isEmpty {
            nomeDaPasta = ""
            criandoPastaParaMover = true
        } else {
            escolhendoPastaDestino = true
        }
    }

    /// A lista de pastas, rolável, com a atual marcada.
    private var seletorDePasta: some View {
        VStack(alignment: .leading, spacing: PapagaioTema.Espaco.curto) {
            Text("Mover para pasta".localized)
                .font(.caption.weight(.bold))
                .foregroundStyle(PapagaioTema.textoSecundario)
                .textCase(.uppercase)
                .padding(.horizontal, PapagaioTema.Espaco.curto)

            ScrollView {
                VStack(spacing: 0) {
                    ForEach(PreferenciasVisuaisDoArquivo.pastas(), id: \.self) { nome in
                        Button {
                            moverParaPasta(nome)
                            escolhendoPastaDestino = false
                        } label: {
                            HStack(spacing: PapagaioTema.Espaco.curto) {
                                Image(systemName: "folder.fill")
                                    .font(.system(size: 12))
                                    .foregroundStyle(AparenciaDasPastas.corResolvida(de: nome))

                                Text(nome)
                                    .font(.callout)
                                    .foregroundStyle(PapagaioTema.texto)
                                    .lineLimit(1)
                    .minimumScaleFactor(0.82)

                                Spacer(minLength: PapagaioTema.Espaco.curto)

                                if nome == pasta {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(PapagaioTema.destaqueEscuro)
                                }
                            }
                            .padding(.horizontal, PapagaioTema.Espaco.curto)
                            .frame(height: PapagaioTema.Altura.compacta)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            // Teto de altura em vez de crescer sem fim: com trinta pastas o popover viraria uma coluna do tamanho da tela.
            .frame(maxHeight: 220)

            SeparadorPapagaio()

            Button("Criar nova pasta…".localized, systemImage: "folder.badge.plus") {
                escolhendoPastaDestino = false
                nomeDaPasta = ""
                DispatchQueue.main.async { criandoPastaParaMover = true }
            }
            .buttonStyle(.plain)
            .font(.callout)
            .foregroundStyle(PapagaioTema.destaqueEscuro)
            .padding(.horizontal, PapagaioTema.Espaco.curto)

            if pasta != nil {
                Button("Remover da pasta".localized, systemImage: "folder.badge.minus") {
                    pasta = nil
                    PreferenciasVisuaisDoArquivo.definirPasta(nil, para: arquivo.id)
                    aoAlterarPreferenciasVisuais()
                    escolhendoPastaDestino = false
                }
                .buttonStyle(.plain)
                .font(.callout)
                .foregroundStyle(PapagaioTema.perigo)
                .padding(.horizontal, PapagaioTema.Espaco.curto)
            }
        }
        .padding(PapagaioTema.Espaco.medio)
        .frame(width: 260)
    }

    private func moverParaPasta(_ nome: String) {
        let limpa = nome.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !limpa.isEmpty else { return }
        pasta = limpa
        PreferenciasVisuaisDoArquivo.definirPasta(limpa, para: arquivo.id)
        aoAlterarPreferenciasVisuais()
    }

    private func alternarFavorito() {
        withAnimation(.snappy(duration: 0.16)) {
            favorito.toggle()
        }
        PreferenciasVisuaisDoArquivo.definirFavorito(favorito, para: arquivo.id)
        aoAlterarPreferenciasVisuais()
    }

    private func sincronizarPreferenciasVisuais() {
        favorito = PreferenciasVisuaisDoArquivo.favorito(arquivo.id)
        pasta = PreferenciasVisuaisDoArquivo.pasta(arquivo.id)
        corDaFaixaEscolhida = AparenciaDoCartao.cor(arquivo.id)
        faixaSemCor = AparenciaDoCartao.semCor(arquivo.id)
        CorDominanteDeImagem.esquecer(arquivo.id.rawValue.uuidString)
        bannerURL = AparenciaDoCartao.banner(arquivo.id)
        ajusteDaImagem = AparenciaDoCartao.ajuste(arquivo.id)
        metadados = PreferenciasVisuaisDoArquivo.metadados(arquivo.id)
    }

    /// Salva o dossiê da conversa numa pasta escolhida pela pessoa. O mesmo pacote do compartilhamento — documento e áudio juntos —, mas indo para o disco em vez
    /// de para o painel do sistema. São coisas diferentes: compartilhar é mandar para alguém, baixar é ficar com uma cópia, e o menu da pasta já oferecia as duas.
    private func baixar() {
        #if os(macOS)
        // O destino vem primeiro: montar o pacote (cópia do áudio + zip, até gigabytes) antes de a pessoa escolher a pasta era
        // trabalho jogado fora num "Cancelar" — e rodava na thread principal.
        let painel = NSOpenPanel()
        painel.title = String(format: "Escolha onde salvar %@".localized, titulo)
        painel.prompt = "Salvar aqui".localized
        painel.canChooseFiles = false
        painel.canChooseDirectories = true
        painel.canCreateDirectories = true
        guard painel.runModal() == .OK, let destino = painel.url else { return }

        let arquivoParaExportar = arquivo
        let audioParaExportar = urlDeAudio
        Task { @MainActor in
            do {
                try await Task.detached {
                    let pacote = try DossieDaConversa.pacoteComAudio(
                        arquivo: arquivoParaExportar,
                        audioPrincipal: audioParaExportar
                    )
                    defer { DossieDaConversa.descartarArquivoTemporario(pacote) }
                    let acesso = destino.startAccessingSecurityScopedResource()
                    defer { if acesso { destino.stopAccessingSecurityScopedResource() } }
                    try CopiaSegura.copiar(
                        pacote,
                        substituindo: destino.appendingPathComponent(pacote.lastPathComponent)
                    )
                }.value
            } catch {
                let alerta = NSAlert()
                alerta.messageText = "Não foi possível salvar".localized
                alerta.informativeText = error.localizedDescription
                alerta.alertStyle = .warning
                alerta.runModal()
            }
        }
        #endif
    }

    private func compartilhar() {
        #if os(macOS)
        // Uma ação só: documento e áudio juntos, e no mesmo painel a opção de
        // salvar em pasta. O áudio cru sozinho não dizia nada a quem recebe.
        let arquivoParaExportar = arquivo
        let audioParaExportar = urlDeAudio
        Task { @MainActor in
            let itens: [Any]
            do {
                // Fora da thread principal, como a tela de detalhe já fazia.
                itens = [try await Task.detached {
                    try DossieDaConversa.pacoteComAudio(
                        arquivo: arquivoParaExportar,
                        audioPrincipal: audioParaExportar
                    )
                }.value]
            } catch {
                if let destino = try? DossieDaConversa.markdownTemporario(arquivo: arquivoParaExportar) {
                    itens = [destino]
                } else {
                    itens = [DossieDaConversa.gerar(arquivo: arquivoParaExportar)]
                }
            }

            let picker = NSSharingServicePicker(items: itens)
            let opcoes = OpcoesDeCompartilhamento(arquivos: itens.compactMap { $0 as? URL })
            delegadoDeCompartilhamento = opcoes
            picker.delegate = opcoes
            guard let view = NSApp.keyWindow?.contentView else {
                itens.compactMap { $0 as? URL }.forEach(DossieDaConversa.descartarArquivoTemporario)
                return
            }
            picker.show(relativeTo: view.bounds, of: view, preferredEdge: .maxY)
        }
        #endif
    }
}

/// Mostre até três círculos para manter as iniciais legíveis. +N indica os demais, disponíveis na lista completa.
struct PilhaDeParticipantes: View {
    let nomes: [String]
    var diametro: CGFloat = 30

    /// Quem está sob o cursor agora.
    @State private var emDestaque: String?

    private static let maximo = 4

    var body: some View {
        // Lado a lado, sem sobreposição: sobrepostos, metade de cada rosto ficava escondida atrás do vizinho — e rosto pela
        // metade não se reconhece. O ganho de espaço não valia o que se perdia.
        HStack(spacing: PapagaioTema.Espaco.minimo) {
            ForEach(Array(nomes.prefix(Self.maximo).enumerated()), id: \.offset) { _, nome in
                AvatarDePessoa(nome: nome, diametro: diametro)
                    .opacity(emDestaque == nil || emDestaque == nome ? 1 : 0.5)
                    // A legenda é do rosto, e não da fileira: presa ao avatar, ela nasce centrada nele sozinha — do mesmo jeito
                    // que a legenda dos atalhos da barra nasce centrada no ícone.
                    .overlay(alignment: .top) {
                        if emDestaque == nome {
                            legenda(nome)
                                .offset(y: diametro + PapagaioTema.Espaco.minimo)
                        }
                    }
                    // Sem isto a legenda de um rosto passaria por baixo do rosto seguinte, que é desenhado depois dele.
                    .zIndex(emDestaque == nome ? 10 : 0)
                    .onHover { dentro in
                        withAnimation(.easeOut(duration: 0.12)) {
                            emDestaque = dentro ? nome : (emDestaque == nome ? nil : emDestaque)
                        }
                    }
            }

            if nomes.count > Self.maximo {
                Text("+\(nomes.count - Self.maximo)")
                    .font(.system(size: diametro * 0.38, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: diametro, height: diametro)
                    .background(PapagaioTema.textoSecundario, in: Circle())
                    .overlay { Circle().stroke(PapagaioTema.superficie, lineWidth: 2) }
                    .help(nomes.dropFirst(Self.maximo).joined(separator: ", "))
            }
        }
    }

    /// O overlay local acompanha o avatar e tem espaço livre abaixo. A barra precisa da legenda global porque a faixa de 36 pt a recortaria.
    private func legenda(_ nome: String) -> some View {
        Text(nome)
            .font(.caption2.weight(.semibold))
            // O nome na cor do próprio rosto: é o que amarra o rótulo ao
            // círculo de onde ele saiu quando há quatro deles lado a lado.
            .foregroundStyle(AvatarDePessoa.corDeAcento(de: nome))
            .lineLimit(1)
                    .minimumScaleFactor(0.82)
            .fixedSize(horizontal: true, vertical: true)
            .padding(.horizontal, PapagaioTema.Espaco.curto)
            .padding(.vertical, PapagaioTema.Espaco.minimo)
            .background(PapagaioTema.superficie, in: Capsule())
            .overlay {
                Capsule().stroke(PapagaioTema.borda.opacity(0.92), lineWidth: 1)
            }
            .shadow(color: .black.opacity(0.08), radius: 8, x: 0, y: 3)
            .transition(.opacity.combined(with: .scale(scale: 0.96)))
            // A legenda não recebe cliques: o alvo continua sendo a linha, que abre a ficha.
            .allowsHitTesting(false)
    }
}

/// A pastilha da pasta no cartão da conversa, na cor escolhida para a pasta. Não usa `SeloDeStatus` porque aquele componente só
/// aceita a paleta fechada de estados — sucesso, aviso, erro, neutro. Aqui a cor é dado do usuário.
struct SeloDaPastaDoCartao: View {
    let nome: String
    /// Levar para a pasta. `nil` onde a pastilha é só rótulo — no exemplo das Configurações, por exemplo.
    var aoAbrir: (() -> Void)?

    @State private var cor: Color = PapagaioTema.destaque
    @State private var semCor = false
    @State private var imagem: NSImage?
    @State private var ajuste: AjusteDeImagem = .preencher

    /// A miniatura da pasta, quando ela usa imagem em vez de cor. Sem isto a pastilha mostrava um ícone de pasta colorido para
    /// uma pasta que a pessoa identificou por foto — dois vocabulários diferentes para a mesma pasta, um em cada tela.
    @ViewBuilder
    private var marca: some View {
        if let imagem {
            ImagemDeFundo(
                imagem: imagem,
                ajuste: ajuste,
                corDeFundo: PapagaioTema.superficieSuave,
                comVeu: false
            )
            .frame(width: 22, height: 22)
            .clipShape(Circle())
            // Um anel na cor da pasta em volta da foto: é o que faz a cor
            // aparecer mesmo quando a miniatura ocupa o lugar do ícone.
            .overlay {
                if !semCor {
                    Circle().stroke(cor, lineWidth: 1.5)
                }
            }
        } else {
            Image(systemName: "folder.fill")
                .foregroundStyle(semCor ? PapagaioTema.textoSecundario : cor)
        }
    }

    /// Imagem e cor convivem: quem manda é "sem cor", não a imagem. Antes a imagem apagava a cor, na suposição de que uma tivesse substituído a outra. Com "Sem cor" existindo como escolha
    /// própria, a suposição virou erro: a pasta com foto **e** cor chegava aqui cinza, perdendo a cor que a pessoa tinha escolhido de propósito. Só quem pediu para não ter cor fica neutro.
    private var selo: some View {
        HStack(spacing: PapagaioTema.Espaco.minimo) {
            marca

            Text(nome)
                .lineLimit(1)
                    .minimumScaleFactor(0.82)
        }
        .font(PapagaioTema.Tipo.rotulo)
        .foregroundStyle(semCor ? PapagaioTema.texto : cor)
        .fixedSize(horizontal: true, vertical: false)
        .padding(.horizontal, PapagaioTema.Espaco.medio)
        .padding(.leading, imagem == nil ? 0 : -PapagaioTema.Espaco.curto)
        .frame(height: PapagaioTema.Altura.compacta)
        .background(
            semCor ? PapagaioTema.superficieSuave : cor.opacity(0.14),
            in: Capsule()
        )
    }

    var body: some View {
        Group {
            if let aoAbrir {
                // A pastilha diz onde a conversa está; clicar nela é o gesto natural de "me leva lá". Sem isso, era um rótulo
                // bonito que obrigava a voltar até Pastas e procurar o nome na grade.
                Button(action: aoAbrir) {
                    selo.contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(String(format: "Abrir a pasta %@".localized, nome))
            } else {
                selo
            }
        }
        .onAppear(perform: sincronizar)
        .onChange(of: nome) { _, _ in sincronizar() }
    }

    private func sincronizar() {
        cor = AparenciaDasPastas.corResolvida(de: nome)
        semCor = AparenciaDasPastas.semCor(de: nome)
        ajuste = AparenciaDasPastas.ajuste(de: nome)
        imagem = AparenciaDasPastas.capa(de: nome) == nil
            ? nil
            : AparenciaDasPastas.imagem(de: nome)
    }
}



/// Compartilhe fracao(decorrido:estimativa:) com a barra para manter as duas leituras de progresso sincronizadas.
struct TarjaDeProgressoDoCartao: View {
    let cor: Color
    let inicio: Date
    let estimativa: TimeInterval

    /// Separe o progresso desenhado do relógio real para animar desde zero quando um cartão entra na tela com trabalho em andamento.
    @State private var fracaoExibida: Double = 0

    var body: some View {
        TimelineView(.periodic(from: inicio, by: 1)) { contexto in
            let fracao = BarraDeProgressoDoProcessamento.fracao(
                decorrido: contexto.date.timeIntervalSince(inicio),
                estimativa: estimativa
            )

            GeometryReader { geometria in
                let alturaPreenchida = max(6, geometria.size.height * fracaoExibida)

                ZStack(alignment: .bottom) {
                    Rectangle().fill(cor.opacity(0.22))

                    Rectangle()
                        .fill(cor)
                        .frame(height: alturaPreenchida)
                }

                // O número sobe junto com o preenchimento, e não fica parado no meio da tarja — é ele quem "anda" com a barra, não um rótulo estático do
                // lado. `.position`, e não alinhamento + offset: os dois combinados ficam difíceis de acertar o sinal certo; posição absoluta é direta.
                Text("\(Int((fracaoExibida * 100).rounded()))%")
                    .font(.system(size: 10, weight: .bold))
                    .monospacedDigit()
                    // O branco com sombra mantém contraste sobre o preenchimento sólido e a trilha a 22% de opacidade.
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.55), radius: 1.5)
                    .fixedSize()
                    .rotationEffect(.degrees(-90))
                    .position(
                        x: geometria.size.width / 2,
                        // 12pt abaixo do topo do preenchimento: perto da ponta de cima, sem sair da área colorida em quase
                        // nenhum estágio do andamento.
                        y: max(12, geometria.size.height - alturaPreenchida + 12)
                    )
            }
            .animation(.easeOut(duration: 0.3), value: fracaoExibida)
            .onChange(of: fracao) { _, novaFracao in
                fracaoExibida = novaFracao
            }
            .onAppear {
                guard fracao > 0 else { return }
                // A entrada é mais lenta que o tique normal (0.3s): 0% até a fração real é um salto maior que "mais um segundo
                // se passou", e merece se notar como uma subida, não um pulo.
                withAnimation(.easeOut(duration: 0.7)) {
                    fracaoExibida = fracao
                }
            }
        }
        // Mais espessa que a tarja parada (4pt): em processamento ela é o único sinal de que algo está acontecendo, e precisa se notar sem precisar ler a
        // porcentagem. Ainda dentro do cartão — quem arredonda as pontas é o `.clipShape` do cartão, então ela nunca escapa do canto mesmo mais grossa.
        .frame(width: CartaoDeConversa.larguraMaximaDaTarja)
    }
}

/// Mostre só a porcentagem em movimento. A estimativa de duração restante é menos confiável.
struct BarraDeProgressoDoProcessamento: View {
    let inicio: Date
    let estimativa: TimeInterval

    var body: some View {
        // `TimelineView` porque o progresso é função do relógio, não de estado: sem uma batida de fora, a barra ficaria
        // congelada até a fase mudar — e a fase muda duas vezes em vários minutos.
        TimelineView(.periodic(from: inicio, by: 1)) { contexto in
            corpo(fracao: Self.fracao(
                decorrido: contexto.date.timeIntervalSince(inicio),
                estimativa: estimativa
            ))
        }
    }

    private func corpo(fracao: Double) -> some View {
        VStack(alignment: .leading, spacing: PapagaioTema.Espaco.minimo) {
            GeometryReader { geometria in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(PapagaioTema.superficieSuave)

                    Capsule()
                        .fill(PapagaioTema.destaque)
                        .frame(width: max(4, geometria.size.width * fracao))
                }
            }
            .frame(height: 4)

            Text("\(Int((fracao * 100).rounded()))%")
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(PapagaioTema.textoSecundario)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .animation(.easeOut(duration: 0.3), value: fracao)
    }

    /// Avance até 90% no tempo estimado. Depois, avance de forma assintótica para sinalizar atividade sem chegar a 100% antes da conclusão.
    static func fracao(decorrido: TimeInterval, estimativa: TimeInterval) -> Double {
        guard estimativa > 0, decorrido > 0 else { return 0 }

        if decorrido < estimativa {
            return 0.9 * (decorrido / estimativa)
        }

        let excedente = (decorrido - estimativa) / estimativa
        return 0.9 + 0.1 * (1 - exp(-excedente))
    }
}

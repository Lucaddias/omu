# ABR (Astra byte reduction)

## Critérios de aceite

A referência é o commit a5bd6b2. Fixar dispositivo, SO, idioma, conta de teste, versão do corpus, conectividade, estado inicial e duração de cada cenário. Alternar a ordem das versões a cada repetição. Executar no mínimo três pares por cenário em cada plataforma. Registrar erros e repetir o par se houver falha ou divergência funcional.

Somar bytes recebidos e enviados em cada execução. Comparar a soma das medianas por cenário entre versões. O mínimo de aceite é 80% de redução global em cada plataforma. O objetivo adicional é 90%. Para 100 MB de referência, a proposta deve transferir no máximo 20 MB e idealmente até 10 MB. Publicar em separado uso recorrente, primeira utilização e downloads opcionais. Não incluir bootstrap do CI, downloads do laboratório ou tráfego de terceiros no total do app. A economia de um modelo opcional não demonstra a redução global.

## Roteiro

| Cenário | Procedimento por versão | Verificação |
|---|---|---|
| Primeira utilização | Perfil novo, abrir e transcrever o mesmo minuto em português. Contar todos os downloads necessários | Transcrição salva e reaberta, sem resumo obrigatório |
| Recorrente | Biblioteca com 100 conversas, 5 minutos ociosa, pesquisar, abrir dez itens e editar notas | Mesma biblioteca, sem reenvio indevido |
| Gravação | 10 minutos, pausa e retomada, bloquear rede durante a fala, ouvir o texto depois | Nenhum áudio enviado para reconhecimento, texto final persistido |
| Calendar e OAuth | Conta de teste com 8 eventos, repetir com duas páginas e token expirado | Mesmos IDs, participantes, notas e paginação. Uma renovação |
| Equipes | Criar, editar e excluir 10 conversas, repetir sem alterações, expirar marcador e provocar conflito | Comparar textos e exclusões em dois clientes, inclusive registros legados |
| MCP e resumo | Importar a mesma reunião e solicitar o mesmo resumo em ambas as versões | Mesmas operações concluídas, sem misturar com modo offline |
| Modelos opcionais | Instalar cada variante, interromper a 50%, retomar, reabrir e remover | SHA-256 correto, sem download em cache válido, recuperação de arquivo corrompido |

## Coleta

No macOS, executar para cada par com o PID do processo em execução. Iniciar as ações após o aviso do coletor. Para início a frio, usar uma captura que inclua o lançamento. Manter apenas dados agregados, sem conteúdo, URLs ou credenciais.

```sh
python3 Scripts/abr.py medir base.json biblioteca "$PID_BASE" 300
python3 Scripts/abr.py medir proposta.json biblioteca "$PID_PROPOSTA" 300
python3 Scripts/abr.py comparar base.json proposta.json
python3 -m unittest Scripts.tests.test_abr
```

O comando comparar retorna a fração observada em reducao, informa atingiu_80 e atingiu_90 separadamente e termina com código 1 abaixo de 80%. Esses indicadores valem somente para os cenários fornecidos. A aceitação global exige a matriz completa, com as mesmas funcionalidades e dados nas duas versões.

O coletor usa contadores cumulativos de nettop por PID. Ele rejeita PID ausente, contadores decrescentes e séries incompatíveis. Para a validação global, cruzar com captura de rede isolada e Instruments no Mac e no iPhone. Incluir tráfego delegado a serviços do sistema como CloudKit, sem somar novamente os bytes já medidos. Se não for possível atribuir o tráfego, declarar a cobertura parcial. Não substituir uma captura ausente por zero.

### HTTP do próprio app

Para inspecionar uma compilação Debug, definir `OMU_ABR_HTTP=1` no ambiente do processo e abrir o fluxo de logs antes do cenário. Os contadores de Calendar, OAuth Google, OAuth Granola, MCP e modelos começam em zero a cada abertura do app. Não gravam URLs, tokens, texto de conversas, nomes de arquivos nem corpos HTTP.

```sh
log stream --info --predicate 'subsystem == "PapagaioCore" AND category == "ABR-HTTP"'
python3 Scripts/avaliacao/trafego-http.py
```

Cada linha informa um total acumulado por processo e canal. Subtrair o último valor anterior ao cenário do último valor posterior no mesmo PID. Não somar linhas cumulativas. Uma transação de rede inclui os bytes de cabeçalhos e corpos informados por URLSessionTaskMetrics, inclusive respostas de redirecionamento. Leituras do cache local aparecem em cache, sem somar tráfego. Valores negativos ou origens desconhecidas incrementam incompletas. Ausência de linha ou perda de eventos não é evidência suficiente de consumo zero.

A medição HTTP complementa a captura por processo. Não somar as duas fontes. TLS, pacotes IP, serviços externos ao processo, navegador de autenticação, CloudKit e Private Cloud Compute exigem validação adicional. O app não ativa o medidor em Release.

#### Teste de transferência

Em três execuções no Mac, a origem HTTP local retornou 65.536 bytes de conteúdo sintético. A resposta compactada com redirecionamento registrou 416 bytes recebidos e 510 enviados. Um arquivo de modelo sintético sem compressão registrou 65.675 recebidos e 251 enviados. Reutilizá-lo após validar o hash não gerou outra transação. Partindo de um arquivo parcial de 32.768 bytes, a retomada registrou 32.960 recebidos e 272 enviados. O teste verificou o conteúdo final e a identidade do arquivo por SHA-256. Os valores dependem da versão do sistema e dos cabeçalhos. Não são resultados de serviços reais.

### Validação global

Executar `python3 Scripts/abr.py global base.json proposta.json` para validar a matriz agregada. O formato tem duas chaves de primeiro nível, `macOS` e `iOS`. Cada uma contém os cenários `primeiro_uso`, `biblioteca`, `gravacao`, `resumo` e `modelos`. O macOS também exige `calendar`, `equipes` e `mcp`. Usar o mesmo modelo opcional nas versões comparadas. Medir os demais tamanhos à parte, pois o catálogo da referência é diferente.

Cada cenário contém uma lista com pelo menos três execuções por versão. Registrar estes campos por execução.

| Campo | Origem |
|---|---|
| rx, tx | Inteiros em bytes, incluindo tráfego delegado deduplicado |
| segundos | Tempo total do cenário, igual nos pares, mínimo de 300 na biblioteca e 600 na gravação |
| ambiente | Identificador anônimo do conjunto fixo de equipamento, sistema, conta, rede e dados |
| funcional | Verdadeiro apenas depois de verificar a equivalência funcional |
| inclui_servicos | Verdadeiro somente após conferir os serviços de sistema associados ao app |
| sha256_captura | SHA-256 em hexadecimal minúsculo da evidência local exclusiva da execução |

O comando verifica formato e unicidade dos identificadores. A conferência dos bytes com os arquivos originais e das declarações funcionais é responsabilidade de quem revisa a captura. Não versionar arquivos brutos. Usar equipamento e contas de teste isolados, pois o perfil Network do Instruments pode registrar dados pessoais de outros processos. Em caso de dúvida sobre a atribuição, manter a medição parcial.

O relatório separa o uso recorrente do primeiro uso e dos modelos. O código de saída 0 exige pelo menos 80% no conjunto de cada plataforma. O código 1 indica redução insuficiente e o código 2 indica evidência ausente ou inconsistente. O resultado de 90% também é calculado por plataforma.

## Fala

Medir WER microagregada com a mesma normalização do papagaio-eval, somando inserções, remoções e substituições e dividindo pelo total de palavras de referência. Comparar cada tamanho com Turbo no mesmo corpus em português. Repetir com reuniões, sotaques, ruído e termos técnicos. Registrar memória de pico, tamanho e velocidade. Não inferir qualidade pelo tamanho.

Para atraso, reproduzir áudio em tempo real com marcas de fim de palavra e registrar o primeiro quadro em que cada palavra correta aparece, inclusive após pausa e reinício. Relatar p50, p95, máximo, palavras omitidas e revisões. Exigir máximo de 2 s, sem excluir omissões da análise de qualidade. Separar primeira fala e estado aquecido. Velocidade de processamento em lote não mede esse atraso.

## Evidência parcial

Em uma agenda sintética de oito eventos, URL e JSON sem compressão somaram 4.905 bytes antes e 2.090 depois. O teste preserva os dados importados. A conta exclui cabeçalhos, TLS e compressão. Falta captura global pareada.

## Avaliação de modelos em português

Apple M5 com 10 núcleos, Xcode 27.2, build Debug, 100 falas do conjunto de teste Multilingual LibriSpeech em português (facebook/multilingual_librispeech, revisão 2e83e61, CC BY 4.0). Foram 1.574,128 s de áudio e 3.728 palavras de referência. O mesmo avaliador processou os quatro pesos com detecção automática de idioma. A coluna de velocidade representa processamento de arquivo após a carga, sem captura nem interface.

| Modelo | Bytes do peso | Substituições | Remoções | Inserções | WER | Velocidade |
|---|---:|---:|---:|---:|---:|---:|
| Tiny Q5_1 | 32.152.673 | 1.063 | 108 | 223 | 37,4% | 95,0× |
| Base Q5_1 | 59.707.625 | 697 | 106 | 121 | 24,8% | 75,9× |
| Small Q5_1 | 190.085.487 | 398 | 76 | 73 | 14,7% | 35,1× |
| Large v3 Turbo Q5_0 | 574.041.195 | 144 | 44 | 20 | 5,6% | 10,5× |

O Small reduz o download em 66,9% frente ao Turbo e aumenta a WER em 9,1 pontos percentuais. Nenhum dos modelos menores igualou o Turbo neste conjunto. As amostras são de fala lida. Não extrapolar os resultados para reuniões, outros idiomas ou aparelhos.

Para repetir, preparar o corpus com Scripts/avaliacao/preparar-dados.py e colocar os quatro pesos validados na pasta de fixtures. A medição original usou diretórios isolados com um link para cada peso sob o nome esperado pelo avaliador anterior. A opção abaixo registra o nome real no relatório.

```sh
cd PapagaioCore
swift build --product papagaio-eval
for modelo in tiny base small turbo; do
  .build/debug/papagaio-eval run --whisper "$modelo" --somente transcricao \
    --modelos "$HOME/OmuPerf/fixtures/modelos" --limite 100 --saida "/tmp/abr-$modelo.json"
done
```

A prévia de voz usa o microfone e o reconhecimento local da Apple, mesmo quando a transcrição final usa Whisper. O idioma precisa estar disponível no sistema. Em Debug, acompanhar as estimativas com o comando abaixo. As amostras usam o fim do último segmento temporizado e a posição atual do gravador. Não incluem a renderização da tela. Ausência de registros significa ausência de medida.

```sh
log stream --info --predicate 'subsystem == "PapagaioCore" AND category == "TranscricaoAoVivo"'
```

## Apple no dispositivo

O reconhecimento usa SpeechAnalyzer se o idioma já está instalado. Caso contrário, tenta o reconhecimento local do SFSpeechRecognizer com autorização, sem solicitar modelos remotos. A leitura em voz alta usa o sintetizador da Apple sob demanda.

No mesmo M5, o SpeechAnalyzer pt_BR obteve WER de **8,4%** nas duas execuções das 100 falas. Na primeira houve 226 substituições, 51 remoções e 37 inserções em 3.728 palavras. O CER foi 3,1%. A avaliação inclui a preparação do analisador no tempo de processamento. Não houve pré-carga separada. O sistema já tinha o idioma instalado e o app não precisou baixar um peso do catálogo. O nettop não listou o PID do avaliador na tentativa de coleta. O tráfego desse ensaio ficou sem medida.

### Leitura, transcrição e primeiro uso

Validação funcional local, sem microfone, sem som e sem contas. Usa só a voz pt-BR e o idioma pt_BR do Speech já instalados no sistema. Nenhum teste baixa voz, idioma ou peso.

- A leitura em voz alta escolhia a voz pelo idioma do sistema. Num Mac em `en_BR`, `AVSpeechSynthesisVoice.currentLanguageCode()` devolve `en-US`, e uma transcrição em português saía com pronúncia inglesa. Agora a voz segue o idioma detectado no texto (`NLLanguageRecognizer`, local), de preferência na região do sistema, e cai na voz do sistema se não houver voz instalada no idioma.
- A voz pt-BR sintetiza em memória com `AVSpeechSynthesizer.write`, sem reprodução: PCM Float32 a 22.050 Hz, pico acima de 0,05 e RMS acima de 0,005 numa frase de mais de 1 s. Parar no primeiro buffer encerra a síntese antes do fim.
- Com um sintetizador de teste, `lendo` fica falso com texto vazio, só termina na última fala, volta a falso ao parar, e o cancelamento atrasado de uma leitura anterior não encerra a nova.
- Ida e volta: a fala sintetizada em pt-BR é reconhecida pelo SpeechAnalyzer pt_BR com as palavras esperadas.
- Primeiro uso pelo caminho do app (`Biblioteca.registrar` → fila → pipeline): preferências novas escolhem Apple, o modo de resumo começa local, a pasta de modelos começa e termina vazia, a fixture sintética `fala_ola_mundo.wav` é transcrita com `apple-speech-local`, a transcrição fica no repositório e o estado é "transcrito", sem resumo.

Comandos, numa cópia isolada da ponta:

```sh
OMU_TESTAR_SPEECH=1 swift test --filter "LeituraEmVozAltaTests|TranscricaoAppleTests|ReproducaoTests"   # em PapagaioCore
./Scripts/testa-papagaio-core.sh
PAPAGAIO_TEST_MODE=1 TEST_RUNNER_OMU_TESTAR_SPEECH=1 xcodebuild -project Loro.xcodeproj -scheme Loro -destination platform=macOS test
xcodebuild -project Loro.xcodeproj -scheme OmuIOS -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
```

Resultado num Mac com macOS 27.2: 21 testes no filtro, 306 + 20 no PapagaioCore e 202 no app passaram, e o build iOS genérico concluiu. Sem `OMU_TESTAR_SPEECH=1`, os testes que dependem do Speech ficam desligados, como na CI. Os testes de voz ficam desligados quando não há voz pt instalada.

Não verificado: a leitura audível de ponta a ponta (`speak`), a escolha de voz no iPhone, a primeira abertura da interface, permissões do sistema numa conta nova e o comportamento sem o idioma pt_BR instalado. Neste último caso o código tenta o SFSpeechRecognizer local, que pede autorização. Não foi executado para não alterar permissões do sistema.

### Prévia em tempo real

O gerador usa a voz Luciana para produzir 12 frases com palavras finais distintas. O fim de cada frase corresponde à última amostra com amplitude absoluta acima de 100 em PCM Int16. A reprodução grava 20 ms por vez em um WAV aberto, na velocidade da fala. O teste usa o mesmo leitor da gravação e mede a primeira hipótese que contém a palavra final no MainActor. Uma marca anterior ao fim da palavra conta como atraso zero. O teste falha se faltar uma marca ou o atraso ultrapassar dois segundos.

| Execução | Palavras finais reconhecidas | Mediana inferior | Máximo |
|---|---:|---:|---:|
| 1 | 12 de 12 | 436 ms | 973 ms |
| 2 | 12 de 12 | 496 ms | 945 ms |
| 3 | 12 de 12 | 483 ms | 945 ms |

As 36 observações tiveram mediana de 502 ms e p95 de 945 ms. O teste não cobre todas as palavras, captura física, desenho do quadro, sotaques ou ruído. O limite de dois segundos foi observado nesse recorte. A validação completa requer a medição ponta a ponta descrita acima.

#### Sessão longa com pausas

A opção `--longa` acrescenta 24 frases (36 no total, cerca de 88 s de fala) e suspende a escrita do WAV por 3 s antes da 13ª frase e por 5 s antes da 25ª, como uma pausa da gravação. Durante a suspensão o relógio de referência para e as hipóteses são descartadas. Três execuções no mesmo M5, sem outra carga de CPU:

| Execução | Palavras finais reconhecidas | Mediana inferior | Máximo | Após 3 s | Após 5 s |
|---|---:|---:|---:|---:|---:|
| 1 | 35 de 36 | 481 ms | 958 ms | 132 ms | 211 ms |
| 2 | 35 de 36 | 483 ms | 977 ms | 95 ms | 234 ms |
| 3 | 35 de 36 | 492 ms | 979 ms | 94 ms | 213 ms |

As 105 marcas reconhecidas tiveram mediana de 483 ms, p95 de 942 ms e máximo de 979 ms. A palavra "pão" ("Ela saiu para comprar pão") não apareceu em nenhuma das três execuções, então o comando terminou com código 1. A omissão conta contra a qualidade e não entra nas latências. Nenhuma palavra reconhecida passou de dois segundos.

##### Omissão de "pão"

Uma quarta execução registrou todas as hipóteses, sem alterar corpus nem critério: 35 de 36, máximo de 948 ms. As 45 hipóteses com a frase traziam "comprar Pelo", inclusive a frase final do SpeechAnalyzer. Não é perda de hipótese nem falha da medição. O texto foi reconhecido com outra palavra.

| Verificação | Resultado |
|---|---|
| Formato entregue ao analisador | Igual a `bestAvailableAudioFormat`: 1 canal, 16 kHz, Int16 |
| Corte do fim da fala no gerador | 0,19 s descartados após a última amostra acima de 100; havia pico de 12.076 nos 100 ms anteriores |
| Sem `.fastResults` | Continuou "Pelo"; 31 de 36 e máximo de 11,1 s. Descartado |
| Transcrição em lote do mesmo áudio | "comprar panlo" |
| Só as frases 28 a 30, em tempo real | "Pelo", "Pan", "Plo"; 2 de 3 |
| Frases 24 a 30, em tempo real | Uma hipótese com "pão" em 295 ms, depois "Ple" e "panle"; 7 de 7 |
| Frases 13 a 30, em tempo real | "Ple" e "Pan"; "pão" só numa revisão a 6.001 ms; 18 de 18, código 1 |

O reconhecedor do sistema alterna entre "pão" e formas como "Pelo" conforme o contexto, também no lote. O app não controla esse modelo. Não foi encontrada causa no leitor do WAV, no formato ou no relógio da medição. Usar `contextualStrings` com a palavra esperada mascararia a omissão e não foi feito. Os recortes são execuções únicas e não substituem o roteiro de 36 frases.

```sh
python3 Scripts/avaliacao/previa-apple.py /tmp/abr-previa
python3 Scripts/avaliacao/previa-apple.py --longa /tmp/abr-longa
cd PapagaioCore
swift run papagaio-eval run --apple pt_BR --somente transcricao --limite 100 --saida /tmp/abr-apple.json
swift run papagaio-eval previa-apple /tmp/abr-previa
swift run papagaio-eval previa-apple /tmp/abr-longa
OMU_TESTAR_SPEECH=1 swift test --filter reconhecerFixtureComSpeechAnalyzer
```

## Edições rápidas no CloudKit

O teste `agruparEdicoesDaMesmaConversa` cria uma conversa sem mídia, faz dez renomeações em sequência, aguarda a fila e salva título, trechos e metadados novamente sem alterações. O banco é SwiftData em memória e o transporte é um simulador local. A fila persiste as revisões e aguarda 350 ms antes de iniciar o envio, sem prolongar a janela a cada tecla. A última revisão deve estar no banco e no conteúdo transmitido.

Em três execuções do código de f565e45, a soma do tamanho dos JSONs entregues ao transporte foi 4.303, 4.301 e 4.276 bytes, com 13 envios em cada execução. Com agrupamento, a sequência foi 331, 331 e 331 bytes, com um envio por execução. A redução das medianas foi 92,3% neste cenário. Para reproduzir a comparação, registrar a soma de `transporte.tamanhosEnviados` no fim do teste em ambas as versões, mantendo o mesmo teste e substituindo as asserções de quantidade por registros na versão antiga.

Essa medida cobre apenas o corpo enviado ao transporte simulado. Não mede os bytes recebidos, o protocolo CloudKit nem o tráfego global. As metas globais de 80% e 90% continuam sem comprovação.

### Formato do conteúdo

Em produção, o `CKAsset` da conversa continua sendo JSON, o mesmo formato que as versões anteriores do app decodificam. Uma versão intermediária deste PR passou a gravar sempre o formato compactado `OMZ1`. Versões anteriores não o leem. Numa equipe com versões mistas, elas ignoravam essas conversas e mantinham o marcador, então baixavam os mesmos registros a cada atualização. Não existe negociação de capacidades entre os membros da equipe, então a escrita compactada ficou restrita à simulação local. Ela só é usada quando `SincronizadorDaBibliotecaCloudKit(transporte:formato:)` recebe `.compactadoOMZ1`. O app não faz isso.

A leitura aceita JSON, `OMZ1` e os registros legados com `Arquivo`. No `OMZ1`, a marca é seguida do tamanho do JSON em UInt32 little-endian e do fluxo LZFSE. A descompressão escreve num buffer do tamanho declarado mais um byte. Um tamanho declarado acima de 64 MiB, um resultado maior ou menor que o declarado e um fluxo truncado invalidam o registro. Na escrita, um JSON acima do limite ou que não diminui com a compressão segue sem cabeçalho. O teste `payloadCompactadoLimitesEIntegridade` cobre esses casos, e `payloadPadraoEhJSONCompativel` confirma que o envio padrão decodifica com `JSONDecoder` direto, como em a5bd6b2.

Para usar `OMZ1` em produção seria preciso um registro de capacidades por participante, publicado no esquema do CloudKit. Também seria preciso tratar participantes pendentes e quem entra depois com uma versão antiga. Isso não foi implementado.

### Eco do próprio envio

Depois de um envio, a zona devolve o mesmo registro na consulta seguinte. A referência baixava o anexo inteiro e só então o descartava como eco.

Agora o transporte guarda, em memória, a `recordChangeTag` que o servidor devolve ao salvar ou ao entregar o conteúdo completo de um registro. A chave é o banco, o dono e o nome da zona e o nome do registro. Junto fica a revisão exata do payload. O conteúdo só deixa de ser baixado quando quatro condições valem ao mesmo tempo. A consulta de alterações devolve a mesma etiqueta. O campo `atualizadoEm` do registro difere menos de 1 ms da revisão guardada. A biblioteca conhece essa revisão exata, por ter enviado a revisão daqui ou aplicado a remota a uma conversa local. A zona tem pelo menos uma versão comprovada. Nesse caso a primeira leitura pede só a data e os campos de sistema, e o conteúdo do restante vem numa segunda leitura, em lotes de até 200. Sem versão comprovada na zona, por exemplo depois de reiniciar o app, a consulta é a de antes, numa única requisição. O formato gravado e a leitura por clientes anteriores não mudam, e nenhum campo novo foi criado no esquema.

A versão anterior deste filtro (3a8864f) comparava apenas a data do registro com tolerância de 1 ms. A revisão é o relógio de cada dispositivo. Uma edição de outro Mac com data até 1 ms de uma revisão conhecida da mesma conversa era pulada, e o marcador avançava. A edição não voltava a aparecer até uma sincronização completa. O teste `escritaConcorrenteNaoEhEco` reproduz esse caso com desvio de 0 e de 0,4 ms. Ele falha quando a comparação de etiqueta é removida do código. Também verifica que a prova de uma zona não vale para outra.

Entre a primeira e a segunda leitura, o teste `segundaLeituraDoConteudo` cobre três casos. Um registro apagado nesse intervalo não conta como ilegível. A remoção é posterior ao marcador da página e chega na baixa seguinte. Um registro regravado por outro dispositivo segue na versão nova, cuja etiqueta passa a ser a comprovada. Uma falha individual conta como ilegível e mantém o marcador anterior. O teste `ecoReconhecidoPelaRevisao` confirma que só o conteúdo alheio é baixado, que o registro pulado não é tratado como removido e que o marcador avança.

Os filtros seguintes da biblioteca, `PoliticaDeConflitoCloudKit` e a revisão remota já aplicada, já existiam em a5bd6b2. Eles comparam a data completa do payload por igualdade exata, sem tolerância, e não foram alterados. A identidade pela etiqueta e o comportamento da segunda leitura não foram verificados contra o CloudKit real.

### Edições na equipe

O teste `simularTrafegoDeEdicoesABR` usa a mesma conversa de 60 s, com 12 trechos e 132 palavras temporizadas, em três versões. Todas usam SwiftData em memória, a fila persistente real e o transporte simulado, e terminam com uma consulta periódica em que a zona devolve o último envio.

| Versão | Formato | Envio | Eco |
|---|---|---|---|
| Referência (a5bd6b2) | JSON | Cada revisão antes da edição seguinte, depois de `record(for:)` com o anexo anterior | Baixa o anexo inteiro |
| Produção | JSON | Revisões agrupadas na fila, depois de `records(for:desiredKeys: [])` sem anexo | Reconhecido pela etiqueta e pela revisão, sem anexo |
| Laboratório | `OMZ1` | Como a produção | Reconhecido pela etiqueta e pela revisão, sem anexo |

Em a5bd6b2, `salvar` buscava o registro com `banco.record(for:)`, sem `desiredKeys`, para obter a versão antes de substituir o anexo. Essa busca traz todos os campos, inclusive o `CKAsset` anterior. Desde ed0f979 a busca pede `desiredKeys: []`. O transporte simulado da referência soma o anexo anterior da zona a cada envio. A troca de busca é anterior a este PR e não altera o formato gravado.

O teste confere o título final, os trechos transmitidos, o número de envios e, na produção, que cada envio é JSON decodificável sem o leitor novo. rx soma os anexos entregues pelo transporte, inclusive o eco e o anexo trazido antes de salvar. tx soma os anexos enviados. Medianas de três execuções, em bytes:

| Edições | Referência | Produção | Redução | Laboratório | Redução |
|---:|---:|---:|---:|---:|---:|
| 1 | 57.322 | 28.661 | 50,0% | 9.255 | 83,9% |
| 3 | 114.702 | 28.661 | 75,0% | 9.254 | 91,9% |
| 10 | 315.528 | 28.662 | 90,9% | 9.254 | 97,1% |

As versões anteriores desta tabela não incluíam o eco nem a busca antes de salvar na referência, e a primeira usava `OMZ1` como proposta. Sem esses dois custos da referência, a produção reduziria 0%, 50,0% e 81,8% com 1, 3 e 10 edições, apenas pelo agrupamento. Os números não incluem metadados do registro, a requisição extra de conteúdo, protocolo, TLS nem eventual compressão do próprio CloudKit.

## Simulação local consolidada

`Scripts/avaliacao/simulacao-local.py` lê os logs de pelo menos três execuções dos testes do app, exige `TEST SUCCEEDED` e cada medida uma única vez por log, e calcula medianas. O resultado tem `tipo` igual a `simulacao_local` e `trafego_real` falso. `Scripts/abr.py comparar` e `global` recusam esse formato. O campo `padrao_de_producao` indica a versão que representa o app. O laboratório aparece separado.

```sh
for i in 1 2 3; do
  PAPAGAIO_TEST_MODE=1 xcodebuild -project Loro.xcodeproj -scheme Loro -destination platform=macOS test > /tmp/abr-sim-$i.log
done
python3 Scripts/avaliacao/simulacao-local.py --markdown /tmp/abr-sim-{1,2,3}.log
```

Resultado com Xcode 27.2 no M5, três execuções, em bytes:

| Cenário | Referência | Proposta | Redução |
|---|---:|---:|---:|
| Calendar, URL + JSON de 8 eventos | 4.905 | 2.090 | 57,4% |
| Granola, JSON de 20 reuniões | 8.364 | 5.916 | 29,3% |
| Recorrente com 1 edição, produção | 70.591 | 36.667 | 48,1% |
| Recorrente com 3 edições, produção | 127.971 | 36.667 | 71,4% |
| Recorrente com 10 edições, produção | 328.797 | 36.668 | 88,8% |
| Recorrente com 1 edição, laboratório `OMZ1` | 70.591 | 17.261 | 75,5% |
| Recorrente com 3 edições, laboratório `OMZ1` | 127.971 | 17.260 | 86,5% |
| Recorrente com 10 edições, laboratório `OMZ1` | 328.797 | 17.260 | 94,8% |

Com a identidade pela etiqueta, as linhas de produção ficaram iguais às anteriores. As do laboratório variam algumas dezenas de bytes entre lotes, porque os IDs aleatórios mudam a compressão. Na repetição deste PR, as medianas foram 17.277, 17.282 e 17.281 bytes.

O recorrente soma Calendar, Granola e equipe sem ponderação por frequência de uso. No padrão de produção, ele passa de 80% apenas com 10 edições agrupadas e não chega a 90%. Com 1 edição, a conversa recebida e o único envio somam 28.661 bytes de JSON que clientes anteriores precisam ler. Mesmo com Calendar e Granola em zero, a redução ficaria em 59,4%. O laboratório mostra o efeito da compressão, que depende de uma negociação de formato inexistente e não conta como resultado do app.

### Snapshot e deltas no laboratório

Esta seção é só simulação local. O app, o formato gravado, o esquema do CloudKit, os serviços e as contas não mudaram.

`ClienteIncrementalABR`, em `PapagaioTests/EquipesCloudKitTests.swift`, ocupa o lugar do transporte. A biblioteca, a fila e o sincronizador continuam os reais e entregam o mesmo JSON de produção. O cliente transmite outra coisa:

| Peça | Conteúdo | Bytes contados |
|---|---|---|
| Snapshot | `OMS1`, versão (UInt32), resumo SHA-256 de 16 bytes do JSON canônico e o `OMZ1` do app | 24 + `OMZ1` |
| Delta | `OMD1`, versão base, versão nova, resumo do resultado, indicador e operações JSON por campo, em LZFSE quando diminui | 29 + operações |
| Listagem | Nome do registro, versão, versão do snapshot, versão do JSON e exclusão | 49 por registro, mais 4 do marcador |
| Pedidos e respostas | Nome do registro em cada pedido, confirmações e versão atual no conflito | Todos |

O servidor simulado só aceita um delta sobre a versão atual. Outro dispositivo que envia sobre uma versão antiga recebe conflito, baixa os deltas que faltam e mescla em três vias. Num campo alterado dos dois lados vence a revisão mais nova. Cada delta traz o resumo do resultado. Um resumo divergente descarta a cópia local e recomeça do snapshot. Quando os deltas passam de um quarto do snapshot, quem envia grava um snapshot novo e os anteriores são descartados. O protocolo conta nomes de registro, versões, pedidos e confirmações que a referência e a produção não contam. A comparação favorece a referência.

Mesma conversa, mesma sequência e mesma referência do teste `simularTrafegoDeEdicoesABR`. Na leitura inicial fria o cliente não tem cache e baixa o snapshot. A consulta periódica devolve só a própria versão, reconhecida sem conteúdo. Um terceiro cliente sem cache reconstitui o JSON do último envio byte a byte. Medianas de três execuções completas dos testes do app com Xcode 27.2 no M5, em bytes:

| Recorrente | Referência | Produção | Laboratório `OMZ1` | Laboratório incremental | Redução incremental |
|---:|---:|---:|---:|---:|---:|
| 1 edição | 70.591 | 36.667 | 17.256 | 12.971 | 81,6% |
| 3 edições | 127.969 | 36.667 | 17.254 | 12.971 | 89,9% |
| 10 edições | 328.801 | 36.668 | 17.254 | 12.972 | 96,0% |

A equipe contribui com 4.965 bytes na mediana. São 4.633 do snapshot, 106 das duas listagens, 174 do delta com o nome do registro e 52 de pedidos e confirmações. O snapshot varia algumas dezenas de bytes entre execuções, como o `OMZ1`. Calendar e Granola mantêm 2.090 e 5.916 bytes. A produção reproduz os valores do #69 e do #70. A referência com 10 edições variou 4 bytes em relação ao lote do #70, pelas datas no JSON, e a redução arredondada não mudou.

| Caso, `protocoloIncrementalABRCasos` | RX + TX | Verificação |
|---|---:|---|
| Leitura inicial quente, cache da sessão anterior | 296 | Só listagens e o delta, sem snapshot |
| Conflito em campos diferentes | 508 | Os dois clientes chegam ao mesmo JSON |
| Mesmo campo, envio mais antigo | Sem envio | Fica a revisão mais nova |
| Delta recebido de outro cliente | 214 | JSON igual ao do remetente |
| Eco do próprio envio | 57 | Sem conteúdo |
| Cache corrompido | 5.327 | Resumo diverge, volta ao snapshot e reconstitui |
| Perda de cache | 5.181 | Snapshot e deltas, mesmo JSON |
| 40 envios separados | 20.539 | Compactação; a leitura fria seguinte custa 5.253 |
| Cliente antigo grava JSON | 28.709 | O cliente novo baixa o JSON inteiro e passa a gravar JSON |
| Exclusão | 57 | Chega como remoção e limpa o cache |

```sh
python3 Scripts/avaliacao/simulacao-local.py --markdown /tmp/abr-sim-{1,2,3}.log
```

O script aceita logs sem a versão incremental e mantém os resultados anteriores. As linhas incrementais ficam fora de `padrao_de_producao`.

#### Limites observados

- 80% foi alcançado nas três intensidades. 90% só com 10 edições.
- Com 1 edição, 90% exigiria no máximo 7.059 bytes. Só Calendar e Granola já somam 8.006.
- Com 3 edições, 90% exigiria no máximo 12.796 bytes. Faltam 175. O snapshot frio é 93% dos bytes da equipe e já é o `OMZ1` do app.
- A leitura quente daria 88,2%, 93,5% e 97,5%, mas a referência foi medida a frio. Não entra na conta.
- Um cliente antigo na equipe obriga a voltar ao JSON. Nesse caso o custo é o da produção. Sem um registro de capacidades por participante no esquema, o protocolo não pode ser ativado.
- Operações por campo substituem uma lista inteira quando o tamanho muda. Inserir ou remover um trecho reenvia todos os trechos.
- No CloudKit real, a versão condicional exigiria registros novos e `savePolicy` com `recordChangeTag`. Isso não foi modelado nem medido, assim como metadados de registro, TLS e cabeçalhos.

### Primeiro uso e downloads opcionais

Na referência o Whisper Turbo, com 574.041.195 bytes, era obrigatório para transcrever, mesmo no modo de resumo pela nuvem privada. Com o resumo local o Qwen somava mais 6.169.341.984 bytes. A proposta usa por padrão o reconhecimento da Apple e não baixa pesos quando o pt_BR já está instalado no sistema. Pela contagem do catálogo, o download do app no primeiro uso cai de 574.041.195 para 0 bytes. Essa redução vem de tamanhos declarados, não de captura. Ela não inclui cabeçalhos, chamadas de autenticação, recursos de idioma baixados pelo sistema, nem o tráfego da nuvem privada.

| Download opcional | Bytes |
|---|---:|
| Whisper Tiny Q5_1 | 32.152.673 |
| Whisper Base Q5_1 | 59.707.625 |
| Whisper Small Q5_1 | 190.085.487 |
| Whisper Large v3 Turbo Q5_0 | 574.041.195 |
| Qwen3.5 9B Q4_K_M, resumo local | 6.169.341.984 |

### Como ler os números

| Medida | O que é | Situação |
|---|---|---|
| Meta global | 80% de RX+TX, objetivo de 90%, por plataforma, com a matriz completa medida em tráfego real | Sem comprovação. Não há captura |
| Primeiro uso com Apple já presente | Bytes de pesos do catálogo que o app baixa para transcrever, com o pt_BR já instalado no sistema | 574.041.195 para 0 pela contagem do catálogo. Não é captura e exclui o que o sistema baixa |
| Recorrente com 1, 3 e 10 edições | Conteúdo JSON e anexos no transporte simulado, mais Calendar e Granola | 48,1%, 71,4% e 88,8% no padrão de produção |
| Recorrente no laboratório incremental | Snapshot `OMZ1` frio e deltas versionados, mesma base | 81,6%, 89,9% e 96,0%. Simulado, fora do app |

O primeiro uso não compensa o recorrente nem prova a meta global. No recorrente com uma edição restam a conversa recebida e um envio em JSON, que clientes anteriores precisam ler. Reduzir esses bytes exigiria outro formato no anexo, que depende de negociação de capacidades e de esquema novo, ou de enviar só a diferença, que também muda o esquema. Os dois foram simulados juntos em "Snapshot e deltas no laboratório". Nenhum foi implementado no app.

### Lacunas

- Não houve captura de rede por processo nem de serviços do sistema (CloudKit, Speech, Private Cloud Compute).
- Os payloads excluem cabeçalhos, TLS, OAuth e paginação real.
- No iOS, este recorte cobre apenas o primeiro uso. Calendar, Granola e equipes não estão no código atual do app de iPhone.
- As metas globais de 80% e 90% por plataforma continuam sem comprovação. Isso exige a matriz descrita em Validação global.

## Importação do Granola no Mac

No teste `granolaAgrupaDetalhes`, o transporte em memória responde na ordem inversa e devolve notas e uma transcrição sintética por reunião. A comparação inclui as mensagens JSON de inicialização, solicitações e respostas, com a mesma seleção de 20 reuniões. Três execuções com Xcode 27.2 produziram os mesmos valores.

| Medida | Individual | Agrupado |
|---|---:|---:|
| Consultas de detalhes | 20 | 2 |
| Consultas de transcrição | 20 | 20 |
| Bytes de JSON nos dois sentidos | 8.364 | 5.916 |

A redução de 29,3% corresponde ao JSON desta amostra. O teste não inclui cabeçalhos, compressão, autenticação externa nem TLS. O tamanho das transcrições reais pode mudar a proporção. A consulta usa até dez IDs por lote e associa os resultados por ID. Se o serviço omitir uma reunião, só ela é consultada novamente. Erros de rede não disparam uma repetição por ID. A seleção inteiramente presente na biblioteca ou na lixeira não iniciou nenhuma transação no teste `granolaIgnoraJaImportadas`.

Para reproduzir, executar os testes do app com `PAPAGAIO_TEST_MODE=1` em uma cópia de teste. O domínio `granola.invalid` é apenas o endereço simbólico do transporte em memória. Esse resultado não exige nem comprova acesso a uma conta real do Granola.

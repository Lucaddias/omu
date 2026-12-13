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

### Prévia em tempo real

O gerador usa a voz Luciana para produzir 12 frases com palavras finais distintas. O fim de cada frase corresponde à última amostra com amplitude absoluta acima de 100 em PCM Int16. A reprodução grava 20 ms por vez em um WAV aberto, na velocidade da fala. O teste usa o mesmo leitor da gravação e mede a primeira hipótese que contém a palavra final no MainActor. Uma marca anterior ao fim da palavra conta como atraso zero. O teste falha se faltar uma marca ou o atraso ultrapassar dois segundos.

| Execução | Palavras finais reconhecidas | Mediana inferior | Máximo |
|---|---:|---:|---:|
| 1 | 12 de 12 | 436 ms | 973 ms |
| 2 | 12 de 12 | 496 ms | 945 ms |
| 3 | 12 de 12 | 483 ms | 945 ms |

As 36 observações tiveram mediana de 502 ms e p95 de 945 ms. O teste não cobre todas as palavras, captura física, desenho do quadro, pausa, sotaques ou ruído. O limite de dois segundos foi observado nesse recorte. A validação completa requer a medição ponta a ponta descrita acima.

```sh
python3 Scripts/avaliacao/previa-apple.py /tmp/abr-previa
cd PapagaioCore
swift run papagaio-eval run --apple pt_BR --somente transcricao --limite 100 --saida /tmp/abr-apple.json
swift run papagaio-eval previa-apple /tmp/abr-previa
OMU_TESTAR_SPEECH=1 swift test --filter reconhecerFixtureComSpeechAnalyzer
```

## Edições rápidas no CloudKit

O teste `agruparEdicoesDaMesmaConversa` cria uma conversa sem mídia, faz dez renomeações em sequência, aguarda a fila e salva título, trechos e metadados novamente sem alterações. O banco é SwiftData em memória e o transporte é um simulador local. A fila persiste as revisões e aguarda 350 ms antes de iniciar o envio, sem prolongar a janela a cada tecla. A última revisão deve estar no banco e no conteúdo transmitido.

Em três execuções do código de f565e45, a soma do tamanho dos JSONs entregues ao transporte foi 4.303, 4.301 e 4.276 bytes, com 13 envios em cada execução. Com agrupamento, a sequência foi 331, 331 e 331 bytes, com um envio por execução. A redução das medianas foi 92,3% neste cenário. Para reproduzir a comparação, registrar a soma de `transporte.tamanhosEnviados` no fim do teste em ambas as versões, mantendo o mesmo teste e substituindo as asserções de quantidade por registros na versão antiga.

Essa medida cobre apenas o corpo enviado ao transporte simulado. Não mede os bytes recebidos, o protocolo CloudKit nem o tráfego global. As metas globais de 80% e 90% continuam sem comprovação.

## Importação do Granola no Mac

No teste `granolaAgrupaDetalhes`, o transporte em memória responde na ordem inversa e devolve notas e uma transcrição sintética por reunião. A comparação inclui as mensagens JSON de inicialização, solicitações e respostas, com a mesma seleção de 20 reuniões. Três execuções com Xcode 27.2 produziram os mesmos valores.

| Medida | Individual | Agrupado |
|---|---:|---:|
| Consultas de detalhes | 20 | 2 |
| Consultas de transcrição | 20 | 20 |
| Bytes de JSON nos dois sentidos | 8.364 | 5.916 |

A redução de 29,3% corresponde ao JSON desta amostra. O teste não inclui cabeçalhos, compressão, autenticação externa nem TLS. O tamanho das transcrições reais pode mudar a proporção. A consulta usa até dez IDs por lote e associa os resultados por ID. Se o serviço omitir uma reunião, só ela é consultada novamente. Erros de rede não disparam uma repetição por ID. A seleção inteiramente presente na biblioteca ou na lixeira não iniciou nenhuma transação no teste `granolaIgnoraJaImportadas`.

Para reproduzir, executar os testes do app com `PAPAGAIO_TEST_MODE=1` em uma cópia de teste. O domínio `granola.invalid` é apenas o endereço simbólico do transporte em memória. Esse resultado não exige nem comprova acesso a uma conta real do Granola.

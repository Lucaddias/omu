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

A WER da Apple e o limite de dois segundos ainda dependem de um teste autorizado de reconhecimento e captura. A leitura em voz alta usa o sintetizador da Apple sob demanda.

## Edições rápidas no CloudKit

O teste `agruparEdicoesDaMesmaConversa` cria uma conversa sem mídia, faz dez renomeações em sequência, aguarda a fila e salva título, trechos e metadados novamente sem alterações. O banco é SwiftData em memória e o transporte é um simulador local. A fila persiste as revisões e aguarda 350 ms antes de iniciar o envio, sem prolongar a janela a cada tecla. A última revisão deve estar no banco e no conteúdo transmitido.

Em três execuções do código de f565e45, a soma do tamanho dos JSONs entregues ao transporte foi 4.303, 4.301 e 4.276 bytes, com 13 envios em cada execução. Com agrupamento, a sequência foi 331, 331 e 331 bytes, com um envio por execução. A redução das medianas foi 92,3% neste cenário. Para reproduzir a comparação, registrar a soma de `transporte.tamanhosEnviados` no fim do teste em ambas as versões, mantendo o mesmo teste e substituindo as asserções de quantidade por registros na versão antiga.

Essa medida cobre apenas o corpo enviado ao transporte simulado. Não mede os bytes recebidos, o protocolo CloudKit nem o tráfego global. As metas globais de 80% e 90% continuam sem comprovação.

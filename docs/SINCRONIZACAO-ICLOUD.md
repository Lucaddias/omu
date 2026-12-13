# Biblioteca pessoal no iCloud

A biblioteca pessoal aparece no iPhone, no iPad e no Mac da mesma conta do iCloud. Os dois apps usam o identificador `com.papagaio.Papagaio` e o container `iCloud.com.papagaio.Papagaio`.

## O que sincroniza

| Dado | Como | Quando |
|---|---|---|
| Conversas, transcrição, resumo, notas, lixeira | Espelho do SwiftData no banco privado (`NSPersistentCloudKitContainer`) | Sempre, em segundo plano |
| Áudio | Registro `AudioDaConversa` na zona `AudiosDasConversas` do banco privado, um por conversa | Sobe depois de gravar ou importar. Desce só quando a conversa é aberta em outro aparelho |
| Espaço pessoal | Chave `omu.espacoPessoal` no armazenamento chave-valor do iCloud | Ao abrir e ao voltar para o app |

O áudio sobe como uma mixagem AAC mono de 16 kHz a 32 kbit/s, perto de 15 MB por hora. O `microfone.wav` tem 115 MB por hora, e o `sistema.caf` passa de 1 GB. O aparelho que baixa guarda o áudio como `gravacao.m4a`, que os dois apps já tocam como canal único. O áudio baixado não volta a subir.

As equipes continuam no Mac, nas zonas compartilhadas de antes.

## Espaço pessoal comum

Cada aparelho criava o próprio espaço pessoal com um UUID aleatório. Agora o primeiro aparelho publica o seu no iCloud. Os outros adotam esse espaço e movem para ele as conversas locais (`SwiftDataRepository.moverArquivos`). Excluir a conta no Mac cria um espaço novo e o publica; os outros aparelhos o adotam na abertura seguinte.

## Cuidados no código

- `SwiftDataRepository.salvar` só regrava trechos, resumo e notas quando eles mudaram. Antes, cada salvamento apagava e recriava os filhos. Com o espelho, renomear uma conversa reenviaria a transcrição inteira, e duas edições concorrentes somariam dois conjuntos de trechos.
- No Mac, uma pasta de gravação que já teve registro não volta como "Gravação recuperada" quando o registro some, porque a conversa pode ter sido apagada em outro aparelho. A pasta fica no disco. O registro também some quando a pessoa sai do iCloud e volta quando ela entra de novo.
- Sem os entitlements (testes, CI), o banco abre só local. O host de testes do Mac não liga o espelho.
- A lista é recarregada quando o espelho grava mudanças de outro aparelho (`NSPersistentStoreRemoteChange`).

## Passos fora do código

1. Criar os tipos no ambiente de desenvolvimento sem espelhar dados reais: abrir o build de Debug do Mac com `-OmuInicializarEsquemaCloudKit`. O app chama `initializeCloudKitSchema` num banco vazio e temporário, grava e apaga um áudio de um byte, imprime `OMU_ESQUEMA_OK` e fecha.
2. No CloudKit Console, em `iCloud.com.papagaio.Papagaio`, usar **Deploy Schema Changes** para levar esses tipos à produção. Sem isso, TestFlight e App Store não sincronizam.
3. Conferir que o App ID `com.papagaio.Papagaio` tem iCloud (CloudKit e chave-valor) e Push Notifications. A assinatura automática do Xcode Cloud cuida dos perfis.
4. No workflow do Xcode Cloud, acrescentar a ação **Archive - iOS** com o esquema `OmuIOS` e distribuição para o App Store Connect.

## O que não foi verificado

O espelho e o áudio foram testados com transportes em memória e bancos locais. A sincronização real entre aparelhos depende de uma conta do iCloud e do esquema em produção, e não foi exercitada aqui.

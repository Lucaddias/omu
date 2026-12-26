import PapagaioCore
import SwiftUI

struct CartaoDaTarefaNaLixeira: View {
    let item: TarefaNaLixeira
    let aoRestaurar: () -> Void
    let aoApagarDefinitivamente: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: PapagaioTema.Espaco.largo) {
            HStack(alignment: .top, spacing: PapagaioTema.Espaco.medio) {
                Label("TAREFA".localized, systemImage: "list.clipboard")
                    .font(.callout.weight(.bold))
                    .foregroundStyle(PapagaioTema.textoSobrePrimario)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .padding(.horizontal, PapagaioTema.Espaco.medio)
                    .frame(height: PapagaioTema.Altura.compacta)
                    .background(PapagaioTema.preenchimentoPrimario, in: RoundedRectangle(cornerRadius: PapagaioTema.raioDeControle, style: .continuous))

                Spacer(minLength: 8)

                HStack(spacing: PapagaioTema.Espaco.largo) {
                    Button(action: aoRestaurar) {
                        Image(systemName: "arrow.uturn.backward.circle")
                            .font(.system(size: 18, weight: .bold))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(PapagaioTema.destaqueEscuro)
                    .help("Restaurar tarefa".localized)

                    Button(role: .destructive, action: aoApagarDefinitivamente) {
                        Image(systemName: "trash")
                            .font(.system(size: 18, weight: .bold))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(PapagaioTema.perigo)
                    .help("Apagar tarefa definitivamente".localized)
                }
            }

            VStack(alignment: .leading, spacing: PapagaioTema.Espaco.medio) {
                // `.fixedSize` garante que o texto puxa a altura do cartão consigo (só tem `minHeight`,
                // não `maxHeight`) em vez de ser espremido.
                Text(item.tarefa.titulo)
                    .font(.title.weight(.semibold))
                    .foregroundStyle(PapagaioTema.textoSecundario.opacity(0.68))
                    .strikethrough(true, color: PapagaioTema.textoSecundario.opacity(0.68))
                    .fixedSize(horizontal: false, vertical: true)

                Text(String(format: "Tarefa removida de %@. Restaure para voltar ao painel de tarefas dessa conversa.".localized, item.conversaTitulo))
                    .font(.body)
                    .foregroundStyle(PapagaioTema.textoSecundario)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)

            SeparadorPapagaio()

            HStack(spacing: PapagaioTema.Espaco.largo) {
                Label(dataCurtaDaLixeira(item.tarefa.prazo ?? item.apagadoEm), systemImage: "calendar")
                Label(item.tarefa.responsavel?.isEmpty == false ? item.tarefa.responsavel! : "SEM RESPONSÁVEL".localized, systemImage: "person")

                Spacer(minLength: 8)

                Text(PrazoDaLixeira.rotuloDaExclusao(de: item.apagadoEm))
                    .font(.callout.weight(.bold))
                    .foregroundStyle(PapagaioTema.perigo)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .font(.callout.weight(.semibold))
            .foregroundStyle(PapagaioTema.textoSecundario.opacity(0.62))
        }
        .padding(PapagaioTema.Espaco.secao)
        .frame(maxWidth: .infinity, minHeight: 310, alignment: .topLeading)
        .cartaoPapagaio()
        .accessibilityElement(children: .contain)
    }
}

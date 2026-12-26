import PapagaioCore
import SwiftUI

/// A ficha da conversa numa folha: o título, do que se trata, quem participou e quando foi.
struct EditorDaFicha: View {
    @Bindable var ficha: FichaDaConversa
    let aoGuardar: () -> Void

    @Environment(\.dismiss) private var fechar

    private var semTitulo: Bool { ficha.titulo.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    TextField("Título".localized, text: $ficha.titulo, prompt: Text("Obrigatório".localized))
                    TextField(
                        "Descrição".localized, text: $ficha.descricao,
                        prompt: Text("Do que se trata".localized), axis: .vertical
                    )
                    .lineLimit(2...6)
                    DatePicker("Quando".localized, selection: $ficha.data)
                    LabeledContent("Duração".localized, value: FormatadorDeTempo.duracao(ficha.conversa.duracao))
                    if let importada = ficha.conversa.importadoEm {
                        LabeledContent("Importada em".localized, value: FormatadorDeTempo.dataComHora(importada))
                    }
                } header: {
                    if ficha.nova {
                        Text("A conversa está pronta. Complete a ficha para achá-la depois pelo nome de quem participou.".localized)
                            .font(OmuTema.Tipo.apoio)
                            .foregroundStyle(OmuTema.textoSecundario)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.bottom, OmuTema.Espaco.curto)
                    }
                }
                PessoasDaFicha(
                    titulo: "Equipe".localized, nomes: $ficha.entrevistadores, emails: $ficha.emailDosEntrevistadores
                )
                PessoasDaFicha(
                    titulo: "Convidados".localized, nomes: $ficha.entrevistado, emails: $ficha.emailDoEntrevistado
                )
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            HStack {
                Spacer()
                Button("Cancelar".localized, role: .cancel) { fechar() }.keyboardShortcut(.cancelAction)
                Button("Salvar".localized, action: aoGuardar)
                    .keyboardShortcut(.defaultAction)
                    .disabled(semTitulo)
            }
            .controlSize(.large)
            .padding(OmuTema.Espaco.largo)
        }
        .tint(OmuTema.destaqueEscuro)
        .frame(width: 540)
        .frame(minHeight: 420, idealHeight: 560, maxHeight: 640)
        .background(OmuTema.fundo)
    }
}

/// As pessoas de um lado da conversa. Na ficha guardada, cada uma é uma linha do texto, na mesma posição em nomes
/// e e-mails.
private struct PessoasDaFicha: View {
    let titulo: String
    @Binding var nomes: String
    @Binding var emails: String

    private var quantidade: Int { max(linhas(nomes).count, linhas(emails).count, 1) }

    var body: some View {
        Section {
            ForEach(0..<quantidade, id: \.self) { indice in
                HStack(spacing: OmuTema.Espaco.medio) {
                    FotoDaPessoa(nome: linha(indice, de: nomes))
                    TextField("Nome".localized, text: vinculo($nomes, indice), prompt: Text("Nome".localized))
                        .labelsHidden()
                    TextField("E-mail".localized, text: vinculo($emails, indice), prompt: Text("E-mail".localized))
                        .labelsHidden()
                        .foregroundStyle(OmuTema.textoSecundario)
                    Button("Remover pessoa".localized, systemImage: "minus.circle") { remover(indice) }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.plain)
                        .foregroundStyle(OmuTema.textoSecundario)
                        .opacity(quantidade > 1 ? 1 : 0)
                        .disabled(quantidade == 1)
                }
                .multilineTextAlignment(.leading)
            }
            Button("Adicionar pessoa".localized, systemImage: "plus") {
                nomes += "\n"
                emails += "\n"
            }
            .buttonStyle(.plain)
            .foregroundStyle(OmuTema.destaqueEscuro)
        } header: {
            Text(titulo)
        }
    }

    private func linhas(_ texto: String) -> [String] { texto.components(separatedBy: .newlines) }

    private func linha(_ indice: Int, de texto: String) -> String {
        let todas = linhas(texto)
        return todas.indices.contains(indice) ? todas[indice] : ""
    }

    private func vinculo(_ texto: Binding<String>, _ indice: Int) -> Binding<String> {
        Binding { linha(indice, de: texto.wrappedValue) } set: { novo in
            var todas = linhas(texto.wrappedValue)
            while todas.count <= indice { todas.append("") }
            todas[indice] = novo
            texto.wrappedValue = todas.joined(separator: "\n")
        }
    }

    private func remover(_ indice: Int) {
        for texto in [$nomes, $emails] {
            var todas = linhas(texto.wrappedValue)
            guard todas.indices.contains(indice) else { continue }
            todas.remove(at: indice)
            texto.wrappedValue = todas.joined(separator: "\n")
        }
    }
}

/// O rosto da pessoa, guardado pelo nome: escolhida aqui, a foto vale em todas as conversas com ela.
private struct FotoDaPessoa: View {
    let nome: String

    private var limpo: String { nome.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        Button { FotosDePessoas.escolherImagem(para: limpo) } label: {
            AvatarDePessoa(nome: limpo.isEmpty ? "?" : limpo, diametro: 28)
        }
        .buttonStyle(.plain)
        .disabled(limpo.isEmpty)
        .opacity(limpo.isEmpty ? 0.4 : 1)
        .help(limpo.isEmpty ? "Escreva o nome primeiro".localized : "Escolher uma foto de %@".localized(limpo))
        .contextMenu {
            if FotosDePessoas.url(de: limpo) != nil {
                Button("Remover a foto".localized, systemImage: "trash") { FotosDePessoas.remover(de: limpo) }
            }
        }
    }
}

"""Gera frases com palavras finais únicas e marcas independentes do reconhecedor."""
import argparse
import array
import json
import subprocess
import tempfile
import wave
from pathlib import Path

FRASES = [
    "Vamos começar a reunião", "A equipe já confirmou a entrega",
    "O teste começa amanhã", "Precisamos conferir o orçamento",
    "Vou abrir a janela", "A conversa ficou gravada",
    "Ela chegou cedo na escola", "O relatório está na mesa",
    "Hoje o céu está azul", "A chamada terminou mais tarde",
    "Vou pegar o telefone", "A próxima etapa começa em janeiro",
]


CONTINUACAO = [
    "Estamos esperando a resposta", "O pedido chegou pelo correio",
    "A apresentação ficou pronta", "Vou chamar um amigo",
    "A equipe resolveu o problema", "O treinamento começa na segunda",
    "A praça fica perto do mercado", "Ele anotou o endereço",
    "Ela voltou para casa", "A sala está vazia",
    "Amanhã vamos visitar o museu", "Você pode confirmar a data",
    "A professora explicou a pergunta", "Ele fechou a porta",
    "Eu terminei de ler o livro", "Ela saiu para comprar pão",
    "O carro ficou na garagem", "Hoje vamos falar de música",
    "Ela gosta de tomar café", "O aluno encontrou a chave",
    "Estamos no centro da cidade", "O trem chegou na estação",
    "O programa terminou agora", "Ela está no jardim",
]


def gerar(destino, longa=False):
    destino.mkdir(parents=True, exist_ok=True)
    audio = array.array("h")
    marcas = []
    with tempfile.TemporaryDirectory() as pasta:
        trecho = Path(pasta) / "fala.wav"
        for indice, frase in enumerate(FRASES + (CONTINUACAO if longa else [])):
            # Deixe a hipótese anterior terminar antes de suspender a escrita.
            pausa = {12: 3, 24: 5}.get(indice, 0)
            if pausa:
                audio.extend([0] * 32000)
            subprocess.run(["say", "-v", "Luciana", "-r", "165", "-o", str(trecho),
                            "--file-format=WAVE", "--data-format=LEI16@16000", frase], check=True)
            with wave.open(str(trecho), "rb") as arquivo:
                if (arquivo.getnchannels(), arquivo.getsampwidth(), arquivo.getframerate()) != (1, 2, 16000):
                    raise ValueError("Esperado PCM mono 16 bits a 16 kHz")
                dados = array.array("h", arquivo.readframes(arquivo.getnframes()))
            fim = max(i for i, amostra in enumerate(dados) if abs(amostra) > 100) + 1
            marcas.append(dict(palavra=frase.split()[-1], inicio=len(audio)/16000, fim=(len(audio)+fim)/16000))
            if pausa:
                marcas[-1]["pausaAntes"] = pausa
            audio.extend(dados[:fim])
            audio.extend([0] * 8000)
    (destino / "audio.raw").write_bytes(audio.tobytes())
    (destino / "marcas.json").write_text(json.dumps(marcas, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("destino", type=Path)
    parser.add_argument("--longa", action="store_true", help="36 frases e duas pausas reais de escrita")
    args = parser.parse_args()
    gerar(args.destino, args.longa)

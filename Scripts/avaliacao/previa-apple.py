"""Gera frases com palavras finais únicas e marcas independentes do reconhecedor."""
import array
import json
import subprocess
import sys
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


def gerar(destino):
    destino.mkdir(parents=True, exist_ok=True)
    audio = array.array("h")
    marcas = []
    with tempfile.TemporaryDirectory() as pasta:
        trecho = Path(pasta) / "fala.wav"
        for frase in FRASES:
            subprocess.run(["say", "-v", "Luciana", "-r", "165", "-o", str(trecho),
                            "--file-format=WAVE", "--data-format=LEI16@16000", frase], check=True)
            with wave.open(str(trecho), "rb") as arquivo:
                if (arquivo.getnchannels(), arquivo.getsampwidth(), arquivo.getframerate()) != (1, 2, 16000):
                    raise ValueError("Esperado PCM mono 16 bits a 16 kHz")
                dados = array.array("h", arquivo.readframes(arquivo.getnframes()))
            fim = max(i for i, amostra in enumerate(dados) if abs(amostra) > 100) + 1
            marcas.append(dict(palavra=frase.split()[-1], inicio=len(audio)/16000, fim=(len(audio)+fim)/16000))
            audio.extend(dados[:fim])
            audio.extend([0] * 8000)
    (destino / "audio.raw").write_bytes(audio.tobytes())
    (destino / "marcas.json").write_text(json.dumps(marcas, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    gerar(Path(sys.argv[1]))

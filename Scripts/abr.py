"""Mede deltas de rede do processo no macOS e compara execuções pareadas."""
import argparse
import csv
import json
import statistics
import subprocess
import time
from pathlib import Path


def contadores(saida, pid):
    linhas = [row for row in csv.reader(saida.splitlines())
              if row and row[0].endswith(f".{pid}")]
    if len(linhas) != 1:
        raise ValueError("Processo ausente ou ambíguo no nettop")
    return tuple(int(valor) for valor in linhas[0][1:3])


def amostra(pid):
    return contadores(subprocess.check_output(
        ["nettop", "-P", "-L", "1", "-J", "bytes_in,bytes_out", "-x", "-p", str(pid)],
        text=True), pid)


def medir(pid, segundos):
    antes = amostra(pid)
    print("Inicie o cenário agora.", flush=True)
    time.sleep(segundos)
    depois = amostra(pid)
    rx, tx = (b - a for a, b in zip(antes, depois))
    if min(rx, tx) < 0:
        raise ValueError("Contadores reiniciados")
    return dict(rx=rx, tx=tx, segundos=segundos)


def comparar(base, nova):
    if not base or base.keys() != nova.keys():
        raise ValueError("Cenários diferentes ou ausentes")
    totais = [0, 0]
    for nome in base:
        if len(base[nome]) < 3 or len(base[nome]) != len(nova[nome]):
            raise ValueError(f"{nome}: use ao menos três pares")
        duracoes = set()
        for indice, grupo in enumerate((base, nova)):
            valores = []
            for item in grupo[nome]:
                for chave in ("rx", "tx", "segundos"):
                    if type(item[chave]) is not int or item[chave] < int(chave == "segundos"):
                        raise ValueError(f"{nome}: dado inválido")
                duracoes.add(item["segundos"])
                valores.append(item["rx"] + item["tx"])
            totais[indice] += statistics.median(valores)
        if len(duracoes) != 1:
            raise ValueError(f"{nome}: duração inconsistente")
    if not totais[0]:
        raise ValueError("Base sem tráfego")
    return dict(base=totais[0], proposta=totais[1],
                reducao=1 - totais[1] / totais[0],
                meta_minima=0.80, objetivo_adicional=0.90,
                atingiu_80=5 * totais[1] <= totais[0],
                atingiu_90=10 * totais[1] <= totais[0])


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    modos = parser.add_subparsers(dest="modo", required=True)
    captura = modos.add_parser("medir")
    captura.add_argument("arquivo", type=Path)
    captura.add_argument("cenario")
    captura.add_argument("pid", type=int)
    captura.add_argument("segundos", type=int)
    diff = modos.add_parser("comparar")
    diff.add_argument("arquivos", nargs=2, type=Path)
    args = parser.parse_args()
    if args.modo == "medir":
        if min(args.segundos, args.pid) <= 0:
            parser.error("PID e duração devem ser positivos")
        dados = json.loads(args.arquivo.read_text()) if args.arquivo.exists() else {}
        dados.setdefault(args.cenario, []).append(medir(args.pid, args.segundos))
        args.arquivo.write_text(json.dumps(dados, indent=2) + "\n")
    else:
        resultado = comparar(*(json.loads(p.read_text()) for p in args.arquivos))
        print(json.dumps(resultado))
        raise SystemExit(0 if resultado["atingiu_80"] else 1)

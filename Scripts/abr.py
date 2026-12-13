"""Mede deltas de rede do processo no macOS e compara execuções pareadas."""
import argparse
import csv
import json
import re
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


def rejeitar_simulacao(*dados):
    """Resultados de Scripts/avaliacao/simulacao-local.py não são tráfego medido."""
    for item in dados:
        if isinstance(item, dict) and (item.get("tipo") == "simulacao_local" or item.get("trafego_real") is False):
            raise ValueError("Simulação local não substitui captura de tráfego real")


def comparar(base, nova):
    rejeitar_simulacao(base, nova)
    if not base or base.keys() != nova.keys():
        raise ValueError("Cenários diferentes ou ausentes")
    totais = [0, 0]
    por_cenario = {}
    for nome in base:
        if len(base[nome]) < 3 or len(base[nome]) != len(nova[nome]):
            raise ValueError(f"{nome}: use ao menos três pares")
        duracoes = set()
        por_cenario[nome] = {}
        for indice, grupo in enumerate((base, nova)):
            valores = []
            for item in grupo[nome]:
                for chave in ("rx", "tx", "segundos"):
                    if type(item[chave]) is not int or item[chave] < int(chave == "segundos"):
                        raise ValueError(f"{nome}: dado inválido")
                duracoes.add(item["segundos"])
                valores.append(item["rx"] + item["tx"])
            mediana = statistics.median(valores)
            totais[indice] += mediana
            por_cenario[nome]["base" if indice == 0 else "proposta"] = mediana
        if len(duracoes) != 1:
            raise ValueError(f"{nome}: duração inconsistente")
    if not totais[0]:
        raise ValueError("Base sem tráfego")
    return dict(escopo="parcial", por_cenario=por_cenario, base=totais[0], proposta=totais[1],
                reducao=1 - totais[1] / totais[0],
                meta_minima=0.80, objetivo_adicional=0.90,
                atingiu_80=5 * totais[1] <= totais[0],
                atingiu_90=10 * totais[1] <= totais[0])


COMUNS = {"primeiro_uso", "biblioteca", "gravacao", "resumo", "modelos"}
CENARIOS = {"macOS": COMUNS | {"calendar", "equipes", "mcp"}, "iOS": COMUNS}


def avaliar_global(base, proposta):
    """Exige pares por plataforma, incluindo bytes delegados já deduplicados."""
    rejeitar_simulacao(base, proposta)
    if set(base) != set(CENARIOS) or set(proposta) != set(CENARIOS):
        raise ValueError("A validação global exige macOS e iOS em ambas as versões")
    relatorios = {}
    capturas = set()
    for plataforma, obrigatorios in CENARIOS.items():
        antes, depois = base[plataforma], proposta[plataforma]
        if not obrigatorios.issubset(antes) or antes.keys() != depois.keys():
            raise ValueError(f"{plataforma}: cenários incompletos ou diferentes")
        for nome in antes:
            for grupo in (antes[nome], depois[nome]):
                if not isinstance(grupo, list) or len(grupo) < 3:
                    raise ValueError(f"{plataforma}/{nome}: faltam pares")
                for item in grupo:
                    if item.get("funcional") is not True or item.get("inclui_servicos") is not True:
                        raise ValueError(f"{plataforma}/{nome}: cobertura ou resultado funcional pendente")
                    minimo = {"gravacao": 600, "biblioteca": 300}.get(nome, 1)
                    if type(item.get("segundos")) is not int or item["segundos"] < minimo:
                        raise ValueError(f"{plataforma}/{nome}: duração insuficiente")
                    captura = item.get("sha256_captura")
                    if not isinstance(captura, str) or not re.fullmatch("[0-9a-f]{64}", captura) or captura in capturas:
                        raise ValueError("Identificador da captura inválido ou repetido")
                    capturas.add(captura)
            ambientes = {item.get("ambiente") for item in antes[nome] + depois[nome]}
            if len(ambientes) != 1 or not all(isinstance(a, str) and a.strip() for a in ambientes):
                raise ValueError(f"{plataforma}/{nome}: ambientes ausentes ou diferentes")
        relatorio = comparar(antes, depois)
        relatorio["escopo"] = plataforma
        consumo_recorrente = {nome: medidas for nome, medidas in relatorio["por_cenario"].items()
                              if nome not in {"primeiro_uso", "modelos"}}
        recorrente = {versao: sum(medidas[versao] for medidas in consumo_recorrente.values())
                      for versao in ("base", "proposta")}
        recorrente["reducao"] = (1 - recorrente["proposta"] / recorrente["base"]
                                 if recorrente["base"] else None)
        relatorio["recorrente"] = recorrente
        relatorios[plataforma] = relatorio
    return dict(escopo="global", plataformas=relatorios,
                atingiu_80=all(r["atingiu_80"] for r in relatorios.values()),
                atingiu_90=all(r["atingiu_90"] for r in relatorios.values()))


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
    global_cli = modos.add_parser("global")
    global_cli.add_argument("arquivos", nargs=2, type=Path)
    args = parser.parse_args()
    if args.modo == "medir":
        if min(args.segundos, args.pid) <= 0:
            parser.error("PID e duração devem ser positivos")
        dados = json.loads(args.arquivo.read_text()) if args.arquivo.exists() else {}
        try:
            dados.setdefault(args.cenario, []).append(medir(args.pid, args.segundos))
        except (ValueError, subprocess.CalledProcessError) as erro:
            parser.error(f"Captura indisponível. {erro}")
        args.arquivo.write_text(json.dumps(dados, indent=2) + "\n")
    else:
        avaliar = avaliar_global if args.modo == "global" else comparar
        try:
            resultado = avaliar(*(json.loads(p.read_text()) for p in args.arquivos))
        except (ValueError, KeyError, TypeError, AttributeError, OSError) as erro:
            parser.error(f"Não foi possível validar as capturas. {erro}")
        print(json.dumps(resultado))
        raise SystemExit(0 if resultado["atingiu_80"] else 1)

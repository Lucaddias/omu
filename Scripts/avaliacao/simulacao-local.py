"""Consolida as simulações locais do ABR a partir dos logs dos testes do app.

Os valores são bytes de payload entregues a transportes em memória e tamanhos de
catálogo. Não são tráfego de rede medido e não alimentam `Scripts/abr.py global`.

    PAPAGAIO_TEST_MODE=1 xcodebuild ... test > sim-1.log   # repetir ao menos 3 vezes
    python3 Scripts/avaliacao/simulacao-local.py sim-1.log sim-2.log sim-3.log
"""
import argparse
import json
import re
import statistics
from pathlib import Path

# Catálogo da referência a5bd6b2: o Whisper Turbo era obrigatório mesmo no modo de
# resumo pela nuvem privada (o menor conjunto de downloads daquela versão).
TURBO = 574_041_195
QWEN = 6_169_341_984
OPCIONAIS = {"whisper_tiny": 32_152_673, "whisper_base": 59_707_625,
             "whisper_small": 190_085_487, "whisper_turbo": TURBO, "qwen_resumo_local": QWEN}

PADROES = {
    "calendar": re.compile(r"ABR Calendar URL \+ JSON \(bytes\) (\d+) → (\d+)"),
    "granola": re.compile(r"ABR Granola JSON ida e volta: (\d+) → (\d+)"),
    "equipe": re.compile(r"ABR equipe versao=(producao|laboratorio|incremental) edicoes=(\d+) "
                         r"rxAntes=(\d+) txAntes=(\d+) rxDepois=(\d+) txDepois=(\d+)"),
    "caso": re.compile(r"ABR incremental caso=(\w+) rx=(\d+) tx=(\d+)"),
}

# Produção grava JSON compatível com clientes anteriores. O laboratório usa OMZ1,
# que essas versões não leem, e não pode ser somado ao uso recorrente do app.
VERSOES = ("producao", "laboratorio")
# Snapshot OMZ1 versionado e deltas por campo, só nos testes. Opcional para que
# os logs anteriores a ele continuem válidos com os mesmos resultados.
OPCIONAIS_DE_LABORATORIO = ("incremental",)


def ler(texto):
    """Extrai uma execução. Exige teste aprovado e cada medida exatamente uma vez."""
    if "** TEST SUCCEEDED **" not in texto:
        raise ValueError("Log sem TEST SUCCEEDED")
    execucao, vistos = {}, set()
    for linha in texto.splitlines():
        for nome, padrao in PADROES.items():
            achado = padrao.search(linha)
            if not achado:
                continue
            grupos = achado.groups()
            if nome == "caso":
                chave, (antes, depois) = f"caso_{grupos[0]}", (int(grupos[1]), int(grupos[2]))
            elif nome == "equipe":
                valores = [int(v) for v in grupos[1:]]
                chave = f"equipe_{grupos[0]}_{valores[0]}_edicoes"
                antes, depois = valores[1] + valores[2], valores[3] + valores[4]
            else:
                valores = [int(v) for v in grupos]
                chave, (antes, depois) = nome, valores
            if chave in vistos:
                raise ValueError(f"{chave} repetido no mesmo log")
            vistos.add(chave)
            execucao[chave] = (antes, depois)
    for obrigatorio in ("calendar", "granola"):
        if obrigatorio not in execucao:
            raise ValueError(f"{obrigatorio} ausente no log")
    for versao in VERSOES:
        if not any(chave.startswith(f"equipe_{versao}_") for chave in execucao):
            raise ValueError(f"equipe ({versao}) ausente no log")
    return execucao


def reducao(antes, depois):
    return round(1 - depois / antes, 4) if antes else None


def consolidar(execucoes):
    if len(execucoes) < 3:
        raise ValueError("Use ao menos três execuções")
    if len({frozenset(e) for e in execucoes}) != 1:
        raise ValueError("Execuções com cenários diferentes")
    cenarios, casos = {}, {}
    for nome in sorted(n for n in execucoes[0] if n.startswith("caso_")):
        casos[nome[len("caso_"):]] = dict(rx=statistics.median(e[nome][0] for e in execucoes),
                                          tx=statistics.median(e[nome][1] for e in execucoes))
    for nome in sorted(n for n in execucoes[0] if not n.startswith("caso_")):
        antes = statistics.median(e[nome][0] for e in execucoes)
        depois = statistics.median(e[nome][1] for e in execucoes)
        cenarios[nome] = dict(base=antes, proposta=depois, reducao=reducao(antes, depois))
    recorrente = {}
    for versao in VERSOES + OPCIONAIS_DE_LABORATORIO:
        intensidades = sorted(int(n.split("_")[2]) for n in cenarios if n.startswith(f"equipe_{versao}_"))
        for edicoes in intensidades:
            partes = ["calendar", "granola", f"equipe_{versao}_{edicoes}_edicoes"]
            antes = sum(cenarios[p]["base"] for p in partes)
            depois = sum(cenarios[p]["proposta"] for p in partes)
            recorrente[f"{versao}_{edicoes}_edicoes"] = dict(
                base=antes, proposta=depois, reducao=reducao(antes, depois),
                atingiu_80=5 * depois <= antes, atingiu_90=10 * depois <= antes)
    return dict(
        tipo="simulacao_local", trafego_real=False, execucoes=len(execucoes),
        unidade="bytes de payload (JSON/LZFSE) entregues a transportes em memória",
        cenarios=cenarios,
        recorrente=recorrente,
        padrao_de_producao="producao",
        laboratorio="OMZ1 ilegível por clientes anteriores; sem negociação de formato, fora do padrão",
        incremental=("laboratório: snapshot OMZ1 versionado e deltas por campo, leitura inicial fria; "
                     "exige negociação e esquema inexistentes, fora do padrão"),
        casos_incrementais=casos,
        primeiro_uso=dict(
            base=TURBO, proposta=0, reducao=reducao(TURBO, 0),
            origem="catálogo: Turbo obrigatório em a5bd6b2; Apple pt_BR já instalado na proposta",
            exclui="cabeçalhos, TLS, recursos de idioma baixados pelo sistema e demais chamadas"),
        downloads_opcionais=OPCIONAIS,
        lacunas=["sem captura de rede por processo ou serviços do sistema (CloudKit, PCC, Speech)",
                 "cenários recorrentes não ponderados por frequência real de uso",
                 "sem cabeçalhos, TLS, OAuth, paginação real nem compressão do transporte",
                 "iOS não tem Calendar, Granola nem equipes neste recorte"],
    )


def tabela(resultado):
    def n(valor):
        return f"{valor:,.0f}".replace(",", ".")

    def pct(valor):
        return f"{valor:.1%}".replace(".", ",")

    linhas = ["| Cenário | Base | Proposta | Redução |", "|---|---:|---:|---:|"]
    for nome, c in resultado["cenarios"].items():
        linhas.append(f"| {nome} | {n(c['base'])} | {n(c['proposta'])} | {pct(c['reducao'])} |")
    for nome, c in resultado["recorrente"].items():
        linhas.append(f"| recorrente ({nome}) | {n(c['base'])} | {n(c['proposta'])} | {pct(c['reducao'])} |")
    for nome, c in resultado.get("casos_incrementais", {}).items():
        linhas.append(f"| incremental, {nome} (rx + tx) | | {n(c['rx'] + c['tx'])} | |")
    p = resultado["primeiro_uso"]
    linhas.append(f"| primeiro uso (catálogo) | {n(p['base'])} | {n(p['proposta'])} | {pct(p['reducao'])} |")
    return "\n".join(linhas)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("logs", nargs="+", type=Path)
    parser.add_argument("--markdown", action="store_true", help="imprime a tabela em vez do JSON")
    args = parser.parse_args()
    try:
        resultado = consolidar([ler(p.read_text(errors="replace")) for p in args.logs])
    except (ValueError, OSError) as erro:
        parser.error(str(erro))
    print(tabela(resultado) if args.markdown else json.dumps(resultado, ensure_ascii=False, indent=2))

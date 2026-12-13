import unittest
from Scripts.abr import CENARIOS, avaliar_global, comparar, contadores


class ABR(unittest.TestCase):
    def test_pid_exato(self):
        self.assertEqual(contadores("a.211,3,4,\nŌmu.11,100,50,", 11), (100, 50))
        with self.assertRaises(ValueError):
            contadores("a.211,3,4,", 11)

    def test_total_mediano_inclui_envio(self):
        def dados(tx):
            return {"frio": [dict(rx=rx, tx=tx, segundos=60) for rx in (10, 500, 10)],
                    "quente": [dict(rx=10, tx=0, segundos=30)] * 3}
        for tx, minimo, adicional in [(21, False, False), (20, True, False),
                                     (1, True, False), (0, True, True)]:
            with self.subTest(tx=tx):
                resultado = comparar(dados(180), dados(tx))
                self.assertEqual(resultado["base"], 200)
                self.assertEqual(resultado["proposta"], 20 + tx)
                self.assertEqual(resultado["atingiu_80"], minimo)
                self.assertEqual(resultado["atingiu_90"], adicional)

    def test_rejeita_incomparaveis(self):
        base = {"a": [dict(rx=0, tx=0, segundos=30)] * 3}
        for outro in ({}, base, {"a": base["a"][:1]},
                      {"a": [dict(rx=1, tx=1, segundos=20)] * 3}):
            with self.assertRaises(ValueError):
                comparar(base, outro)


class MatrizGlobal(unittest.TestCase):
    def preparar(self):
        from itertools import count
        ids = count(1)

        def dados(rx):
            return {sistema: {
                nome: [dict(rx=rx, tx=0, segundos=600, ambiente="isolado-v1",
                            funcional=True, inclui_servicos=True, sha256_captura=f"{next(ids):064x}")
                       for _ in range(3)]
                for nome in nomes} for sistema, nomes in CENARIOS.items()}
        return dados(100), dados(10)

    def test_cada_plataforma_deve_passar(self):
        base, nova = self.preparar()
        self.assertTrue(avaliar_global(base, nova)["atingiu_90"])
        for item in nova["iOS"]["resumo"]:
            item["tx"] = 51
        resultado = avaliar_global(base, nova)
        self.assertFalse(resultado["atingiu_80"])
        self.assertTrue(resultado["plataformas"]["macOS"]["atingiu_90"])

    def test_rejeita_estimativas_e_lacunas(self):
        for campo, valor in [("inclui_servicos", False), ("funcional", False),
                             ("ambiente", "outro"), ("sha256_captura", ""), ("segundos", 0)]:
            base, nova = self.preparar()
            nova["macOS"]["equipes"][0][campo] = valor
            with self.assertRaises(ValueError):
                avaliar_global(base, nova)
        base, nova = self.preparar()
        nova["macOS"]["mcp"][0] = base["macOS"]["mcp"][0]
        with self.assertRaises(ValueError):
            avaliar_global(base, nova)
        base, nova = self.preparar()
        for versao in (base, nova):
            del versao["macOS"]["calendar"]
        with self.assertRaises(ValueError):
            avaliar_global(base, nova)
        with self.assertRaises(ValueError):
            avaliar_global(base["iOS"], nova["iOS"])

    def test_mostra_regressao_recorrente_mesmo_quando_download_domina(self):
        base, nova = self.preparar()
        for sistema in CENARIOS:
            for item in base[sistema]["primeiro_uso"]:
                item["rx"] = 100_000
            for item in nova[sistema]["gravacao"]:
                item["rx"] = 1_000
        relatorio = avaliar_global(base, nova)
        self.assertTrue(relatorio["atingiu_90"])
        self.assertLess(relatorio["plataformas"]["macOS"]["recorrente"]["reducao"], 0)
        base["macOS"]["gravacao"][0]["segundos"] = 20
        with self.assertRaises(ValueError):
            avaliar_global(base, nova)


class SimulacaoLocal(unittest.TestCase):
    LOG = """ABR Calendar URL + JSON (bytes) 4905 → 2090􁁙 Test "x" passed
ABR Granola JSON ida e volta: 8364 → 5916
ABR equipe versao=producao edicoes=1 rxAntes=200 txAntes=100 rxDepois=100 txDepois=100
ABR equipe versao=laboratorio edicoes=1 rxAntes=200 txAntes=100 rxDepois=20 txDepois=20
ABR equipe versao=producao edicoes=10 rxAntes=200 txAntes=1000 rxDepois=100 txDepois=100
ABR equipe versao=laboratorio edicoes=10 rxAntes=200 txAntes=1000 rxDepois=20 txDepois=21
** TEST SUCCEEDED **
"""

    def modulo(self):
        import importlib.util
        from pathlib import Path
        caminho = Path(__file__).resolve().parents[1] / "avaliacao" / "simulacao-local.py"
        spec = importlib.util.spec_from_file_location("simulacao_local", caminho)
        modulo = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(modulo)
        return modulo

    def test_consolida_medianas_e_separa_primeiro_uso(self):
        sim = self.modulo()
        resultado = sim.consolidar([sim.ler(self.LOG)] * 3)
        self.assertFalse(resultado["trafego_real"])
        self.assertEqual(resultado["cenarios"]["equipe_laboratorio_10_edicoes"],
                         dict(base=1200, proposta=41, reducao=0.9658))
        self.assertEqual(resultado["padrao_de_producao"], "producao")
        dez = resultado["recorrente"]["producao_10_edicoes"]
        self.assertEqual((dez["base"], dez["proposta"]), (4905 + 8364 + 1200, 2090 + 5916 + 200))
        self.assertFalse(dez["atingiu_80"])
        self.assertIn("laboratorio_10_edicoes", resultado["recorrente"])
        self.assertEqual(resultado["primeiro_uso"]["proposta"], 0)
        self.assertIn("whisper_small", resultado["downloads_opcionais"])

    def test_incremental_opcional_e_casos_separados(self):
        sim = self.modulo()
        extra = ("ABR equipe versao=incremental edicoes=1 rxAntes=200 txAntes=100 rxDepois=4750 txDepois=218\n"
                 "ABR incremental caso=eco rx=53 tx=4\n")
        log = self.LOG.replace("** TEST SUCCEEDED **", extra + "** TEST SUCCEEDED **")
        resultado = sim.consolidar([sim.ler(log)] * 3)
        anterior = sim.consolidar([sim.ler(self.LOG)] * 3)
        for chave in ("cenarios", "recorrente"):
            for nome, valor in anterior[chave].items():
                self.assertEqual(resultado[chave][nome], valor)
        um = resultado["recorrente"]["incremental_1_edicoes"]
        self.assertEqual(um["proposta"], 2090 + 5916 + 4750 + 218)
        self.assertEqual(resultado["casos_incrementais"], {"eco": dict(rx=53, tx=4)})
        self.assertNotIn("caso_eco", resultado["cenarios"])
        self.assertEqual(resultado["padrao_de_producao"], "producao")
        with self.assertRaises(ValueError):
            sim.ler(log.replace("** TEST SUCCEEDED **", "ABR incremental caso=eco rx=1 tx=1\n** TEST SUCCEEDED **"))

    def test_rejeita_log_incompleto_ou_falho(self):
        sim = self.modulo()
        for texto in (self.LOG.replace("** TEST SUCCEEDED **", "** TEST FAILED **"),
                      self.LOG.replace("ABR Granola", "Outro"),
                      self.LOG.replace("versao=laboratorio", "versao=outra"),
                      self.LOG + "ABR Calendar URL + JSON (bytes) 1 → 1\n"):
            with self.assertRaises(ValueError):
                sim.ler(texto)
        with self.assertRaises(ValueError):
            sim.consolidar([sim.ler(self.LOG)] * 2)

    def test_abr_recusa_simulacao_como_real(self):
        sim = self.modulo()
        resultado = sim.consolidar([sim.ler(self.LOG)] * 3)
        with self.assertRaises(ValueError):
            comparar(resultado, resultado)
        with self.assertRaises(ValueError):
            avaliar_global(resultado, resultado)

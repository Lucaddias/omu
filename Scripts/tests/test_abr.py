import unittest
from Scripts.abr import comparar, contadores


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

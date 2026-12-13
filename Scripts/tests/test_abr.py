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
        self.assertTrue(comparar(dados(80), dados(40))["atingiu"])
        self.assertFalse(comparar(dados(80), dados(41))["atingiu"])

    def test_rejeita_incomparaveis(self):
        base = {"a": [dict(rx=0, tx=0, segundos=30)] * 3}
        for outro in ({}, base, {"a": base["a"][:1]},
                      {"a": [dict(rx=1, tx=1, segundos=20)] * 3}):
            with self.assertRaises(ValueError):
                comparar(base, outro)

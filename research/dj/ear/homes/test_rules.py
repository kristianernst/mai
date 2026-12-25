"""Small independent boundary tests alongside the exhaustive Swift comparison."""

import unittest

from geography import groups
from pack import origins, tags
from reconcile import nationalities


class Rules(unittest.TestCase):
    def test_group_formation(self):
        self.assertEqual(
            nationalities(dict(formed=["Q34"], country=["Q20"], home=["Q35"]), False), (("SE",), "P740")
        )
        self.assertEqual(nationalities(dict(country=["Q35"], home=["Q34"]), False), (("DK",), "P495"))
        self.assertEqual(nationalities(dict(home=["Q34"]), False), ((), "-"))

    def test_current_work(self):
        self.assertEqual(
            nationalities(dict(human=True, work=["Q30"], home=["Q30", "Q38"]), False), (("US",), "P937")
        )
        self.assertEqual(
            nationalities(dict(human=True, work=["Q30"], home=["Q145"]), False), (("GB", "US"), "P937+P27")
        )
        self.assertEqual(nationalities(dict(human=True, home=["Q30", "Q38", "Q145"]), False), ((), "-"))
        self.assertEqual(nationalities(dict(human=True, home=["Q34", "Q35"]), False), (("DK", "SE"), "P27"))
        self.assertEqual(nationalities(dict(human=True, work=["Q30"]), False), ((), "-"))
        self.assertEqual(nationalities(dict(human=True, home=["Q756617"]), True), (("FO",), "P937"))

    def test_groups_and_genres(self):
        self.assertEqual(origins(["FI"]), ["Finnish", "Nordic"])
        self.assertEqual(origins(["NO"]), ["Nordic", "Norwegian", "Scandinavian"])
        self.assertNotIn("ES", groups["Latin"])
        self.assertIn("Latin", origins(["MX"]))
        self.assertIn("African", origins(["ML"]))
        self.assertEqual(tags("no such artist", ["trance", "progressive trance"]), ["progressive trance"])
        self.assertEqual(tags("no such artist", ["tech house"]), ["tech house"])
        self.assertEqual(tags("no such artist", []), [])


if __name__ == "__main__":
    unittest.main()

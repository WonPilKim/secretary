import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parents[1]))
from sync_rates import normalize


class NormalizeTest(unittest.TestCase):
    def test_join_and_missing_rate(self):
        base = [{"fin_co_no": "1", "fin_prdt_cd": "A", "kor_co_nm": "은행", "fin_prdt_nm": "적금", "join_deny": "1", "max_limit": 300000}]
        opt = {"fin_co_no": "1", "fin_prdt_cd": "A", "intr_rate_type": "M", "save_trm": "12", "rsrv_type": "S", "rsrv_type_nm": "정액적립식"}
        got = normalize("saving", base, [{**opt, "intr_rate": 3, "intr_rate2": None}, {**opt, "intr_rate": None}], {"1": "https://x"})
        self.assertEqual(len(got), 1)
        p = got[0]
        self.assertEqual((p["baseRate"], p["maxRate"], p["compound"], p["limit"], p["open"], p["months"]), (3, 3, True, 300000, True, 12))


unittest.main()

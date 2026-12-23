import io
import json
import sys
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).parents[1]))
import server

BASE = {"fin_co_no": "1", "fin_prdt_cd": "A", "kor_co_nm": "은행", "fin_prdt_nm": "적금", "join_deny": "1", "max_limit": 300000}
OPT = {"fin_co_no": "1", "fin_prdt_cd": "A", "intr_rate_type": "M", "save_trm": "12", "rsrv_type": "S", "rsrv_type_nm": "정액적립식"}


def reply(**result):
    return io.BytesIO(json.dumps({"result": {"err_cd": "000", "max_page_no": "2", **result}}).encode())


class ServerTest(unittest.TestCase):
    def test_join_and_missing_rate(self):
        got = server.normalize("saving", "020000", [BASE], [{**OPT, "intr_rate": 3, "intr_rate2": None}, {**OPT, "intr_rate": None}])
        self.assertEqual(len(got), 1)
        p = got[0]
        self.assertEqual((p["baseRate"], p["maxRate"], p["compound"], p["limit"], p["open"], p["months"]), (3, 3, True, 300000, True, 12))

    def test_all_pages(self):
        with patch("urllib.request.urlopen", side_effect=[reply(baseList=[1]), reply(baseList=[2])]):
            self.assertEqual(server.fetch_all("x", "k", "g"), ([1, 2], []))

    def test_error_hides_key(self):
        with patch("urllib.request.urlopen", side_effect=OSError("SECRET")):
            with self.assertRaises(RuntimeError) as c:
                server.fetch_all("x", "SECRET", "g")
        self.assertNotIn("SECRET", str(c.exception))

    def test_homepage(self):
        for raw, want in (("www.a.kr", "http://www.a.kr"), ("https://a.kr", "https://a.kr"), ("javascript://x", None), (None, None)):
            with patch.object(server, "fetch_all", return_value=([{"fin_co_no": "1", "homp_url": raw}], [])):
                self.assertEqual(server.homepage("1", "020000", "k"), want)


unittest.main()

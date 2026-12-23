"""화면(web/)을 제공하고 금감원 「금융상품한눈에」 금리를 실시간으로 중계하는 서버.

사용법: FINLIFE_API_KEY=발급받은키 python3 server.py  (키가 없으면 가상의 예시 데이터로 동작)

오픈API 약관 제9조가 정보의 복제·저장을 금지하므로 응답을 파일, DB, 캐시에 남기지 않는다.
인증키는 제3자가 쓸 수 없으므로(제5조) 앱에 넣지 말고 서버의 환경변수로만 둔다.
"""
import json
import os
import urllib.parse
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

HERE = Path(__file__).parent
API = os.environ.get("FINLIFE_API_BASE", "https://finlife.fss.or.kr/finlifeapi/")
GROUPS = ("020000", "030300")  # 은행, 저축은행
SERVICES = {"deposit": "depositProductsSearch", "saving": "savingProductsSearch"}


def fetch_all(service, key, group):
    """모든 페이지의 (baseList, optionList)를 합쳐 돌려준다."""
    base, options, page = [], [], 1
    while True:
        query = urllib.parse.urlencode({"auth": key, "topFinGrpNo": group, "pageNo": page})
        try:
            with urllib.request.urlopen(f"{API}{service}.json?{query}", timeout=15) as res:
                result = json.load(res)["result"]
        except (OSError, ValueError, KeyError) as e:  # 주소에 인증키가 있으므로 주소는 출력하지 않는다
            raise RuntimeError(f"{service} 요청 실패: {type(e).__name__}") from None
        if result.get("err_cd") != "000":
            raise RuntimeError(f"{service} 오류 {result.get('err_cd')}: {result.get('err_msg')}")
        base += result.get("baseList") or []
        options += result.get("optionList") or []
        if page >= int(result.get("max_page_no") or 1):
            return base, options
        page += 1


def normalize(kind, group, base, options):
    info = {(b["fin_co_no"], b["fin_prdt_cd"]): b for b in base}
    products = []
    for o in options:
        b = info.get((o["fin_co_no"], o["fin_prdt_cd"]))
        if not b or o.get("intr_rate") is None:  # 금리 미공시 상품은 순위에서 제외
            continue
        rate = float(o["intr_rate"])
        products.append({
            "id": "-".join([kind, o["fin_co_no"], o["fin_prdt_cd"], str(o["save_trm"]),
                            o.get("intr_rate_type") or "", o.get("rsrv_type") or ""]),
            "kind": kind,
            "bank": b["kor_co_nm"],
            "name": b["fin_prdt_nm"],
            "savingType": o.get("rsrv_type_nm") or "",
            "months": int(o["save_trm"]),
            "baseRate": rate,
            "maxRate": max(rate, float(o.get("intr_rate2") or rate)),
            "compound": o.get("intr_rate_type") == "M",
            "limit": int(b["max_limit"]) if b.get("max_limit") else None,
            "open": str(b.get("join_deny")) == "1",
            "bonusText": b.get("spcl_cnd") or "",
            "member": b.get("join_member") or "",
            "joinWay": b.get("join_way") or "",
            "note": b.get("etc_note") or "",
            "url": "go?" + urllib.parse.urlencode({"group": group, "company": o["fin_co_no"]}),
        })
    return products


def live_products(kind, key):
    with ThreadPoolExecutor() as pool:
        lists = pool.map(lambda g: normalize(kind, g, *fetch_all(SERVICES[kind], key, g)), GROUPS)
        return [p for products in lists for p in products]


def homepage(company, group, key):
    companies, _ = fetch_all("companySearch", key, group)
    url = next((c.get("homp_url") or "" for c in companies if c["fin_co_no"] == company), "").strip()
    if url and "://" not in url:
        url = "http://" + url
    return url if url.startswith(("http://", "https://")) else None


class Handler(SimpleHTTPRequestHandler):
    def do_GET(self):
        url = urllib.parse.urlsplit(self.path)
        query = dict(urllib.parse.parse_qsl(url.query))
        key = os.environ.get("FINLIFE_API_KEY")
        try:
            if url.path == "/api/products":
                kind = query.get("kind")
                if kind not in SERVICES:
                    return self.send_error(400)
                if key:
                    return self.send_json({"sample": False, "products": live_products(kind, key)})
                sample = json.loads((HERE / "sample_products.json").read_text("utf-8"))
                return self.send_json({"sample": True, "products": [p for p in sample["products"] if p["kind"] == kind]})
            if url.path == "/go":
                target = homepage(query.get("company"), query["group"], key) if key and query.get("group") in GROUPS else None
                if not target:
                    return self.send_error(404)
                self.send_response(302)
                self.send_header("Location", urllib.parse.quote(target, safe=":/?#[]@!$&'()*+,;=%"))
                return self.end_headers()
        except RuntimeError as e:
            self.log_error("%s", e)
            return self.send_error(502)
        super().do_GET()

    def end_headers(self):
        if self.headers.get("Origin") == "capacitor://localhost":  # 아이폰 앱
            self.send_header("Access-Control-Allow-Origin", "capacitor://localhost")
        super().end_headers()

    def send_json(self, data):
        body = json.dumps(data, ensure_ascii=False).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


if __name__ == "__main__":
    port = int(os.environ.get("PORT", 8000))
    print(f"http://localhost:{port}")
    ThreadingHTTPServer((os.environ.get("HOST", "127.0.0.1"), port), partial(Handler, directory=str(HERE / "web"))).serve_forever()

"""금융감독원 「금융상품한눈에」 예·적금 금리를 web/data/products.json 으로 저장한다.

사용법: FINLIFE_API_KEY=발급받은키 python3 sync_rates.py
인증키는 앱에 넣지 말고 서버(또는 예약 작업)의 환경변수로만 둔다.
"""
import json
import os
import sys
import urllib.parse
import urllib.request
from datetime import datetime, timedelta, timezone
from pathlib import Path

BASE = "https://finlife.fss.or.kr/finlifeapi/"
GROUPS = ("020000", "030300")  # 은행, 저축은행
OUT = Path(__file__).parent / "web" / "data" / "products.json"


def fetch_all(service, key, group):
    """모든 페이지의 (baseList, optionList)를 합쳐 돌려준다."""
    base, options, page = [], [], 1
    while True:
        query = urllib.parse.urlencode({"auth": key, "topFinGrpNo": group, "pageNo": page})
        try:
            with urllib.request.urlopen(f"{BASE}{service}.json?{query}", timeout=30) as res:
                result = json.load(res)["result"]
        except OSError as e:  # 주소에 인증키가 있으므로 주소는 출력하지 않는다
            raise RuntimeError(f"{service} 요청 실패: {e}") from None
        if result.get("err_cd") != "000":
            raise RuntimeError(f"{service} 오류 {result.get('err_cd')}: {result.get('err_msg')}")
        base += result.get("baseList") or []
        options += result.get("optionList") or []
        if page >= int(result.get("max_page_no") or 1):
            return base, options
        page += 1


def normalize(kind, base, options, urls):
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
            "name": b["fin_prdt_nm"] + (f" ({o['rsrv_type_nm']})" if o.get("rsrv_type_nm") else ""),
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
            "url": urls.get(b["fin_co_no"], ""),
        })
    return products


def main():
    key = os.environ.get("FINLIFE_API_KEY")
    if not key:
        sys.exit("FINLIFE_API_KEY 환경변수가 필요합니다.")
    products = []
    for group in GROUPS:
        companies, _ = fetch_all("companySearch", key, group)
        urls = {c["fin_co_no"]: c.get("homp_url") or "" for c in companies}
        for kind, service in (("deposit", "depositProductsSearch"), ("saving", "savingProductsSearch")):
            products += normalize(kind, *fetch_all(service, key, group), urls)
    if not products:
        sys.exit("받은 상품이 없어 기존 파일을 유지합니다.")
    today = datetime.now(timezone(timedelta(hours=9))).strftime("%Y-%m-%d")
    tmp = OUT.with_suffix(".tmp")
    tmp.write_text(json.dumps({"sample": False, "updated": today, "products": products}, ensure_ascii=False), "utf-8")
    tmp.replace(OUT)
    print(f"{len(products)}개 금리 저장")


if __name__ == "__main__":
    main()

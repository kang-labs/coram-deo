"""'새로 들어온 사람 확인'을 켜요: 지금까지 어느 반에든 올라온 폰을 모두 확인된 것으로 `roll/ok`를 만들어요.

사용법 (프로젝트 폴더에서):
    firebase projects:list                     # 먼저 한 번: 로그인 토큰을 새로 받아요 (1시간 지나면 만료)
    python tool/dev/start_roll.py              # 세어 보기만 해요. 아무것도 안 바꿔요
    python tool/dev/start_roll.py --create --production    # 실제 서버에 roll/ok가 없을 때만 만들어요

- 숨긴 반과 지난 학기 반까지 모든 반의 members를 봐요. 이름은 읽지도 찍지도 않고 수만 보여요.
- 이미 roll/ok가 있으면 아무것도 안 해요. 기존 기록은 어떤 경우에도 안 바꿔요.
- 양육국 폰이 모두 새 앱(1.3.0 +19부터)이고 서버 규칙을 올린 다음에 켜요.
- 끄기: Firebase 콘솔에서 roll/ok 문서를 지우면 예전처럼 모두 보여요.

에뮬레이터에서 시험할 때: FIRESTORE_EMULATOR_HOST=127.0.0.1:8080 을 정하면 실제 서버를 안 써요.
"""

from __future__ import annotations

import argparse
import json
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

sys.path.insert(0, __file__.rsplit("\\", 1)[0].rsplit("/", 1)[0])
import seed  # noqa: E402  (같은 폴더의 seed.py)

EMULATOR = os.environ.get("FIRESTORE_EMULATOR_HOST")
BASE = f"http://{EMULATOR}/v1/projects/{seed.PROJECT}/databases/(default)/documents" if EMULATOR else seed.BASE
# firestore.rules의 roll/ok uids 최대 수
MAX = 5000


def call(method: str, url: str, token: str, body: dict | None = None) -> dict | None:
    """답(JSON). 없으면(404) None."""
    data = json.dumps(body).encode() if body is not None else None
    r = urllib.request.Request(
        url, data=data, method=method, headers={"Authorization": f"Bearer {token}", "Content-Type": "application/json"}
    )
    try:
        with urllib.request.urlopen(r) as res:
            return json.loads(res.read() or b"{}")
    except urllib.error.HTTPError as e:
        if e.code == 404:
            return None
        hint = "\n토큰이 만료됐을 수 있어요: `firebase projects:list` 실행 후 다시 해 주세요." if e.code == 401 else ""
        sys.exit(f"실패했어요 ({e.code}): {e.read().decode('utf-8', 'replace')}{hint}")


def ids(path: str, token: str) -> list[str]:
    """모음의 문서 id 전부 (내용은 안 받아요: mask에 없는 필드 하나만)"""
    out, page = [], ""
    while True:
        query = urllib.parse.urlencode({"pageSize": 300, "mask.fieldPaths": "none", "pageToken": page})
        body = call("GET", f"{BASE}/{path}?{query}", token) or {}
        out += [d["name"].rsplit("/", 1)[1] for d in body.get("documents", [])]
        page = body.get("nextPageToken", "")
        if not page:
            return out


def main() -> None:
    sys.stdout.reconfigure(encoding="utf-8")
    ap = argparse.ArgumentParser(description="새로 들어온 사람 확인 켜기 (지금 있는 폰은 모두 확인된 것으로)")
    ap.add_argument("--create", action="store_true", help="세어 보기만 하지 않고 roll/ok를 만들기 (없을 때만)")
    ap.add_argument("--production", action="store_true", help="실제 서버에 만들 때 --create와 함께 꼭 붙여야 해요")
    args = ap.parse_args()
    if args.create and not EMULATOR and not args.production:
        sys.exit("실제 서버에 만들려면 --production도 붙여 주세요. 아무것도 안 했어요.")
    token = "owner" if EMULATOR else seed.access_token()

    print("에뮬레이터" if EMULATOR else "실제 서버")
    if call("GET", f"{BASE}/roll/ok?mask.fieldPaths=none", token) is not None:
        print("이미 켜져 있어요. 아무것도 안 바꿨어요.")
        return
    courses = ids("courses", token)
    uids: set[str] = set()
    for i, cid in enumerate(courses, start=1):
        found = ids(f"courses/{cid}/members", token)
        uids.update(found)
        print(f"반 {i}/{len(courses)}: 폰 {len(found)}개")
    print(f"모두 {len(courses)}개 반, 서로 다른 폰 {len(uids)}개")
    if not uids or len(uids) > MAX:
        sys.exit(f"폰 수가 이상해서 멈췄어요 (1~{MAX}개여야 해요).")
    if not args.create:
        print("세어 보기만 했어요. 만들려면 --create를 붙여 주세요 (실제 서버는 --production도).")
        return
    now = int(time.time() * 1000)
    # exists=false: 그사이 누가 만들었으면 서버가 거절해요
    fields = {"uids": seed.to_value({u: now for u in uids})}
    call("PATCH", f"{BASE}/roll/ok?currentDocument.exists=false", token, {"fields": fields})
    print(f"켰어요: 폰 {len(uids)}개가 확인된 것으로 시작해요.")


if __name__ == "__main__":
    main()

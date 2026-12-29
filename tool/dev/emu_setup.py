"""Firebase 에뮬레이터(PC 안의 가짜 서버)에 시험용 데이터를 넣어요. 실제 서버는 건드리지 않아요.

사용법 (프로젝트 폴더에서, 에뮬레이터를 켠 다음):
    firebase emulators:start --only firestore,auth --project coram-deo-biblekang
    python tool/dev/emu_setup.py

앱은 확인용 빌드로 붙여요. 꼭 --debug로 빌드해요(--release는 에뮬레이터 로그인이 안 돼요):
    flutter build apk --debug --dart-define=USE_FIREBASE_EMULATOR=true

실제 폰(USB 연결)에서는 세 가지가 더 필요해요:
- 빌드할 때 --dart-define=FIREBASE_EMULATOR_HOST=127.0.0.1 도 붙여요.
- 폰의 127.0.0.1을 PC로 이어요: adb reverse tcp:8080 tcp:8080, adb reverse tcp:9099 tcp:9099
- lib/main.dart의 useFirestoreEmulator와 useAuthEmulator에 automaticHostMapping: false를 잠깐 넣어요(커밋하지 않아요).
  안 넣으면 FlutterFire가 안드로이드에서 127.0.0.1을 10.0.2.2로 바꿔서 못 붙어요.

넣는 것 (모두 지어낸 이름):
- seed.py의 반 7개. 제자대학2학기는 이번 주가 6주차가 되게 날짜를 옮겨요.
- 제자대학2학기 사람들과 기록, 양육국이 고친 칸, 바꾼 총점, 공지, 피드백, 등록을 기다리는 사람
- 새로 들어온 사람 둘(하나는 같은 이름), 내보낸 사람 하나. 앱에서 이름을 적고 반을 고른 폰도 새로 들어온 사람이 돼요
- 구글로 로그인할 시험 관리자. 앱의 구글 로그인 창(에뮬레이터 화면)에서 고르면 돼요.

8080·9099를 다른 프로그램이 쓰면 firebase.json 포트를 바꾸고 환경 변수로 알려 주세요:
    FIRESTORE_PORT=8291 AUTH_PORT=9291 python tool/dev/emu_setup.py   (앱은 --dart-define=FIRESTORE_PORT=8291 …)
"""

from __future__ import annotations

import json
import os
import sys
import time
import urllib.parse
import urllib.request
from datetime import date, timedelta

sys.path.insert(0, __file__.rsplit("\\", 1)[0].rsplit("/", 1)[0])
import seed  # noqa: E402  (같은 폴더의 seed.py)

PROJECT = "coram-deo-biblekang"
FS = f"http://127.0.0.1:{os.environ.get('FIRESTORE_PORT', 8080)}/v1/projects/{PROJECT}/databases/(default)/documents"
AUTH = f"http://127.0.0.1:{os.environ.get('AUTH_PORT', 9099)}/identitytoolkit.googleapis.com/v1/projects/{PROJECT}/accounts"


def call(method: str, url: str, body: dict | None = None) -> dict:
    req = urllib.request.Request(
        url,
        data=json.dumps(body).encode() if body is not None else None,
        method=method,
        headers={"Authorization": "Bearer owner", "Content-Type": "application/json"},
    )
    with urllib.request.urlopen(req) as res:
        raw = res.read()
        return json.loads(raw) if raw else {}


def put(path: str, doc: dict) -> None:
    call("PATCH", f"{FS}/{path}", {"fields": {k: seed.to_value(v) for k, v in doc.items()}})


def iso(days_ago: float = 0) -> dict:
    """Firestore 시각 값"""
    return {"timestampValue": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(time.time() - days_ago * 86400))}


def put_at(path: str, doc: dict, at_key: str = "at", days_ago: float = 0) -> None:
    fields = {k: seed.to_value(v) for k, v in doc.items()}
    call("PATCH", f"{FS}/{path}", {"fields": {**fields, at_key: iso(days_ago)}})


def full(attend: str = "o", bible: int = 127) -> dict:
    """한 주를 다 한 기록 (제자대학2학기 항목)"""
    week = {}
    for item in seed.build_courses()["jedae2"]["items"]:
        for part in item["parts"]:
            if part["type"] == "score":
                continue
            value = 127 if part["type"] == "days" else "o"
            week.setdefault(item["id"], {})[part["id"]] = value
    week["attend"]["att"] = attend
    week["bible"]["main"] = bible
    return week


def main() -> None:
    sys.stdout.reconfigure(encoding="utf-8")
    today = date.today()
    class_day = today + timedelta(days=(5 - today.weekday()) % 7)  # 이번 토요일 = 6주차
    for cid, doc in seed.build_courses().items():
        if cid == "jedae2":
            for i, w in enumerate(doc["weeks"]):
                w["date"] = (class_day + timedelta(weeks=i - 5)).isoformat()
            doc = {**doc, "extras": [], "leaders": {"chief": "강감찬", "chiefUid": "u1", "treasurer": "", "treasurerUid": ""}}
        put(f"courses/{cid}", doc)

    def member(uid: str, name: str, record: dict, days_ago: float = 0) -> None:
        put_at(f"courses/jedae2/members/{uid}", {"name": name, "record": record}, "updatedAt", days_ago)

    member("u1", "강감찬", {str(w): full() for w in (1, 2, 4, 5, 6)})
    member("u2", "이순신", {"1": full(), "2": full("late", 7), "4": full(), "5": full("x", 3), "6": full("late")})
    member("u3", "정약용", {"1": full(), "2": full(), "4": full(), "5": full()})
    member("u4", "김영희", {"6": full()})
    member("u5", "김영희", {str(w): full() for w in (1, 2, 4, 5)}, 7)
    # 새로 들어온 사람: 확인 전 둘(하나는 김영희와 같은 이름), 내보낸 사람 하나
    member("u6", "박하늘", {"6": full()})
    member("u7", "김영희", {"6": full()})
    now = int(time.time() * 1000)
    put("roll/ok", {"uids": {f"u{i}": now for i in range(1, 6)}})
    put_at("out/u8", {"name": "모르는사람", "course": "jedae2", "record": {}, "by": "김국원"})
    fixed = {"v": "late", "by": "김국원", "at": int(time.time() * 1000), "old": "x"}
    put_at("courses/jedae2/fixes/u2", {"cells": {"6": {"attend": {"att": fixed}}}}, "updatedAt")
    changed = {"score": -4, "by": "김국원", "at": int(time.time() * 1000)}
    put("courses/jedae2/scores/u2", {"weeks": {"5": changed}})
    put_at("notices/n1", {"title": "이번 주 교재", "body": "교재 2권을 꼭 가져오세요.\n6시까지 모여요.", "courseIds": [], "by": "박국장"})
    put_at("notices/n2", {"title": "장소가 바뀌어요", "body": "3층 소예배실이에요.", "courseIds": ["jedae2"], "by": "박국장"}, "at", 3)
    put_at("feedback/f1", {"text": "글자를 조금 더 키워 주세요.", "name": "정약용", "uid": "u3", "course": "제자대학2학기"})
    put_at("staffRequests/s1", {"name": "김국원", "email": "staff@example.com"})
    # 구글 로그인 창에서 고를 시험 관리자 (서명 없는 토큰은 에뮬레이터만 받아 줘요)
    google = json.dumps({"sub": "admin", "email": "bible4217@gmail.com", "email_verified": True, "name": "시험 관리자"})
    call(
        "POST",
        f"{AUTH.split('/v1/')[0]}/v1/accounts:signInWithIdp?key=fake",
        {
            "postBody": f"id_token={urllib.parse.quote(google)}&providerId=google.com",
            "requestUri": "http://localhost",
            "returnSecureToken": True,
        },
    )
    print("에뮬레이터 준비 끝: 반 7개, 제자대학2학기 6주차 시험 자료, 시험 관리자")


if __name__ == "__main__":
    main()

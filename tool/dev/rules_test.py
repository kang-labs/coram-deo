"""firestore.rules 확인 (Firestore 에뮬레이터에서). 실제 서버는 건드리지 않아요.

사용법 (프로젝트 폴더에서):
    firebase emulators:exec --only firestore "python tool/dev/rules_test.py"

에뮬레이터는 서명 없는 토큰을 받아 주므로, 익명 사용자·관리자 등을 흉내 내 규칙이 막고 여는지 봐요.
"""

from __future__ import annotations

import base64
import json
import os
import sys
import urllib.error
import urllib.request

PROJECT = "coram-deo-biblekang"
HOST = os.environ.get("FIRESTORE_EMULATOR_HOST", "127.0.0.1:8080")  # emulators:exec가 정해 줘요
BASE = f"http://{HOST}/v1/projects/{PROJECT}/databases/(default)/documents"
DOC = f"projects/{PROJECT}/databases/(default)/documents/"
ADMIN_EMAIL = "bible4217@gmail.com"


def b64(d: dict) -> str:
    return base64.urlsafe_b64encode(json.dumps(d).encode()).decode().rstrip("=")


def token(uid: str, email: str | None = None, verified: bool = False, provider: str = "anonymous") -> str:
    payload = {
        "sub": uid, "user_id": uid, "aud": PROJECT, "iss": f"https://securetoken.google.com/{PROJECT}",
        "iat": 1700000000, "exp": 4000000000, "auth_time": 1700000000,
        "firebase": {"sign_in_provider": provider},
    }
    if email:
        payload["email"] = email
        payload["email_verified"] = verified
    return f"{b64({'alg': 'none', 'typ': 'JWT'})}.{b64(payload)}."


OWNER = "owner"  # 에뮬레이터에서 규칙을 건너뛰는 관리자 토큰 (준비용)


def val(v):
    if isinstance(v, bool):
        return {"booleanValue": v}
    if isinstance(v, int):
        return {"integerValue": str(v)}
    if isinstance(v, str):
        return {"stringValue": v}
    if isinstance(v, list):
        return {"arrayValue": {"values": [val(x) for x in v]}}
    if isinstance(v, dict) and set(v) == {"ts"}:
        return {"timestampValue": v["ts"]}
    if isinstance(v, dict):
        return {"mapValue": {"fields": {k: val(x) for k, x in v.items()}}}
    raise TypeError(v)


def req(method: str, url: str, tok: str, body: dict | None = None) -> int:
    data = json.dumps(body).encode() if body is not None else None
    r = urllib.request.Request(url, data=data, method=method,
                               headers={"Authorization": f"Bearer {tok}", "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(r) as res:
            res.read()
            return res.status
    except urllib.error.HTTPError as e:
        e.read()
        return e.code


def put(path: str, fields: dict, tok: str, server_time: str | None = None, merge: bool = False) -> int:
    """문서 쓰기 (commit). server_time 필드는 서버 시각으로. merge면 적은 필드만 바꿔요."""
    write = {"update": {"name": f"projects/{PROJECT}/databases/(default)/documents/{path}",
                        "fields": {k: val(v) for k, v in fields.items()}}}
    if merge:
        write["updateMask"] = {"fieldPaths": list(fields)}
    if server_time:
        write["updateTransforms"] = [{"fieldPath": server_time, "setToServerValue": "REQUEST_TIME"}]
    return req("POST", f"{BASE}:commit", tok, {"writes": [write]})


def patch(path: str, tok: str, set_: dict | None = None, delete: tuple = (), server_time: str | None = None) -> int:
    """앱의 update()처럼 있는 문서의 고른 칸만 바꾸거나([set_]) 지워요([delete])."""
    write = {"update": {"name": f"projects/{PROJECT}/databases/(default)/documents/{path}",
                        "fields": {k: val(v) for k, v in (set_ or {}).items()}},
             "updateMask": {"fieldPaths": [*(set_ or {}), *delete]}, "currentDocument": {"exists": True}}
    if server_time:
        write["updateTransforms"] = [{"fieldPath": server_time, "setToServerValue": "REQUEST_TIME"}]
    return req("POST", f"{BASE}:commit", tok, {"writes": [write]})


def get(path: str, tok: str) -> int:
    return req("GET", f"{BASE}/{path}", tok)


def list_(path: str, tok: str) -> int:
    return req("GET", f"{BASE}/{path}", tok)


COURSE = {
    "name": "양육A반", "term": "", "weekday": 2, "time": "10:00", "order": 1, "visible": True,
    "weeks": [], "extras": [], "items": [{"id": "qt", "label": "큐티", "parts": []}], "guide": "",
    "program": "yangyuk", "cohort": 25, "semester": 0, "leaders": {"chief": "홍 길동A", "treasurer": "김영희"},
}

results: list[tuple[str, bool]] = []


def check(label: str, got: int, ok: bool) -> None:
    passed = (got == 200) == ok
    results.append((label, passed))
    print(f"{'통과' if passed else '실패'}  {label}  (응답 {got}, 기대 {'허용' if ok else '거절'})")


ENDED = ("endedSemester", "endedAt")


def end(semester: int, tok: str) -> int:
    return patch("config/app", tok, {"endedSemester": semester}, server_time="endedAt")


def reopen(tok: str) -> int:
    return patch("config/app", tok, delete=ENDED)


def vacation() -> None:
    """훈련 종료·다시 열기와, 그에 따라 멈췄다 돌아오는 반장·총무 권한"""
    google = lambda uid: token(uid, f"{uid}@gmail.com", True, "google.com")  # noqa: E731
    admin = token("adm", ADMIN_EMAIL, True, "google.com")
    member, director, stranger = google("vmem"), google("vdir"), google("vstr")
    trainee = token("v1")
    leaders = {"chief": token("v2"), "treasurer": token("v3"), "staff": token("v4")}
    app = "config/app"
    remind = {"by": "홍길동", "count": 1}
    assert put("staff/vmem", {"name": "김국원", "email": "vmem@gmail.com", "role": "member"}, OWNER, "at") == 200
    assert put("staff/vdir", {"name": "박국장", "email": "vdir@gmail.com", "role": "director"}, OWNER, "at") == 200
    old = {k: v for k, v in COURSE.items() if k != "semester"}
    for cid, course in {"v": COURSE, "vold": old, "vnext": {**COURSE, "semester": 1}}.items():
        assert put(f"courses/{cid}", course, OWNER) == 200
        assert put(f"courses/{cid}/members/v1", {"name": "이순신", "record": {}}, OWNER, "updatedAt") == 200
        for role, tok in leaders.items():
            uid = {"chief": "v2", "treasurer": "v3", "staff": "v4"}[role]
            assert put(f"courses/{cid}/leaders/{uid}", {"name": "홍길동", "role": role}, OWNER, "at") == 200

    week = 0

    def can_lead(when: str, cid: str, ok: bool) -> None:
        nonlocal week
        for role, tok in leaders.items():
            week += 1  # 같은 주는 1시간에 한 번만 보낼 수 있어서 매번 다른 주로
            check(f"{when}: {cid} {role} 사람 목록", list_(f"courses/{cid}/members", tok), ok)
            check(f"{when}: {cid} {role} 고친 칸 목록", list_(f"courses/{cid}/fixes", tok), ok)
            check(f"{when}: {cid} {role} 알림 남기기", put(f"courses/{cid}/reminds/{week}", remind, tok, "at"), ok)
            check(f"{when}: {cid} {role} 알림 때 읽기", get(f"courses/{cid}/reminds/{week}", tok), ok)
        check(f"{when}: {cid} 반장 한 사람 기록", get(f"courses/{cid}/members/v1", leaders["chief"]), ok)

    def others(when: str) -> None:
        check(f"{when}: 훈련생 내 기록 읽기", get("courses/v/members/v1", trainee), True)
        check(f"{when}: 훈련생 내 기록 올리기", put("courses/v/members/v1", {"name": "이순신", "record": {}}, trainee, "updatedAt"), True)
        check(f"{when}: 훈련생 사람 목록", list_("courses/v/members", trainee), False)
        check(f"{when}: 국원 사람 목록", list_("courses/v/members", member), True)
        check(f"{when}: 국원 출석부 고치기", put("courses/v/fixes/v1", {"cells": {}}, member, "updatedAt"), True)
        check(f"{when}: 반장 내 인정 문서 읽기(남아 있음)", get("courses/v/leaders/v2", leaders["chief"]), True)

    # 설정 문서가 아직 없음 = 0학기, 훈련 중 (지금 실제 서버 상태)
    can_lead("문서 없음", "v", True)
    can_lead("문서 없음", "vold", True)
    can_lead("문서 없음", "vnext", False)
    first = {"semester": 0, "endedSemester": 0}
    for who, tok in {"훈련생": trainee, "반장": leaders["chief"], "총무": leaders["treasurer"], "모르는 구글": stranger}.items():
        check(f"{who}: 처음 종료", put(app, first, tok, "endedAt"), False)
    check("국원: 문서 없는데 다시 열기", reopen(member), False)
    check("국원: 처음 종료를 1학기로", put(app, {"semester": 1, "endedSemester": 1}, member, "endedAt"), False)
    check("국원: 처음 종료에 끝낸 때 없음", put(app, first, member), False)
    check("국원: 처음 종료에 때를 직접 넣기", put(app, {**first, "endedAt": {"ts": "2026-01-01T00:00:00Z"}}, member), False)
    check("국원: 처음 종료에 모르는 필드", put(app, {**first, "x": 1}, member, "endedAt"), False)
    check("국원: 처음 종료에 글자", put(app, {**first, "endedSemester": "0"}, member, "endedAt"), False)
    check("국원: 처음 종료에 학기 없음", put(app, {"endedSemester": 0}, member, "endedAt"), False)
    check("국원: 다른 설정 문서 만들기", put("config/other", first, member, "endedAt"), False)
    check("국원: 처음 종료 (문서 만들기)", put(app, first, member, "endedAt"), True)
    can_lead("0학기 방학", "v", False)
    can_lead("0학기 방학", "vold", False)
    others("0학기 방학")
    for who, tok in {"훈련생": trainee, "반장": leaders["chief"], "총무": leaders["treasurer"], "모르는 구글": stranger}.items():
        check(f"{who}: 다시 열기", reopen(tok), False)
    check("국원: 끝낸 학기만 지우기", patch(app, member, delete=("endedSemester",)), False)
    check("국원: 끝낸 때만 지우기", patch(app, member, delete=("endedAt",)), False)
    check("국원: 다시 열며 학기 바꾸기", patch(app, member, {"semester": 5}, delete=ENDED), False)
    check("국원: 다시 열며 모르는 필드", patch(app, member, {"x": 1}, delete=ENDED), False)
    check("국원: 설정 문서 지우기", req("DELETE", f"{BASE}/{app}", member), False)
    check("국원: 다시 열기", reopen(member), True)
    can_lead("다시 연 뒤", "v", True)
    can_lead("다시 연 뒤", "vold", True)
    others("다시 연 뒤")
    check("국원: 열려 있는데 또 열기", reopen(member), False)
    check("국원: 처음 종료로 만든 문서에서 또 종료", end(0, member), True)
    check("국원: 방학에 1학기 시작하며 방학 표시 남기기", put(app, {"semester": 1, "endedSemester": 0}, member, "startedAt"), False)
    check("국원: 방학에 2학기로 건너뛰기", put(app, {"semester": 2}, member, "startedAt"), False)
    check("훈련생: 방학에 새 학기", put(app, {"semester": 1}, trainee, "startedAt"), False)
    check("국원: 방학에 새 학기 시작", put(app, {"semester": 1}, member, "startedAt"), True)
    can_lead("1학기", "vnext", True)
    can_lead("1학기", "v", False)
    can_lead("1학기", "vold", False)

    # 1학기: 시작한 때(startedAt)가 있는 문서
    for who, tok in {"훈련생": trainee, "반장": leaders["chief"], "모르는 구글": stranger}.items():
        check(f"{who}: 1학기 종료", end(1, tok), False)
    check("국원: 지난 학기 번호로 종료", end(0, member), False)
    check("국원: 다음 학기 번호로 종료", end(2, member), False)
    check("국원: 끝낸 학기가 글자", patch(app, member, {"endedSemester": "1"}, server_time="endedAt"), False)
    check("국원: 끝낸 때가 글자", patch(app, member, {"endedSemester": 1, "endedAt": "x"}), False)
    check("국원: 끝낸 때 없이 종료", patch(app, member, {"endedSemester": 1}), False)
    check("국원: 종료하며 학기 바꾸기", patch(app, member, {"semester": 2, "endedSemester": 2}, server_time="endedAt"), False)
    check("국원: 종료하며 모르는 필드", patch(app, member, {"endedSemester": 1, "x": 1}, server_time="endedAt"), False)
    check("국원: 종료하며 시작한 때 지우기", put(app, {"semester": 1, "endedSemester": 1}, member, "endedAt"), False)
    check("국장: 1학기 종료", end(1, director), True)
    can_lead("1학기 방학", "vnext", False)
    can_lead("1학기 방학", "v", False)
    check("관리자: 1학기 다시 열기", reopen(admin), True)
    can_lead("1학기 다시 연 뒤", "vnext", True)
    check("관리자: 1학기 종료", end(1, admin), True)
    check("국원: 시작한 때가 글자", put(app, {"semester": 2, "startedAt": "x"}, member), False)
    check("국원: 방학에 2학기 시작", put(app, {"semester": 2}, member, "startedAt"), True)
    can_lead("2학기", "vnext", False)

    # 뒤의 확인은 설정 문서가 없는 처음 상태에서 시작해요
    assert req("DELETE", f"{BASE}/{app}", OWNER) == 200
    for uid in ("vmem", "vdir"):
        assert req("DELETE", f"{BASE}/staff/{uid}", OWNER) == 200


def commit(writes: list[dict], tok: str) -> int:
    return req("POST", f"{BASE}:commit", tok, {"writes": writes})


def write(path: str, fields: dict, mask: list[str] | None = None, server_time: str | None = None) -> dict:
    """commit에 넣을 쓰기 하나. mask가 있으면 있는 문서의 그 칸만."""
    w = {"update": {"name": DOC + path, "fields": {k: val(v) for k, v in fields.items()}}}
    if mask is not None:
        w.update(updateMask={"fieldPaths": mask}, currentDocument={"exists": True})
    if server_time:
        w["updateTransforms"] = [{"fieldPath": server_time, "setToServerValue": "REQUEST_TIME"}]
    return w


def newcomers() -> None:
    """새로 들어온 사람 확인: 확인 명단(roll/ok), 기다리는지 묻기, 내보내기(out), 양육국이 정해 준 이름"""
    google = lambda uid: token(uid, f"{uid}@gmail.com", True, "google.com")  # noqa: E731
    assert put("staff/nm", {"name": "김국원", "email": "nm@gmail.com", "role": "member"}, OWNER) == 200
    assert put("courses/n1", COURSE, OWNER) == 200
    staff, a, b, visitor = google("nm"), token("na"), token("nb"), google("visitor")
    rec = {"name": "이순신", "record": {}, "device": "android"}  # 1.2.10이 올리는 모양
    asks = lambda uid, tok: 200 if get(f"waiting/{uid}", tok) == 404 else 403  # noqa: E731  (문서는 없어요)

    check("명단 없음: 옛 앱이 기록 올리기", put("courses/n1/members/na", rec, a, "updatedAt"), True)
    check("명단 없음: 기다리는지 묻기", asks("na", a), False)
    check("명단 없음: 양육국이 만들기", commit([write("roll/ok", {"uids": {"na": 1}})], staff), False)
    check("명단 없음: 양육국이 한 명 더하기", commit([write("roll/ok", {"uids": {"na": 1}}, ["uids.na"])], staff), False)
    assert put("roll/ok", {"uids": {f"u{i}": 1 for i in range(2000)}}, OWNER) == 200
    check("확인 전: 명단 읽기", get("roll/ok", a), False)
    check("확인 전: 기다리는지 묻기", asks("na", a), True)
    check("남이 기다리는지 묻기", asks("na", b), False)
    check("확인 전: 스스로 확인", commit([write("roll/ok", {"uids": {"na": 1}}, ["uids.na"])], a), False)
    check("양육국 아닌 구글 계정: 확인", commit([write("roll/ok", {"uids": {"na": 1}}, ["uids.na"])], visitor), False)
    many = {"na": 1, **{f"n{i}": 1 for i in range(100)}}
    check("양육국: 101명 한 번에 확인", commit([write("roll/ok", {"uids": many}, [f"uids.{k}" for k in many])], staff), True)
    check("확인된 폰: 명단 읽기 (반장·총무 화면)", get("roll/ok", a), True)
    check("확인된 폰: 기다리는지 묻기", asks("na", a), False)
    check("확인된 폰: 명단 바꾸기", commit([write("roll/ok", {"uids": {"nb": 1}}, ["uids.nb"])], a), False)
    check("양육국: 20명 빼기", commit([write("roll/ok", {}, [f"uids.n{i}" for i in range(20)])], staff), True)
    check("양육국: 21명 한꺼번에 빼기", commit([write("roll/ok", {}, [f"uids.n{i}" for i in range(20, 41)])], staff), False)
    check("양육국: 명단 통째로 덮어쓰기", commit([write("roll/ok", {"uids": {"x": 1}})], staff), False)
    check("양육국: 명단에 다른 필드", commit([write("roll/ok", {"names": "이순신"}, ["names"])], staff), False)
    check("양육국: 명단 지우기", req("DELETE", f"{BASE}/roll/ok", staff), False)

    out = {"name": "이순신", "course": "n1", "record": {}, "by": "김국원"}
    check("훈련생: 남을 내보내기", put("out/nb", out, a, "at"), False)
    kick = [write("out/na", out, server_time="at"), {"delete": DOC + "courses/n1/members/na"}]
    check("양육국: 내보내기", commit(kick, staff), True)
    check("내보낸 폰: 다시 올리기", put("courses/n1/members/na", rec, a, "updatedAt"), False)
    fb = {"text": "장난", "name": "이순신", "uid": "na", "course": ""}
    check("내보낸 폰: 피드백", put("feedback/nf", fb, a, "at"), False)
    check("내보낸 폰: 내보낸 기록 읽기", get("out/na", a), False)
    check("내보낸 폰: 스스로 풀기", req("DELETE", f"{BASE}/out/na", a), False)
    check("내보낸 폰: 내 문서가 있는지 보기", 200 if get("courses/n1/members/na", a) == 404 else 403, True)
    check("내보낸 폰: 반에서 나가기", req("DELETE", f"{BASE}/courses/n1/members/na", a), True)
    check("다른 폰은 그대로 올리기", put("courses/n1/members/nb", rec, b, "updatedAt"), True)
    check("양육국: 내보낸 사람 목록", list_("out", staff), True)
    undo = [write("courses/n1/members/na", {"name": "이순신", "record": {}}, server_time="updatedAt"), {"delete": DOC + "out/na"}]
    check("양육국: 되돌리기", commit(undo, staff), True)
    check("되돌린 폰: 다시 올리기", put("courses/n1/members/na", rec, a, "updatedAt"), True)

    given = {"name": "이순신A", "nameFrom": ["이순신"]}
    check("양육국: 이름 정해 주기 (고친 칸 없이)", put("courses/n1/fixes/na", given, staff, "updatedAt", merge=True), True)
    check("양육국: 원본 이름도 (올린 때는 그대로)", patch("courses/n1/members/na", staff, {"name": "이순신A"}), True)
    check("양육국: 전에 쓰던 이름 없이", put("courses/n1/fixes/nb", {"name": "이순신B"}, staff, "updatedAt"), False)
    check("양육국: 21자 이름", put("courses/n1/fixes/nb", {**given, "name": "가" * 21}, staff, "updatedAt"), False)
    check("본인: 정해 준 이름 바꾸기", put("courses/n1/fixes/na", given, a, "updatedAt"), False)

    letters = "courses/n1/names/n_x"
    pick = lambda uid, letter, tok: commit([write(letters, {"picks": {uid: letter}}, [f"picks.{uid}"])], tok)  # noqa: E731
    check("훈련생: 글자 문서 만들기", put(letters, {"picks": {"na": ""}, "taken": []}, a, "updatedAt"), False)
    check("양육국: 두 폰에 글자 묻기", put(letters, {"picks": {"na": "", "nb": ""}, "taken": ["C"]}, staff, "updatedAt"), True)
    check("양육국: 묻는다고 폰에 알리기", put("courses/n1/fixes/nb", {"ask": "n_x"}, staff, "updatedAt", merge=True), True)
    check("물어본 폰: 글자 문서 읽기", get(letters, a), True)
    check("안 물어본 폰: 글자 문서 읽기", get(letters, u := token("nc")), False)
    check("안 물어본 폰: 글자 고르기", pick("nc", "D", u), False)
    check("훈련생: 글자 문서 목록", list_("courses/n1/names", a), False)
    check("물어본 폰: 이미 쓰는 글자", pick("na", "C", a), False)
    check("물어본 폰: 글자가 아닌 것", pick("na", "AB", a), False)
    check("물어본 폰: 남의 글자 고르기", pick("nb", "A", a), False)
    check("물어본 폰: 글자와 함께 다른 칸도", commit([write(letters, {"picks": {"na": "A"}, "taken": []}, ["picks.na", "taken"])], a), False)
    check("물어본 폰: 글자 고르기", pick("na", "A", a), True)
    check("물어본 폰: 두 번 고르기", pick("na", "B", a), False)
    check("다른 폰: 방금 고른 글자", pick("nb", "A", b), False)
    check("다른 폰: 남은 글자", pick("nb", "B", b), True)
    check("양육국: 글자 바꿔 주기", put(letters, {"picks": {"na": "B", "nb": "A"}, "taken": []}, staff, "updatedAt"), True)


def not_applicable() -> None:
    """'해당 없는 항목'(반 문서의 na): 양육국만 정하고, 반 편집이 지우지 못해요"""
    google = lambda uid: token(uid, f"{uid}@gmail.com", True, "google.com")  # noqa: E731
    assert put("staff/am", {"name": "김국원", "email": "am@gmail.com", "role": "member"}, OWNER) == 200
    assert put("staff/ad", {"name": "박국장", "email": "ad@gmail.com", "role": "director"}, OWNER) == 200
    course, second = "courses/a1", "courses/a2"
    for path in (course, second):
        assert put(path, COURSE, OWNER) == 200
    assert put(f"{course}/leaders/al", {"name": "홍길동", "role": "chief"}, OWNER, "at") == 200
    assert put(f"{course}/leaders/as", {"name": "박목사", "role": "staff"}, OWNER, "at") == 200
    mask = ["na.`2026-11-08`.festival.review"]
    on = lambda path: write(path, {"na": {"2026-11-08": {"festival": {"review": True}}}}, mask, "updatedAt")  # noqa: E731
    off = lambda path: write(path, {}, mask, "updatedAt")  # noqa: E731
    others = {"훈련생": token("at"), "반장": token("al"), "이 반만 보는 양육국": token("as"), "모르는 구글": google("ax")}

    for who, tok in others.items():
        check(f"해당 없음: {who} 정하기", commit([on(course)], tok), False)
    check("해당 없음: 국원 모든 반에 한 번에 정하기", commit([on(course), on(second)], google("am")), True)
    check("해당 없음: 국장 정하기", commit([on(course)], google("ad")), True)
    check("해당 없음: 관리자 정하기", commit([on(course)], token("adm", ADMIN_EMAIL, True, "google.com")), True)
    check("해당 없음: 훈련생이 반 문서 읽기", get(course, others["훈련생"]), True)
    for who, tok in others.items():
        check(f"해당 없음: {who} 되돌리기", commit([off(course)], tok), False)
    no_leaders = {k: v for k, v in COURSE.items() if k != "leaders"}
    check("해당 없음: 1.3.0 앱의 반 편집(merge)", put(course, no_leaders, google("am"), "updatedAt", merge=True), True)
    check("해당 없음: 통째로 저장하며 지우기", put(course, COURSE, google("am"), "updatedAt"), False)
    check("해당 없음: na만 지우기", patch(course, google("am"), delete=("na",)), False)
    check("해당 없음: 맵이 아닌 값", patch(course, google("am"), {"na": "x"}), False)
    check("해당 없음: 너무 많은 주", patch(course, google("am"), {"na": {str(i): {} for i in range(101)}}), False)
    check("해당 없음: 국원 되돌리기", commit([off(course), off(second)], google("am")), True)
    for path in (course, second):
        assert req("DELETE", f"{BASE}/{path}", OWNER) == 200
    for uid in ("am", "ad"):
        assert req("DELETE", f"{BASE}/staff/{uid}", OWNER) == 200


def main() -> None:
    sys.stdout.reconfigure(encoding="utf-8")
    vacation()
    newcomers()
    not_applicable()
    # 준비: 반·코드 (규칙 건너뛰기)
    assert put("courses/c1", COURSE, OWNER) == 200
    assert put("courses/c1/private/codes", {"code": "1234"}, OWNER) == 200

    u1, u2, u3 = token("u1"), token("u2"), token("u3")
    admin = token("adm", ADMIN_EMAIL, True, "google.com")
    fake_admin = token("fake", ADMIN_EMAIL, False, "google.com")
    rec = {"name": "이순신", "record": {"1": {"qt": {"main": 3}}}}

    check("관리자 메일이라도 숫자 비밀번호 로그인: 코드 읽기", get("courses/c1/private/codes", token("pin", ADMIN_EMAIL, True, "password")), False)
    check("익명: 내 자리에 기록 올리기", put("courses/c1/members/u1", rec, u1, "updatedAt"), True)
    check("익명: 남의 자리에 쓰기", put("courses/c1/members/u2", rec, u1, "updatedAt"), False)
    check("익명: 모르는 필드 넣기", put("courses/c1/members/u1", {**rec, "x": 1}, u1, "updatedAt"), False)
    check("익명: 기기 종류와 함께 올리기", put("courses/c1/members/u1", {**rec, "device": "iphone"}, u1, "updatedAt"), True)
    check("익명: 기기 종류가 너무 김", put("courses/c1/members/u1", {**rec, "device": "x" * 11}, u1, "updatedAt"), False)
    check("익명: 기기 종류가 숫자", put("courses/c1/members/u1", {**rec, "device": 1}, u1, "updatedAt"), False)
    check("익명: 시각을 직접 넣기", put("courses/c1/members/u1", {**rec, "updatedAt": "x"}, u1), False)
    check("익명: 내 기록 읽기", get("courses/c1/members/u1", u1), True)
    check("익명: 없는 반에 기록 올리기", put("courses/nope/members/u1", rec, u1, "updatedAt"), False)
    big = {"name": "이순신", "record": {str(i): {} for i in range(61)}}
    check("익명: 주차 61개 넘는 기록", put("courses/c1/members/u1", big, u1, "updatedAt"), False)
    check("익명: 내 문서 지우기", req("DELETE", f"{BASE}/courses/c1/members/u9", token("u9")), True)
    check("익명: 남의 문서 지우기", req("DELETE", f"{BASE}/courses/c1/members/u1", u2), False)
    check("익명(반장 아님): 반 사람 목록 읽기", list_("courses/c1/members", u2), False)
    check("익명: 코드 읽기", get("courses/c1/private/codes", u1), False)

    lead = {"name": "홍길동A", "role": "chief"}
    check("익명: 스스로 반장 되기", put("courses/c1/leaders/u2", lead, u2, "at"), False)
    check("익명: 예전 방식(이름+코드)으로 반장 되기", put("courses/c1/leaders/u2", {"name": "홍길동A", "code": "1234"}, u2, "at"), False)
    check("관리자: 반장 고르기", put("courses/c1/leaders/u2", lead, admin, "at"), True)
    check("관리자: 총무 고르기", put("courses/c1/leaders/u3", {"name": "김영희", "role": "treasurer"}, admin, "at"), True)
    check("관리자: 양육국 고르기", put("courses/c1/leaders/u6", {"name": "박목사", "role": "staff"}, admin, "at"), True)
    check("양육국: 반 사람 목록 읽기", list_("courses/c1/members", token("u6")), True)
    check("양육국: 남의 기록 쓰기", put("courses/c1/members/u1", rec, token("u6"), "updatedAt"), False)
    check("관리자: 모르는 역할", put("courses/c1/leaders/u4", {"name": "박철수", "role": "boss"}, admin, "at"), False)
    check("관리자: 모르는 필드", put("courses/c1/leaders/u4", {**lead, "code": "1234"}, admin, "at"), False)
    check("관리자: 빈 이름", put("courses/c1/leaders/u4", {"name": "", "role": "chief"}, admin, "at"), False)
    check("반장: 내 인정 읽기", get("courses/c1/leaders/u2", u2), True)
    check("익명: 남의 인정 읽기", get("courses/c1/leaders/u2", u1), False)
    # 1.2.8까지 코드로 만든 인정 문서도 그대로 통해요
    assert put("courses/c1/leaders/u5", {"name": "홍길동A", "code": "1234"}, OWNER, "at") == 200
    check("예전 방식 반장: 반 사람 목록 읽기", list_("courses/c1/members", token("u5")), True)
    check("반장: 반 사람 목록 읽기", list_("courses/c1/members", u2), True)
    check("반장: 코드 읽기", get("courses/c1/private/codes", u2), False)
    check("반장: 남의 기록 쓰기", put("courses/c1/members/u1", rec, u2, "updatedAt"), False)

    check("관리자: 코드 읽기", get("courses/c1/private/codes", admin), True)
    check("관리자: 반 사람 목록 읽기", list_("courses/c1/members", admin), True)
    admin2 = token("adm2", "kanglabscontact@gmail.com", True, "google.com")
    stranger = token("str", "someone@gmail.com", True, "google.com")
    check("두 번째 관리자(구글): 코드 읽기", get("courses/c1/private/codes", admin2), True)
    check("두 번째 관리자(구글): 반 사람 목록 읽기", list_("courses/c1/members", admin2), True)
    check("관리자 아닌 구글 계정: 코드 읽기", get("courses/c1/private/codes", stranger), False)
    check("반장: 남의 문서 지우기", req("DELETE", f"{BASE}/courses/c1/members/u1", u2), False)
    check("관리자: 반 사람 지우기", req("DELETE", f"{BASE}/courses/c1/members/u1", admin), True)
    check("관리자: 반장 인정 풀기", req("DELETE", f"{BASE}/courses/c1/leaders/u3", admin), True)
    check("관리자: 없는 문서 지우기(괜찮음)", req("DELETE", f"{BASE}/courses/c1/leaders/none", admin), True)
    back = {"record": {"6": {"attend": {"att": "o"}}}, "fromName": "이순신"}
    check("익명: 돌려주기 상자 직접 넣기", put("courses/c1/restores/u1", back, u1, "at"), False)
    check("관리자: 예전 기록 돌려주기", put("courses/c1/restores/u1", back, admin, "at"), True)
    check("관리자: 돌려주기에 모르는 필드", put("courses/c1/restores/u1", {**back, "x": 1}, admin, "at"), False)
    check("받을 폰: 돌려받은 기록 읽기", get("courses/c1/restores/u1", u1), True)
    check("다른 폰: 남의 돌려받은 기록 읽기", get("courses/c1/restores/u1", u2), False)
    check("다른 폰: 남의 상자 지우기", req("DELETE", f"{BASE}/courses/c1/restores/u1", u2), False)
    check("받을 폰: 가져간 뒤 상자 지우기", req("DELETE", f"{BASE}/courses/c1/restores/u1", u1), True)
    assert put("courses/c2", {**COURSE, "name": "양육B반"}, OWNER) == 200
    mv = {"to": "c2", "record": {}}
    check("익명: 옮기기 상자 직접 넣기", put("courses/c1/moves/u1", mv, u1, "at"), False)
    check("관리자: 반 옮기기", put("courses/c1/moves/u1", mv, admin, "at"), True)
    check("관리자: 없는 반으로 옮기기", put("courses/c1/moves/u2", {**mv, "to": "nope"}, admin, "at"), False)
    check("관리자: 같은 반으로 옮기기", put("courses/c1/moves/u2", {**mv, "to": "c1"}, admin, "at"), False)
    check("관리자: 옮기기에 모르는 필드", put("courses/c1/moves/u2", {**mv, "x": 1}, admin, "at"), False)
    check("관리자: 새 반에 출석부 사본 만들기", put("courses/c2/members/u3", rec, admin, "updatedAt"), True)
    check("반장: 남의 출석부 사본 만들기", put("courses/c2/members/u3", rec, u2, "updatedAt"), False)
    check("관리자: 옮기는 중 목록 읽기", list_("courses/c1/moves", admin), True)
    check("다른 폰: 남의 옮기기 읽기", get("courses/c1/moves/u1", u2), False)
    check("옮길 폰: 옮기기 읽기", get("courses/c1/moves/u1", u1), True)
    check("옮길 폰: 새 반에 기록 올리기", put("courses/c2/members/u1", rec, u1, "updatedAt"), True)
    check("다른 폰: 남의 옮기기 지우기", req("DELETE", f"{BASE}/courses/c1/moves/u1", u2), False)
    check("옮길 폰: 옮긴 뒤 상자 지우기", req("DELETE", f"{BASE}/courses/c1/moves/u1", u1), True)
    check("이메일 확인 안 된 관리자 흉내: 코드 읽기", get("courses/c1/private/codes", fake_admin), False)
    check("관리자: 반 저장(반장 정보 유지)", put("courses/c1", COURSE, admin, "updatedAt"), True)
    picked = {**COURSE, "leaders": {"chief": "홍길동A", "treasurer": "", "chiefUid": "u2", "treasurerUid": ""}}
    check("관리자: 출석부에서 고른 반장 저장", put("courses/c1", picked, admin, "updatedAt"), True)
    check("관리자(1.2.8 앱): 고른 반장 uid 지우며 저장", put("courses/c1", COURSE, admin, "updatedAt"), False)
    cleared = {**COURSE, "leaders": {"chief": "", "treasurer": "", "chiefUid": "", "treasurerUid": ""}}
    check("관리자: 반장 비우기", put("courses/c1", cleared, admin, "updatedAt"), True)
    no_leaders = {k: v for k, v in COURSE.items() if k != "leaders"}
    check("관리자: 반장 정보는 두고 나머지만 저장", put("courses/c1", no_leaders, admin, "updatedAt", merge=True), True)
    check("관리자(예전 앱): 반장 정보 지우며 저장", put("courses/c1", no_leaders, admin, "updatedAt"), False)
    check("익명: 반 저장", put("courses/c1", COURSE, u1, "updatedAt"), False)

    check("관리자: 학기 1로 시작", put("config/app", {"semester": 1}, admin, "startedAt"), True)
    check("관리자: 학기 건너뛰기(3)", put("config/app", {"semester": 3}, admin, "startedAt"), False)
    check("관리자: 학기 2로", put("config/app", {"semester": 2}, admin, "startedAt"), True)
    check("지난 학기 반장: 반 사람 목록 읽기", list_("courses/c1/members", u2), False)

    # 양육국: 국장·국원 (구글 로그인 uid)
    def google(uid: str) -> str:
        return token(uid, f"{uid}@gmail.com", True, "google.com")

    dr, mb, wait = google("dir1"), google("mem1"), google("wait1")
    st = {"name": "박국장", "email": "dir1@gmail.com", "role": "director"}
    rq = {"name": "최국원", "email": "wait1@gmail.com"}
    check("구글 로그인: 기다리는 사람으로 올리기", put("staffRequests/wait1", rq, wait, "at"), True)
    check("구글 로그인: 남의 자리에 올리기", put("staffRequests/dir1", rq, wait, "at"), False)
    check("구글 로그인: 남의 이메일로 올리기", put("staffRequests/wait1", {**rq, "email": "x@gmail.com"}, wait, "at"), False)
    check("확인 안 된 이메일: 기다리는 사람으로 올리기", put("staffRequests/wait1", rq, token("wait1", "wait1@gmail.com", False, "google.com"), "at"), False)
    check("익명: 기다리는 사람으로 올리기", put("staffRequests/u1", rq, u1, "at"), False)
    check("기다리는 사람: 반 사람 목록", list_("courses/c1/members", wait), False)
    check("기다리는 사람: 스스로 등록", put("staff/wait1", {**rq, "role": "member"}, wait, "at"), False)
    check("기다리는 사람: 기다리는 목록 읽기", list_("staffRequests", wait), False)
    check("관리자: 첫 국장 등록", put("staff/dir1", st, admin, "at"), True)
    check("관리자: 등록 없이 양육국 목록 읽기", list_("staff", admin), True)
    check("국장: 기다리는 목록 읽기", list_("staffRequests", dr), True)
    check("국장: 국원 등록", put("staff/mem1", {"name": "김국원", "email": "mem1@gmail.com", "role": "member"}, dr, "at"), True)
    check("국장: 기다리는 사람 지우기", req("DELETE", f"{BASE}/staffRequests/wait1", dr), True)
    check("국장: 모르는 역할", put("staff/x", {**st, "role": "boss"}, dr, "at"), False)
    check("국원: 다른 사람 등록", put("staff/u1", {**st, "role": "member"}, mb, "at"), False)
    check("국원: 스스로 국장 되기", put("staff/mem1", st, mb, "at"), False)
    check("비밀번호 로그인: 국원 자리로 반 사람 목록", list_("courses/c1/members", token("mem1", "mem1@gmail.com", True, "password")), False)
    check("비밀번호 로그인: 국장 자리로 기다리는 목록", list_("staffRequests", token("dir1", "dir1@gmail.com", True, "password")), False)
    check("국원: 기다리는 목록 읽기", list_("staffRequests", mb), False)
    check("국원: 국장 빼기", req("DELETE", f"{BASE}/staff/dir1", mb), False)
    check("국원: 양육국 목록 읽기", list_("staff", mb), True)
    check("익명: 양육국 목록 읽기", list_("staff", u1), False)
    check("반장: 양육국 목록 읽기", list_("staff", u2), False)
    check("국원: 모든 반 사람 목록", list_("courses/c2/members", mb), True)
    check("국원: 반 저장", put("courses/c1", cleared, mb, "updatedAt"), True)
    check("국원: 새 학기", put("config/app", {"semester": 3}, mb, "startedAt"), True)
    check("국원: 학기 건너뛰기", put("config/app", {"semester": 9}, mb, "startedAt"), False)
    check("국원: 반 옮기기", put("courses/c1/moves/u7", mv, mb, "at"), True)
    # 아래 반장 확인은 지금 학기(3) 반에서 해요
    for cid, course in {"c1": cleared, "c2": {**COURSE, "name": "양육B반"}}.items():
        assert put(f"courses/{cid}", {**course, "semester": 3}, OWNER) == 200
    check("지금 학기 반장: 반 사람 목록 읽기", list_("courses/c1/members", u2), True)

    fix = {"cells": {"6": {"attend": {"att": {"v": "o", "by": "김국원", "at": 1, "old": "x"}}}}}
    check("국원: 출석부 고치기", put("courses/c1/fixes/u1", fix, mb, "updatedAt"), True)
    check("본인: 고친 칸 읽기", get("courses/c1/fixes/u1", u1), True)
    check("본인: 고친 칸 바꾸기", put("courses/c1/fixes/u1", fix, u1, "updatedAt"), False)
    check("본인: 고친 칸 지우기", req("DELETE", f"{BASE}/courses/c1/fixes/u1", u1), False)
    check("반장: 고친 칸 목록 읽기", list_("courses/c1/fixes", u2), True)
    check("반장: 출석부 고치기", put("courses/c1/fixes/u1", fix, u2, "updatedAt"), False)
    check("다른 사람: 고친 칸 읽기", get("courses/c1/fixes/u1", u3), False)
    # 원본(members) 고치기: 마지막으로 올린 때는 그대로
    check("본인: 기록 올리기", put("courses/c1/members/u1", rec, u1, "updatedAt"), True)
    patch = f"{BASE}/courses/c1/members/u1?updateMask.fieldPaths=record"
    body = {"fields": {"record": val({"6": {"attend": {"att": "o"}}})}}
    check("국원: 원본의 칸 고치기", req("PATCH", patch, mb, body), True)
    check("반장: 원본의 칸 고치기", req("PATCH", patch, u2, body), False)
    check("본인: 올린 때를 안 바꾸고 쓰기", req("PATCH", patch, u1, body), False)
    check("본인(옛 앱): 통째로 다시 올리기", put("courses/c1/members/u1", rec, u1, "updatedAt"), True)
    check("옛 앱이 올린 뒤에도 고친 칸이 남음", get("courses/c1/fixes/u1", u1), True)

    sc = {"weeks": {"4": {"score": -2, "by": "김국원", "at": 1}}}
    check("국원: 주 총점 바꾸기", put("courses/c1/scores/u1", sc, mb), True)
    check("국원: 총점에 모르는 필드", put("courses/c1/scores/u1", {**sc, "delta": 3}, mb), False)
    check("본인: 총점 바꾸기", put("courses/c1/scores/u1", sc, u1), False)
    check("본인: 총점 읽기", get("courses/c1/scores/u1", u1), False)
    check("반장: 총점 읽기", list_("courses/c1/scores", u2), False)
    rv = {"by": "김국원", "totals": {"u1": 10}}
    check("국원: 검토 완료", put("courses/c1/reviews/6", rv, mb, "at"), True)
    check("반장: 검토 읽기", list_("courses/c1/reviews", u2), False)
    tp = {"items": [{"id": "qt"}], "max": 10, "by": "김국원"}
    check("국원: 과정 틀 저장", put("programs/yangyuk", tp, mb, "at"), True)
    check("국원: 최대 점수가 이상함", put("programs/yangyuk", {**tp, "max": -1}, mb, "at"), False)
    check("반장: 과정 틀 읽기", get("programs/yangyuk", u2), False)
    check("익명: 과정 틀 저장", put("programs/yangyuk", tp, u1, "at"), False)

    nt = {"title": "안내", "body": "내용", "courseIds": [], "by": "김국원"}
    check("국원: 공지 쓰기", put("notices/n1", nt, mb, "at"), True)
    check("국원: 제목 21자", put("notices/n2", {**nt, "title": "가" * 21}, mb, "at"), False)
    check("국원: 내용 100자", put("notices/n3", {**nt, "body": "가" * 100}, mb, "at"), True)
    check("국원: 내용 101자", put("notices/n2", {**nt, "body": "가" * 101}, mb, "at"), False)
    check("국원: 줄바꿈 4번", put("notices/n2", {**nt, "body": "가\n나\n다\n라\n마"}, mb, "at"), False)
    check("익명: 공지 쓰기", put("notices/n2", nt, u1, "at"), False)
    check("반장: 공지 쓰기", put("notices/n2", nt, u2, "at"), False)
    check("익명: 공지 읽기", get("notices/n1", u1), True)
    check("익명: 공지 지우기", req("DELETE", f"{BASE}/notices/n1", u1), False)
    check("반장: 공지 지우기", req("DELETE", f"{BASE}/notices/n1", u2), False)
    check("국원: 공지 지우기", req("DELETE", f"{BASE}/notices/n1", mb), False)
    check("국장: 공지 지우기", req("DELETE", f"{BASE}/notices/n1", dr), True)
    check("관리자: 공지 지우기", req("DELETE", f"{BASE}/notices/n3", admin), True)

    # 등록 알림 (알림 서버도 부른 사람의 로그인으로 이 규칙을 거쳐요)
    rm = {"by": "홍길동", "count": 1}
    check("반장: 자기 반 알림 남기기", put("courses/c1/reminds/6", rm, u2, "at"), True)
    check("국원: 1시간 안에 또 보내기", put("courses/c1/reminds/6", rm, mb, "at"), False)
    check("국원: 다른 주 보내기", put("courses/c1/reminds/7", rm, mb, "at"), True)
    check("관리자: 다른 반 보내기", put("courses/c2/reminds/6", rm, admin, "at"), True)
    check("반장: 다른 반에 보내기", put("courses/c2/reminds/7", rm, u2, "at"), False)
    check("훈련생: 보내기", put("courses/c1/reminds/8", rm, u1, "at"), False)
    check("반장: 마지막으로 보낸 때 읽기", get("courses/c1/reminds/6", u2), True)
    old = {"by": "홍길동", "count": 1, "at": {"ts": "2026-01-01T00:00:00Z"}}
    assert put("courses/c1/reminds/9", old, OWNER) == 200
    check("반장: 1시간 지난 뒤 다시 보내기", put("courses/c1/reminds/9", rm, u2, "at"), True)

    fb = {"text": "글자가 더 크면 좋겠어요", "name": "이순신", "uid": "u1", "course": "양육A반"}
    check("익명: 피드백 보내기", put("feedback/f1", fb, u1, "at"), True)
    check("익명: 남의 이름표로 보내기", put("feedback/f2", fb, u2, "at"), False)
    check("익명: 너무 긴 피드백", put("feedback/f2", {**fb, "text": "가" * 1001}, u1, "at"), False)
    check("본인: 보낸 피드백 하나 읽기", get("feedback/f1", u1), True)
    check("다른 사람: 피드백 읽기", get("feedback/f1", u2), False)
    check("국장: 피드백 목록", list_("feedback", dr), False)
    check("관리자: 피드백 목록", list_("feedback", admin), True)
    check("국장: 피드백 지우기", req("DELETE", f"{BASE}/feedback/f1", dr), False)
    check("관리자: 피드백 지우기", req("DELETE", f"{BASE}/feedback/f1", admin), True)

    check("국원: 예전 코드 읽기", get("courses/c1/private/codes", mb), True)
    check("국장: 국원 빼기", req("DELETE", f"{BASE}/staff/mem1", dr), True)
    check("빠진 국원: 반 사람 목록", list_("courses/c2/members", mb), False)
    check("빠진 국원: 출석부 고치기", put("courses/c1/fixes/u1", fix, mb, "updatedAt"), False)

    failed = [label for label, ok in results if not ok]
    print(f"\n{len(results) - len(failed)}/{len(results)} 통과")
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()

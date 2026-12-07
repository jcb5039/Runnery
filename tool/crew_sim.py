"""점프 크루 함께 달리기 연습: 더미 계정 99명이 앱 대신 움직입니다.

맥 안의 연습 서버(에뮬레이터)에만 연결합니다. 진짜 서버(runnery-f0faf)는 건드리지 않습니다.
파이썬 기본 기능만 씁니다(따로 설치할 것 없음).

실행 순서 (프로젝트 폴더에서):
  0. 연습 서버 켜기 (켜 둔 채로):
       PATH=/opt/homebrew/opt/openjdk@21/bin:$PATH firebase emulators:start --only auth,firestore,functions,database --project runnery-f0faf
     (또는 bash tool/emulator.sh)
  1. 더미 계정 99개 만들기:
       python3 tool/crew_sim.py accounts
  2. 함께 달리기 연습(둘 중 하나):
       python3 tool/crew_sim.py all <크루 코드>   ← 시뮬레이터의 내 계정이 팀장(모집을 엶)
       python3 tool/crew_sim.py host <크루 코드>  ← dummy01이 팀장. 진짜 폰 실험용 앱은 보기만 할 때(step_host 설명)

관리 화면(웹 브라우저): http://127.0.0.1:4000 — 계정과 데이터가 어떻게 바뀌는지 볼 수 있습니다.
  - 위쪽 Authentication: 더미 계정 목록과 '이메일 인증됨' 표시
  - 위쪽 Firestore: users · usernames · profiles 아래 문서들
  - 위쪽 Realtime Database: crewLive 아래, 함께 달리는 동안의 위치(5초마다 바뀜)

읽는 법:
  맨 아래 '1단계' 함수(step_accounts)부터 읽으세요. 거기서 부르는 함수들이 위쪽에 있습니다.
  위쪽 함수들은 '서버에 요청 보내기 → 로그인 → 데이터 쓰기' 순서로 쌓여 있습니다.

알아 둘 말:
  - 로그인 표(토큰): 로그인하면 서버가 주는 긴 글자. "나는 이 계정이에요"라는 증명서라서
    이후 요청마다 같이 보냅니다. 서버는 이걸 보고 보안 규칙(firestore.rules)을 적용합니다.
  - uid: 계정마다 서버가 붙이는 번호. 아이디(dummy01)와 다릅니다.
  - 문서: 서버에 저장되는 데이터 한 덩어리. 'users/abc'처럼 경로로 찾습니다(폴더/파일과 비슷).
"""

import json
import sys
import urllib.error
import urllib.request

# ─────────────────────────────────────────────
# 연습 서버 주소
# ─────────────────────────────────────────────
# 연습 서버는 내 맥(127.0.0.1) 안에서 칸(포트)마다 다른 일을 합니다.
PROJECT = "runnery-f0faf"  # 앱 설정과 이름만 맞춘 것. 데이터는 연습 서버에만 갑니다.
AUTH = "http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1"  # 로그인(계정)
# 데이터(문서). 기본 칸은 8080인데, 이 맥에서는 다른 프로젝트(mix_id)가 8080을 써서 8085로 바꿨습니다
# (firebase.json의 emulators.firestore.port, lib/main.dart와 같은 값이어야 합니다).
FIRESTORE = (
    f"http://127.0.0.1:8085/v1/projects/{PROJECT}/databases/(default)/documents"
)
# 함께 달리는 동안의 실시간 위치(Realtime Database, 2026-12-03 Firestore에서 옮김). 요금이 '받은 횟수'가 아니라
# '받은 양'이라 20명이 5초마다 주고받아도 싸게 듭니다(docs/realtime-location-plan.md).
# ns: 데이터베이스 이름. 진짜 서버 주소(앱의 crew_backend.dart)의 맨 앞 부분과 같습니다.
RTDB = "http://127.0.0.1:9000"
RTDB_NS = f"{PROJECT}-default-rtdb"

# 더미 계정 공통 비밀번호(연습 서버 전용이라 아무 값이나 괜찮습니다).
PASSWORD = "dummy1234"

# 더미 99명(나까지 100명 = 크루 큰 모집 최대 인원, 2026-12-03에 10명 → 20명, 2026-12-06에 20명 → 100명). (아이디, 이름)
# 아이디는 영어 소문자·숫자·_ 4~16자(앱 규칙과 같음).
# range(1, 100)은 1부터 99까지(끝 숫자 100은 안 들어감). {n:02d}는 두 자리로 맞추기(1 → "01").
DUMMIES = [(f"dummy{n:02d}", f"테스트{n}") for n in range(1, 100)]


# ─────────────────────────────────────────────
# 서버에 요청 보내기
# ─────────────────────────────────────────────
def post(url, body, token=None):
    """url로 body(파이썬 사전)를 JSON으로 보내고, 서버의 답을 파이썬 사전으로 돌려줍니다.

    token: 로그인 표(아이디 토큰). 주면 '나는 이 계정이에요'라고 함께 보냅니다.
           "owner"는 연습 서버에서만 쓰는 관리자 표입니다(진짜 서버에는 없음).
    """
    data = json.dumps(body).encode("utf-8")  # 사전 → JSON 글자 → 바이트
    request = urllib.request.Request(url, data=data, method="POST")
    request.add_header("Content-Type", "application/json")
    if token:
        request.add_header("Authorization", f"Bearer {token}")
    try:
        with urllib.request.urlopen(request) as response:
            return json.loads(response.read() or b"{}")
    except urllib.error.HTTPError as e:
        # 서버가 거절하면 이유를 읽어서 알려 줍니다(예: 보안 규칙 위반, 이미 있는 이메일).
        reason = e.read().decode("utf-8", "replace")
        raise RuntimeError(f"{e.code} 거절: {reason}") from None


# ─────────────────────────────────────────────
# 로그인(계정)
# ─────────────────────────────────────────────
def sign_up(email):
    """새 계정을 만들고 (uid, 로그인 표)를 돌려줍니다. 이미 있으면 None."""
    try:
        answer = post(
            f"{AUTH}/accounts:signUp?key=fake",  # 연습 서버는 key 값을 확인하지 않습니다.
            {"email": email, "password": PASSWORD, "returnSecureToken": True},
        )
    except RuntimeError as e:
        if "EMAIL_EXISTS" in str(e):
            return None
        raise
    return answer["localId"], answer["idToken"]


def mark_verified(uid):
    """이메일 인증을 마친 것으로 바꿉니다. 앱은 인증한 계정만 들여보내기 때문입니다.
    진짜로는 메일의 링크를 눌러야 하지만, 연습 서버에서는 관리자 표로 바로 바꿀 수 있습니다."""
    post(f"{AUTH}/projects/{PROJECT}/accounts:update",
         {"localId": uid, "emailVerified": True}, token="owner")


def sign_in(email):
    """로그인해서 (uid, 로그인 표)를 돌려줍니다. 표는 1시간 동안 쓸 수 있습니다."""
    answer = post(
        f"{AUTH}/accounts:signInWithPassword?key=fake",
        {"email": email, "password": PASSWORD, "returnSecureToken": True},
    )
    return answer["localId"], answer["idToken"]


# ─────────────────────────────────────────────
# 데이터(문서) 쓰기
# ─────────────────────────────────────────────
def to_value(v):
    """파이썬 값을 Firestore가 알아듣는 모양으로 바꿉니다.
    예: "민지" → {"stringValue": "민지"}, 31 → {"integerValue": "31"}"""
    if isinstance(v, bool):  # bool은 int보다 먼저 확인해야 합니다(True도 int로 취급되기 때문).
        return {"booleanValue": v}
    if isinstance(v, int):
        return {"integerValue": str(v)}
    if isinstance(v, float):
        return {"doubleValue": v}
    if isinstance(v, str):
        return {"stringValue": v}
    if isinstance(v, list):
        return {"arrayValue": {"values": [to_value(x) for x in v]}}
    if isinstance(v, dict):
        return {"mapValue": {"fields": {k: to_value(x) for k, x in v.items()}}}
    raise TypeError(f"모르는 값: {v!r}")


def doc_name(path):
    """'users/abc' 같은 짧은 경로를 서버가 쓰는 전체 이름으로 바꿉니다."""
    return f"projects/{PROJECT}/databases/(default)/documents/{path}"


def write(path, fields, server_time=None):
    """한 문서를 통째로 씁니다. server_time에 칸 이름을 주면 그 칸에 '서버 시각'을 넣습니다
    (앱의 FieldValue.serverTimestamp()와 같음. 보안 규칙이 이걸 확인하는 칸이 있습니다)."""
    w = {"update": {"name": doc_name(path),
                    "fields": {k: to_value(v) for k, v in fields.items()}}}
    if server_time:
        w["updateTransforms"] = [
            {"fieldPath": server_time, "setToServerValue": "REQUEST_TIME"}]
    return w


def commit(token, writes):
    """여러 문서 쓰기를 한 번에 보냅니다. 하나라도 규칙에 어긋나면 전부 취소됩니다."""
    post(f"{FIRESTORE}:commit", {"writes": writes}, token=token)


def search_keywords(name, user_id):
    """친구 검색어. 앱의 searchKeywords(friend_models.dart)와 똑같이 만듭니다.
    이름의 모든 조각(최대 10글자)과 아이디의 앞부분들."""
    plain = "".join(name.lower().split())
    words = set()
    for start in range(len(plain)):
        for end in range(start + 1, min(len(plain), start + 10) + 1):
            words.add(plain[start:end])
    for end in range(1, len(user_id) + 1):
        words.add(user_id.lower()[:end])
    return sorted(words)


# ─────────────────────────────────────────────
# 1단계: 더미 계정 99개 만들기
# ─────────────────────────────────────────────
def step_accounts():
    """더미 99명을 앱으로 가입한 것과 똑같은 상태로 만듭니다. 다시 실행하면 이미 있는 계정은 건너뜁니다."""
    for user_id, name in DUMMIES:  # 99번 반복. user_id="dummy01", name="테스트1" ...
        email = f"{user_id}@example.com"

        # ① 계정 만들기: 서버가 계정 번호(uid)와 로그인 표를 줍니다.
        made = sign_up(email)
        if made is None:
            print(f"  {user_id}: 이미 있어요(건너뜀)")
            continue  # 이번 사람은 끝내고 다음 사람으로
        uid, _ = made  # 두 값 중 uid만 쓰고 표는 버립니다(_는 '안 씀'이라는 관례).

        # ② 이메일 인증을 마친 것으로 바꾸기(앱은 인증한 계정만 들여보냄).
        mark_verified(uid)

        # ③ 다시 로그인해서 '인증함'이 적힌 새 표를 받기(①의 표에는 '인증 안 함'이 적혀 있음).
        uid, token = sign_in(email)

        # ④ 앱이 가입할 때 쓰는 것과 같은 문서 3개 쓰기:
        #    usernames/{아이디}: 아이디 중복 막기  /  users/{uid}: 내 프로필(이름·나이·체중)
        #    profiles/{uid}: 친구 찾기용 공개 정보
        #    보안 규칙이 'users를 쓸 때 같은 요청에서 아이디를 차지했는지' 확인해서 앞의 둘은 한 번에 보냅니다.
        #    profiles는 '아이디가 이미 내 것인지'를 확인하므로 앞의 둘이 저장된 뒤에 따로 보냅니다.
        commit(token, [
            write(f"usernames/{user_id}", {"uid": uid}),
            write(f"users/{uid}", {
                "name": name, "email": email, "id": user_id,
                "age": 30, "gender": "선택 안 함", "weightKg": 65.0,
            }, server_time="createdAt"),
        ])
        commit(token, [
            write(f"profiles/{uid}", {
                "name": name, "id": user_id,
                "keywords": search_keywords(name, user_id),
            }),
        ])
        print(f"  {user_id} ({name}) 만들었어요 · uid {uid}")


# ─────────────────────────────────────────────
# 2단계부터 쓰는 도구: 읽기, 서버 함수 부르기
# ─────────────────────────────────────────────
FUNCTIONS = f"http://127.0.0.1:5001/{PROJECT}/asia-northeast3"  # 서버 함수(크루 모집·코드)


def get(url, token):
    """url의 내용을 읽어 옵니다(post와 같지만 보내는 내용 없이 '달라'고만 함)."""
    request = urllib.request.Request(url, method="GET")
    request.add_header("Authorization", f"Bearer {token}")
    try:
        with urllib.request.urlopen(request) as response:
            return json.loads(response.read() or b"{}")
    except urllib.error.HTTPError as e:
        raise RuntimeError(f"{e.code} 거절: {e.read().decode('utf-8', 'replace')}") from None


def from_value(v):
    """to_value의 반대: 서버 모양 → 파이썬 값."""
    if "stringValue" in v:
        return v["stringValue"]
    if "integerValue" in v:
        return int(v["integerValue"])
    if "doubleValue" in v:
        return v["doubleValue"]
    if "booleanValue" in v:
        return v["booleanValue"]
    if "arrayValue" in v:
        return [from_value(x) for x in v["arrayValue"].get("values", [])]
    if "mapValue" in v:
        return {k: from_value(x) for k, x in v["mapValue"].get("fields", {}).items()}
    return None  # 시각(timestampValue)·빈 값(nullValue) 등은 여기서는 안 씀


def call(name, token, data):
    """서버 함수(앱의 httpsCallable)를 부릅니다. 보낼 값은 {"data": ...}로 감싸고,
    답은 {"result": ...}에 담겨 옵니다(Firebase 서버 함수의 약속된 모양)."""
    return post(f"{FUNCTIONS}/{name}", {"data": data}, token=token).get("result", {})


def list_docs(path, token):
    """'crews/abc/runs'처럼 묶음(컬렉션) 안의 문서들을 [(문서 번호, 내용 사전)]으로 읽습니다."""
    answer = get(f"{FIRESTORE}/{path}", token)
    return [
        (d["name"].split("/")[-1],
         {k: from_value(v) for k, v in d.get("fields", {}).items()})
        for d in answer.get("documents", [])
    ]


def rtdb_url(path, token):
    """Realtime Database 주소. 끝에 .json을 붙이면 그 자리를 JSON으로 읽고 쓸 수 있습니다.
    로그인 표는 auth=로 붙입니다(문서 서버와 달리 Authorization 머리글을 쓰지 않음)."""
    return f"{RTDB}/{path}.json?ns={RTDB_NS}&auth={token}"


def rtdb_get(path, token):
    """Realtime Database의 한 자리를 읽습니다. 비어 있으면 None."""
    try:
        with urllib.request.urlopen(rtdb_url(path, token)) as response:
            return json.loads(response.read() or b"null")
    except urllib.error.HTTPError as e:
        raise RuntimeError(f"{e.code} 거절: {e.read().decode('utf-8', 'replace')}") from None


def rtdb_update(path, body, token):
    """Realtime Database의 path 아래 여러 자리를 한 번에 씁니다(PATCH: 적은 자리만 바꾸고 나머지는 그대로).
    body의 열쇠는 path 아래의 상대 주소입니다. 예) {"state/내uid": {...}, "route/내uid/12": "37.5,127.0"}
    보안 규칙(database.rules.json)이 자리마다 따로 검사합니다(명단에 있는 본인 자리만 허용)."""
    request = urllib.request.Request(rtdb_url(path, token), data=json.dumps(body).encode(), method="PATCH")
    try:
        with urllib.request.urlopen(request) as response:
            response.read()
    except urllib.error.HTTPError as e:
        raise RuntimeError(f"{e.code} 거절: {e.read().decode('utf-8', 'replace')}") from None


def read_doc(path, token):
    """문서 하나를 읽습니다. 없으면 None."""
    try:
        d = get(f"{FIRESTORE}/{path}", token)
    except RuntimeError as e:
        if e.args[0].startswith("404"):
            return None
        raise
    return {k: from_value(v) for k, v in d.get("fields", {}).items()}


# ─────────────────────────────────────────────
# 4단계에서 쓰는 도구: 길 만들기
# ─────────────────────────────────────────────
import math  # noqa: E402  (공부용이라 쓰는 곳 가까이에 둠)
import time  # noqa: E402

# 모두 같이 달리는 길. 출발점에서 (동쪽으로 m, 북쪽으로 m) 꺾이는 점들. 다 이으면 약 1.7km.
WAYPOINTS_M = [(0, 0), (400, 0), (400, 300), (900, 300), (900, 700)]
DEFAULT_START = (37.5275, 126.9340)  # 팀장 위치를 못 받으면 여의도 한강공원에서 출발

ROUTE_STEP_M = 15.0  # 앱과 같음: 15m마다 길에 점 하나(together_live.dart의 routeStepMeters)
TICK_S = 5           # 앱과 같음: 5초마다 올림(together_live.dart의 interval)
RUN_SECONDS = 5 * 60  # 5분 동안 달림


def offset(start, east_m, north_m):
    """출발점에서 동쪽·북쪽으로 몇 m 간 곳의 (위도, 경도). 위도 1도 ≈ 111km."""
    lat = start[0] + north_m / 111_000
    lng = start[1] + east_m / (111_000 * math.cos(math.radians(start[0])))
    return (lat, lng)


def point_at(start, meters):
    """길을 따라 meters만큼 간 곳의 (위도, 경도). 길 끝을 넘으면 끝에 서 있습니다."""
    for (x1, y1), (x2, y2) in zip(WAYPOINTS_M, WAYPOINTS_M[1:]):  # 꺾이는 점 두 개씩 짝지어 한 구간
        length = math.hypot(x2 - x1, y2 - y1)
        if meters <= length:
            t = meters / length  # 이 구간에서 몇 % 왔는지
            return offset(start, x1 + (x2 - x1) * t, y1 + (y2 - y1) * t)
        meters -= length
    return offset(start, *WAYPOINTS_M[-1])


def r5(v):
    """소수 다섯째 자리(약 1m)까지 반올림. 앱과 같은 자릿수."""
    return round(v, 5)


def point_text(p):
    """길의 점 하나를 '위도,경도' 글자로(앱의 RtdbLive.pointText와 같음). 순서는 자리 번호(route/uid/번호)가 맡습니다."""
    return f"{r5(p[0])},{r5(p[1])}"


# ─────────────────────────────────────────────
# 2~5단계: 크루 코드로 들어가 → 모집 참여·준비 → 출발하면 5분 달리기 → 끝내기
# ─────────────────────────────────────────────
def step_all(code):
    """python3 tool/crew_sim.py all <크루 코드 6자리>

    시뮬레이터에서 할 일: 크루 만들기 → 코드 확인 → 이 명령 실행 → 함께 달리기 모집 열기
    → 더미 99명이 '준비 완료'가 되면 출발 누르기. 나머지는 이 파일이 합니다.
    """
    # ── 2단계: 99명 모두 로그인하고 크루 코드로 크루에 들어가기 ──
    crew_id, dummies = join_crew(code)
    first = dummies[0]["token"]  # 모집을 찾아 읽을 때는 첫 더미의 표로 읽습니다(크루 멤버면 누구나 읽음)

    # ── 3단계: 팀장(시뮬레이터)이 모집을 열 때까지 2초마다 확인 → 모두 참여·준비 완료 ──
    print("시뮬레이터에서 크루 채팅방 → 함께 달리기 모집을 열어 주세요. 기다리는 중...")
    run_id = None
    while run_id is None:
        for rid, run in list_docs(f"crews/{crew_id}/runs", first):
            if run.get("status") == "open":
                run_id = rid
        time.sleep(2)
    for d in dummies:
        # join: 모집에 들어가기(서버가 비어 있는 색을 자동으로 줍니다), ready: 준비 완료
        call("crewRun", d["token"], {"crewId": crew_id, "action": "join", "runId": run_id})
        call("crewRun", d["token"], {"crewId": crew_id, "action": "ready", "runId": run_id, "ready": True})
        print(f"  {d['id']}: 모집 참여 · 준비 완료")

    print("모두 준비됐어요. 시뮬레이터에서 '출발'을 눌러 주세요. 기다리는 중...")
    run_path = f"crews/{crew_id}/runs/{run_id}"
    while (read_doc(run_path, first) or {}).get("status") != "started":
        time.sleep(1)

    # ── 4단계: 5분 동안 같은 길을, 각자 다른 페이스로 달리기 ──
    # 출발점: 팀장 폰이 올린 위치(출발 뒤 몇 초 안에 올라옴, Realtime Database). 못 받으면 여의도에서 출발.
    run = read_doc(run_path, first)
    host_live = None
    for _ in range(10):
        host_live = rtdb_get(f"crewLive/{run_id}/state/{run['host']}", first)
        if host_live and "lat" in host_live:
            break
        time.sleep(1)
    start = (host_live["lat"], host_live["lng"]) if host_live and "lat" in host_live else DEFAULT_START
    run_and_finish(dummies, crew_id, run_id, start)
    print("끝! 시뮬레이터에서 러닝을 끝내고 결과 화면·'함께 달린 기록'을 확인해 보세요.")


def join_crew(code):
    """더미 99명이 로그인하고 크루 코드로 크루에 들어갑니다. (크루 번호, 더미 목록)을 돌려줍니다.
    이미 멤버면 서버 함수가 크루 번호만 알려 줍니다(다시 들어가지 않음)."""
    dummies = []  # [{"id", "uid", "token"}]
    crew_id = None
    for user_id, _ in DUMMIES:
        uid, token = sign_in(f"{user_id}@example.com")
        crew_id = call("crewCode", token, {"action": "join", "code": code})["crewId"]
        dummies.append({"id": user_id, "uid": uid, "token": token})
        print(f"  {user_id}: 크루에 들어갔어요")
    return crew_id, dummies


def run_and_finish(dummies, crew_id, run_id, start):
    """출발한 모집에서 더미들이 start부터 5분 동안 달리고, 각자 끝냅니다(4·5단계).
    위치는 Realtime Database의 crewLive/{모집}에 씁니다(서버 함수가 명단을 먼저 적어 둠)."""
    print(f"출발점: {start}")

    for i, d in enumerate(dummies):
        # 1km에 걸리는 초. 4분30초(270초) ~ 9분(540초) 10가지를 돌려 씁니다.
        # i % 10: i를 10으로 나눈 나머지(0~9) → 11번째 사람은 다시 첫 페이스. 99명이 걷기 속도가 되지 않게.
        d["pace"] = 270 + (i % 10) * 30
        d["route"] = []           # 지나간 길의 점들
        d["sent"] = 0             # 지금까지 서버에 올린 점 수
        print(f"  {d['id']}: 페이스 {d['pace'] // 60}분 {d['pace'] % 60:02d}초/km")

    began = time.time()
    while True:
        elapsed = min(time.time() - began, RUN_SECONDS)
        for d in dummies:
            meters = elapsed / d["pace"] * 1000  # 지금까지 달린 거리
            # 15m마다 길에 점을 하나씩 더합니다(앱과 같은 방식).
            while len(d["route"]) * ROUTE_STEP_M <= meters:
                d["route"].append(point_at(start, len(d["route"]) * ROUTE_STEP_M))
            route = d["route"]
            here = point_at(start, meters)
            # 5초마다 보내는 한 번(앱의 RtdbLive.updates와 같음): 지금 상태 하나 + 지난번 뒤에 새로 생긴 점만.
            # 받는 폰에는 바뀐 부분만 가서 작게 유지됩니다(상태 약 90바이트, 점 하나 약 25바이트).
            body = {
                f"state/{d['uid']}": {
                    "km": round(meters / 1000, 2),   # 거리(km, 소수 둘째 자리)
                    "sec": int(elapsed),             # 움직인 시간(초)
                    "paused": False,
                    "lat": r5(here[0]), "lng": r5(here[1]),
                    "at": {".sv": "timestamp"},      # 서버가 지금 시각으로 바꿔 넣는 약속된 값
                },
            }
            for j in range(d["sent"], len(route)):
                body[f"route/{d['uid']}/{j}"] = point_text(route[j])
            rtdb_update(f"crewLive/{run_id}", body, d["token"])
            d["sent"] = len(route)
        left = RUN_SECONDS - elapsed
        fastest = int(elapsed / dummies[0]["pace"] * 1000)  # dummy01이 제일 빠름
        print(f"  {int(elapsed)}초 · 가장 빠른 사람 {fastest}m · 남은 시간 {int(left)}초")
        if left <= 0:
            break
        time.sleep(TICK_S)

    # ── 5단계: 각자 끝내기(기록을 서버 함수에 알림) ──
    for d in dummies:
        km = round(RUN_SECONDS / d["pace"], 2)
        call("crewRun", d["token"], {
            "crewId": crew_id, "action": "finish", "runId": run_id,
            "result": {"recordId": "", "distanceKm": km,
                       "movingSeconds": RUN_SECONDS, "kcal": int(km * 65)},
        })
        print(f"  {d['id']}: 끝냈어요 · {km}km")


# ─────────────────────────────────────────────
# 더미가 팀장: 진짜 폰은 채팅방 카드를 보기만 할 때
# ─────────────────────────────────────────────
JOIN_GAP_S = 6     # 한 명씩 들어오는 간격(초). 카드의 얼굴이 1명씩 늘어나는 걸 볼 수 있게
START_WAIT_S = 60  # 모두 준비된 뒤 출발까지 기다리는 시간(초). 이 동안 카드를 캡처


def step_host(code):
    """python3 tool/crew_sim.py host <크루 코드 6자리>

    왜 따로 있나: 아이폰의 Firebase 서버 함수 도구는 로그인 정보를 http로 '다른 기기'에 보내지 않습니다
    ("Refusing to send Auth ... tokens over HTTP to non-loopback host"). 그래서 진짜 폰의 실험용 앱
    ('점프 테스트')은 맥 연습 서버의 서버 함수(모집 만들기·참여·출발)를 부를 수 없습니다.
    읽기(채팅방·카드)는 다른 도구라 됩니다. 그래서 모집은 dummy01이 열고, 폰은 카드를 보기만 합니다.

    폰에서 할 일: 크루 채팅방을 열어 두고 함께 달리기 카드가 어떻게 바뀌는지 보기.
    """
    # ① 99명 로그인 → 크루에 들어가기
    crew_id, dummies = join_crew(code)
    host, others = dummies[0], dummies[1:]  # 리스트 자르기: [0]은 첫 사람, [1:]은 두 번째부터 끝까지

    # ② dummy01이 모집 열기(앱의 '함께 달리기 만들기'와 같음). 채팅방에 카드가 올라갑니다.
    run_id = call("crewRun", host["token"],
                  {"crewId": crew_id, "action": "create", "title": "더미 모집"})["runId"]
    print(f"  {host['id']}: 모집을 열었어요 · 모집 번호 {run_id}")

    # ③ 나머지 98명이 JOIN_GAP_S초 간격으로 한 명씩 참여·준비 → 카드 얼굴 수가 2, 3, 4…로 늘어남
    for n, d in enumerate(others, start=2):  # start=2: 세는 번호를 2부터(팀장이 1번째)
        time.sleep(JOIN_GAP_S)
        call("crewRun", d["token"], {"crewId": crew_id, "action": "join", "runId": run_id})
        call("crewRun", d["token"], {"crewId": crew_id, "action": "ready", "runId": run_id, "ready": True})
        print(f"  {d['id']}: 참여 · 준비 완료 (모두 {n}명)")

    # ④ 잠깐 기다렸다가 dummy01이 출발(팀장만 출발할 수 있음)
    print(f"모두 준비됐어요. {START_WAIT_S}초 뒤 출발해요.")
    time.sleep(START_WAIT_S)
    call("crewRun", host["token"], {"crewId": crew_id, "action": "start", "runId": run_id})
    print("출발!")

    # ⑤ 5분 달리고 각자 끝내기. 모두 끝내면 서버가 팀 기록을 'ended'로 닫습니다.
    run_and_finish(dummies, crew_id, run_id, DEFAULT_START)
    print("끝! 폰의 채팅방 카드가 '기록 보기'로 바뀌었는지 확인해 보세요.")


# ─────────────────────────────────────────────
# 실행: python3 tool/crew_sim.py <단계 이름> [값]
# ─────────────────────────────────────────────
def step_verify(email):
    """python3 tool/crew_sim.py verify <이메일>
    시뮬레이터 앱에서 가입한 내 계정을 '이메일 인증함'으로 바꿉니다(연습 서버는 메일을 보내지 않음).
    바꾼 뒤 앱의 인증 안내 화면에서 '인증했어요'(확인) 버튼을 누르면 들어가집니다."""
    # 이메일로 계정 번호(uid)를 찾습니다. 관리자 표("owner")라서 아무 계정이나 찾을 수 있습니다.
    found = post(f"{AUTH}/projects/{PROJECT}/accounts:lookup", {"email": [email]}, token="owner")
    for user in found.get("users", []):
        mark_verified(user["localId"])
        print(f"  {email}: 인증 처리했어요")
        return
    print(f"  {email}: 그런 계정이 없어요")


CHAT_LINES = [
    "안녕하세요! 반가워요 🙌", "오늘 날씨 좋네요", "몇 시에 뛰어요?", "저는 천천히 갈게요",
    "물 챙기세요~", "여의도 코스 좋아요", "준비 완료!", "오늘 5km 목표!", "파이팅 🔥",
]


def step_chat(code):
    """python3 tool/crew_sim.py chat <크루 코드>
    더미 99명이 크루 채팅방에 한 마디씩, 2초 간격으로 보냅니다."""
    import secrets  # 메시지 문서 번호(무작위 20글자)를 만들 때 씀

    # zip: 두 목록을 한 줄씩 짝지어 반복. 문구(9개)가 사람(99명)보다 적어서 cycle로 문구를 처음부터 다시 돌려 씁니다
    # (zip은 짧은 쪽이 끝나면 멈추므로, cycle이 없으면 9명만 말함).
    from itertools import cycle

    for (user_id, _), line in zip(DUMMIES, cycle(CHAT_LINES)):
        uid, token = sign_in(f"{user_id}@example.com")
        # 이미 크루 멤버면 서버 함수가 크루 번호만 알려 줍니다(다시 들어가지 않음).
        crew_id = call("crewCode", token, {"action": "join", "code": code})["crewId"]
        message = write(f"crews/{crew_id}/messages/{secrets.token_hex(10)}",
                        {"uid": uid, "kind": "text", "text": line}, server_time="createdAt")
        # 크루 문서의 '마지막 메시지'(채팅 목록에 보이는 미리보기)도 같이 바꿉니다(앱과 같음).
        # updateMask: 이 칸(lastMessage)만 바꾸고 크루 문서의 다른 칸은 그대로 둔다는 뜻.
        last = write(f"crews/{crew_id}", {"lastMessage": {"uid": uid, "text": line}},
                     server_time="lastMessage.at")
        last["updateMask"] = {"fieldPaths": ["lastMessage"]}
        commit(token, [message, last])
        print(f"  {user_id}: {line}")
        time.sleep(2)


STEPS = {"accounts": step_accounts, "all": step_all, "host": step_host, "verify": step_verify, "chat": step_chat}

if __name__ == "__main__":
    if len(sys.argv) < 2 or sys.argv[1] not in STEPS:
        print("사용법: python3 tool/crew_sim.py " + " | ".join(STEPS))
        sys.exit(1)
    STEPS[sys.argv[1]](*sys.argv[2:])

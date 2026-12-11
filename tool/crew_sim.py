"""점프 크루 함께 달리기 연습: 더미 계정 99명이 앱 대신 움직입니다.

기본은 맥 안의 연습 서버(에뮬레이터)에 연결합니다. 진짜 서버(runnery-f0faf)로는 부하 실험(load) 하나만,
끝에 --real을 붙였을 때만 갑니다(맨 아래 '부하 실험' 설명).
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
import os
import re
import sys
import urllib.error
import urllib.request

# ─────────────────────────────────────────────
# 서버 주소: 연습 서버(기본) 또는 진짜 서버(--real)
# ─────────────────────────────────────────────
# 명령 끝에 --real이 있으면 진짜 서버로 보냅니다. sys.argv는 명령에 적은 낱말들의 목록입니다.
REAL = "--real" in sys.argv
# --phone: 큰 실험에서 크루1·모집1에 실제 폰 자리를 하나 비워 두고, 폰이 들어올 때까지 기다립니다(화면 버벅임 보기).
PHONE = "--phone" in sys.argv
PROJECT = "runnery-f0faf"  # 연습 서버에서는 앱 설정과 이름만 맞춘 것이고, 데이터는 연습 서버에만 갑니다.

if REAL:
    # 진짜 서버 주소들. 앱이 쓰는 것과 같은 곳입니다.
    AUTH = "https://identitytoolkit.googleapis.com/v1"  # 로그인(계정)
    FIRESTORE = f"https://firestore.googleapis.com/v1/projects/{PROJECT}/databases/(default)/documents"
    FUNCTIONS = f"https://asia-northeast3-{PROJECT}.cloudfunctions.net"  # 서버 함수(서울)
    RTDB = f"https://{PROJECT}-default-rtdb.asia-southeast1.firebasedatabase.app"  # 실시간 위치(싱가포르)
    RTDB_NS = None  # 진짜 서버는 주소에 데이터베이스 이름이 들어 있어 따로 붙이지 않습니다.
    # 앱 열쇠(API 키): '어느 앱에서 온 요청인지' 알리는 공개 값이라 비밀이 아닙니다(앱 안에도 그대로 들어 있음).
    # 여기에 베껴 적지 않고 앱 설정 파일에서 읽어 옵니다. 안드로이드용·아이폰용 두 개가 있어 되는 것을 골라 씁니다.
    _options = os.path.join(os.path.dirname(__file__), "..", "lib", "firebase_options.dart")
    API_KEYS = re.findall(r"apiKey: '([^']+)'", open(_options, encoding="utf-8").read())
    API_KEY = API_KEYS[0]
else:
    # 연습 서버는 내 맥(127.0.0.1) 안에서 칸(포트)마다 다른 일을 합니다.
    AUTH = "http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1"  # 로그인(계정)
    # 데이터(문서). 기본 칸은 8080인데, 이 맥에서는 다른 프로젝트(mix_id)가 8080을 써서 8085로 바꿨습니다
    # (firebase.json의 emulators.firestore.port, lib/main.dart와 같은 값이어야 합니다).
    FIRESTORE = (
        f"http://127.0.0.1:8085/v1/projects/{PROJECT}/databases/(default)/documents"
    )
    FUNCTIONS = f"http://127.0.0.1:5001/{PROJECT}/asia-northeast3"  # 서버 함수(크루 모집·코드)
    # 함께 달리는 동안의 실시간 위치(Realtime Database, 2026-12-03 Firestore에서 옮김). 요금이 '받은 횟수'가 아니라
    # '받은 양'이라 20명이 5초마다 주고받아도 싸게 듭니다(docs/realtime-location-plan.md).
    # ns: 데이터베이스 이름. 진짜 서버 주소(앱의 crew_backend.dart)의 맨 앞 부분과 같습니다.
    RTDB = "http://127.0.0.1:9000"
    RTDB_NS = f"{PROJECT}-default-rtdb"
    API_KEYS = ["fake"]  # 연습 서버는 앱 열쇠 값을 확인하지 않습니다.
    API_KEY = "fake"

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
            f"{AUTH}/accounts:signUp?key={API_KEY}",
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
        f"{AUTH}/accounts:signInWithPassword?key={API_KEY}",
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
    ns = f"ns={RTDB_NS}&" if RTDB_NS else ""  # 연습 서버만 데이터베이스 이름을 붙입니다.
    return f"{RTDB}/{path}.json?{ns}auth={token}"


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



# ─────────────────────────────────────────────
# 부하 실험: 여러 명이 '같은 순간에' 몰릴 때 서버가 어떻게 되는지 재기
# ─────────────────────────────────────────────
# python3 tool/crew_sim.py load [인원] [달리는 초]           ← 연습 서버
# python3 tool/crew_sim.py load [인원] [달리는 초] --real    ← 진짜 서버(runnery-f0faf)
#
# 준비: node tool/loadtest_accounts.js make <인원> [--real] 로 더미 계정을 먼저 만듭니다.
#       끝나면 node tool/loadtest_accounts.js delete --yes [--real] 로 지웁니다.
#
# 위쪽 단계들과 다른 점:
#   - 한 명씩 차례로가 아니라 모두가 같은 순간에 보냅니다. 실패해도 다시 보내지 않고, 몇 번·왜 실패했는지 셉니다
#     (목적은 '잘 끝내기'가 아니라 문제를 드러내기).
#   - 더미마다 서버와의 연결을 열어 둔 채로 다시 씁니다(앱도 그렇게 합니다). 위쪽 post()는 요청마다 새로 연결해서
#     연결하는 시간까지 재어지므로, 답 시간을 잴 때는 맞지 않습니다.
#   - 팀장도 더미(첫 번째 더미)라서 앱 없이 혼자 돕니다. 앱으로 보고 싶으면 화면에 찍히는 크루 코드로 들어가면 됩니다.
#
# 한 모집은 100명까지(조 5개 × 20명)라서 인원은 100이 최대입니다.
import http.client  # noqa: E402  연결을 열어 둔 채로 요청을 보내는 기본 도구
import secrets  # noqa: E402
import socket  # noqa: E402
import statistics  # noqa: E402
import threading  # noqa: E402  여러 더미가 동시에 움직이게 하는 기본 도구(스레드)
import urllib.parse  # noqa: E402
from collections import Counter  # noqa: E402
from concurrent.futures import ThreadPoolExecutor  # noqa: E402

# 더미 계정 목록 파일(tool/loadtest_accounts.js가 만듦). 저장소 밖에 있습니다.
ACCOUNTS_FILE = os.path.expanduser(f"~/.config/jump-loadtest/accounts.{'real' if REAL else 'emu'}.json")
APP_VERSION = 3   # 서버가 확인하는 앱 버전(functions/crew_member.js의 MEMBER_CLIENT). 이보다 낮으면 모집에 못 들어옵니다.
GROUP_SIZE = 20   # 한 조 최대 인원(functions/crew_run.js의 GROUP_MAX)
LOGIN_WAVE = 10   # 로그인은 10명씩. 한 맥(한 인터넷 주소)에서 한꺼번에 로그인하면 걸리는 제한을 피하려는 것으로,
                  # 진짜 사용자는 각자 다른 주소라 해당이 없습니다. 로그인은 이 실험의 대상이 아닙니다.

_SSL = []


def ssl_context():
    """암호화 연결 설정. 만들 때 인증서 목록을 읽느라 느려서, 한 프로그램 안에서 하나를 만들어 같이 씁니다."""
    if not _SSL:
        import ssl
        _SSL.append(ssl.create_default_context())
    return _SSL[0]


SUMMARY = []      # 장면별 결과 한 줄씩. 맨 끝에 모아서 다시 보여 줍니다.
RECONNECTS = 0    # 열어 둔 연결이 끊겨 다시 연결한 횟수(도구 쪽 사정이라 따로 셉니다)


class Line:
    """더미 한 명이 서버들과 열어 둔 연결 묶음. 서버(주소)마다 연결 하나를 열어 두고 계속 씁니다."""

    def __init__(self):
        self.conns = {}  # {(http/https, 서버 주소): 연결}

    def _conn(self, parts):
        key = (parts.scheme, parts.netloc)
        if key not in self.conns:
            if parts.scheme == "https":
                self.conns[key] = http.client.HTTPSConnection(parts.netloc, timeout=120, context=ssl_context())
            else:
                self.conns[key] = http.client.HTTPConnection(parts.netloc, timeout=120)
        return self.conns[key]

    def warm(self, url):
        """미리 연결만 해 둡니다. 재는 시간에 '연결하는 시간'이 섞이지 않게 하려는 것입니다."""
        conn = self._conn(urllib.parse.urlsplit(url))
        if conn.sock is None:
            conn.connect()

    def send(self, method, url, body=None, token=None):
        """요청 하나를 보내고 (상태 번호, 답 글자, 걸린 초)를 돌려줍니다. 상태 200이 성공, 0은 연결 자체가 안 된 것."""
        global RECONNECTS
        parts = urllib.parse.urlsplit(url)
        path = parts.path + ("?" + parts.query if parts.query else "")
        data = json.dumps(body).encode("utf-8") if body is not None else None
        headers = {"Content-Type": "application/json"}
        if token:
            headers["Authorization"] = f"Bearer {token}"
        began = time.time()
        for attempt in (1, 2):
            conn = self._conn(parts)
            try:
                conn.request(method, path, body=data, headers=headers)
                response = conn.getresponse()
                return response.status, response.read().decode("utf-8", "replace"), time.time() - began
            except (http.client.HTTPException, OSError) as e:
                # 오래 쉬던 연결을 서버가 끊어 둔 경우입니다. 한 번만 새로 연결해 다시 보냅니다.
                conn.close()
                self.conns.pop((parts.scheme, parts.netloc), None)
                if attempt == 2:
                    return 0, f"연결 실패: {e}", time.time() - began
                RECONNECTS += 1


def reason_of(status, text):
    """실패한 답에서 이유 한 줄을 꺼냅니다. 서버마다 모양이 달라 여러 가지를 봅니다."""
    try:
        error = json.loads(text).get("error")
    except (ValueError, AttributeError):
        return f"HTTP {status}: {text[:80]}"
    if isinstance(error, dict):
        return str(error.get("message") or error.get("status") or status)
    return str(error or f"HTTP {status}")


def report(title, answers):
    """한 장면의 답들 [(상태, 답 글자, 걸린 초)]을 세어 한 줄로 찍고, 성공 여부 목록을 돌려줍니다."""
    oks = [status == 200 for status, _, _ in answers]
    secs = sorted(sec for _, _, sec in answers)
    reasons = Counter(reason_of(status, text) for status, text, _ in answers if status != 200)
    line = (f"{title}: 성공 {sum(oks)}/{len(answers)} · 답까지 가운데 {statistics.median(secs):.2f}초"
            f" · 가장 느림 {secs[-1]:.2f}초")
    print("▶ " + line)
    for reason, n in reasons.most_common():
        print(f"    실패 {n}번: {reason}")
    SUMMARY.append((line, reasons))
    return oks


def together(title, people, job, warm=None):
    """people 모두가 같은 순간에 job(사람)을 합니다. job은 Line.send의 답을 그대로 돌려줘야 합니다.

    Barrier(문): 모두가 문 앞에 모일 때까지 기다렸다가 한꺼번에 열립니다. 그래서 '동시에'가 됩니다.
    """
    if not people:
        return []
    with ThreadPoolExecutor(len(people)) as pool:
        if warm:
            list(pool.map(lambda p: p["line"].warm(warm), people))
        gate = threading.Barrier(len(people))

        def one(person):
            gate.wait()
            return job(person)

        answers = list(pool.map(one, people))
    return report(title, answers)


def fn_call(person, name, data):
    """서버 함수를 부릅니다(위쪽 call과 같지만 열어 둔 연결로 보내고, 걸린 시간도 돌려줌)."""
    return person["line"].send("POST", f"{FUNCTIONS}/{name}", {"data": data}, person["token"])


def listen(person, run_id, part, stop, got):
    """앱처럼 모집의 실시간 위치(part: state 또는 route)를 계속 듣고, 받은 양(바이트)을 got에 더합니다.

    Realtime Database 요금은 '받은 양'으로 매겨서, 100명이 서로의 위치를 들으면 얼마나 받는지가 곧 요금입니다.
    Accept: text/event-stream → 서버가 연결을 끊지 않고 바뀔 때마다 바뀐 부분을 흘려보냅니다(앱의 onValue와 비슷).
    """
    parts = urllib.parse.urlsplit(rtdb_url(f"crewLive/{run_id}/{part}", person["token"]))
    if parts.scheme == "https":
        conn = http.client.HTTPSConnection(parts.netloc, timeout=None, context=ssl_context())
    else:
        conn = http.client.HTTPConnection(parts.netloc, timeout=None)
    person["ears"].append(conn)  # 끝낼 때 밖에서 연결을 끊어 주려고 적어 둡니다.
    try:
        conn.request("GET", parts.path + "?" + parts.query, headers={"Accept": "text/event-stream"})
        response = conn.getresponse()
        if response.status != 200:
            got["실패"] += 1
            return
        while not stop.is_set():
            chunk = response.read1(65536)
            if not chunk:
                break
            got["바이트"] += len(chunk)
    except (http.client.HTTPException, OSError):
        pass  # 끝낼 때 연결을 끊으면 여기로 옵니다.


def step_load(count="20", seconds="120"):
    """python3 tool/crew_sim.py load [인원=20] [달리는 초=120] [--real]"""
    count, seconds = int(count), int(seconds)
    if count < 2 or count > 100:
        sys.exit("인원은 2~100명이에요(한 모집은 100명까지)")
    if not os.path.exists(ACCOUNTS_FILE):
        sys.exit(f"더미 계정 목록이 없어요: {ACCOUNTS_FILE}\n먼저 node tool/loadtest_accounts.js make {count}"
                 + (" --real" if REAL else ""))
    saved = json.load(open(ACCOUNTS_FILE, encoding="utf-8"))
    if len(saved["accounts"]) < count:
        sys.exit(f"더미가 {len(saved['accounts'])}명뿐이에요. node tool/loadtest_accounts.js make {count} 로 더 만드세요")
    people = [dict(a, line=Line(), token=None, ears=[]) for a in saved["accounts"][:count]]
    print(f"{'진짜 서버(' + PROJECT + ')' if REAL else '연습 서버'} · 더미 {count}명 · 달리기 {seconds}초")

    # ── 0. 로그인(10명씩, 실험 대상 아님) ──
    # 앱 열쇠가 두 개라, 첫 더미로 되는 열쇠를 먼저 고릅니다.
    key = None
    for candidate in API_KEYS:
        status, text, _ = people[0]["line"].send(
            "POST", f"{AUTH}/accounts:signInWithPassword?key={candidate}",
            {"email": people[0]["email"], "password": saved["password"], "returnSecureToken": True})
        if status == 200:
            key = candidate
            break
        print(f"  앱 열쇠 하나는 로그인에 못 써요: {reason_of(status, text)}")
    if key is None:
        sys.exit("로그인하지 못했어요. 위 이유를 확인하세요")

    def login(person):
        answer = person["line"].send(
            "POST", f"{AUTH}/accounts:signInWithPassword?key={key}",
            {"email": person["email"], "password": saved["password"], "returnSecureToken": True})
        if answer[0] == 200:
            person["token"] = json.loads(answer[1])["idToken"]
        return answer

    answers = []
    for start in range(0, count, LOGIN_WAVE):
        with ThreadPoolExecutor(LOGIN_WAVE) as pool:
            answers += list(pool.map(login, people[start:start + LOGIN_WAVE]))
    report("로그인(10명씩)", answers)
    people = [p for p in people if p["token"]]
    host, others = people[0], people[1:]

    # ── 1. 첫 더미가 크루 만들기(앱의 createCrew와 같은 문서 2개) → 초대 코드 받기 ──
    crew_id = secrets.token_hex(10)
    crew = write(f"crews/{crew_id}", {
        "name": f"부하 실험 {time.strftime('%m%d %H%M')}", "owner": host["uid"], "members": [host["uid"]],
        "info": {"intro": "", "place": "", "days": [], "public": False, "approval": False},
    }, server_time="createdAt")
    member = write(f"crews/{crew_id}/members/{host['uid']}", {"muted": False})
    member["updateTransforms"] = [{"fieldPath": f, "setToServerValue": "REQUEST_TIME"}
                                  for f in ("joinedAt", "lastReadAt")]
    commit(host["token"], [crew, member])
    code = call("crewCode", host["token"], {"action": "issue", "crewId": crew_id})["code"]
    print(f"크루를 만들었어요 · 번호 {crew_id} · 초대 코드 {code} (앱에서 이 코드로 들어오면 화면으로 볼 수 있어요)")

    # ── 2. 나머지가 동시에 크루에 들어오기 ──
    oks = together("크루에 동시에 들어오기", others,
                   lambda p: fn_call(p, "crewCode", {"action": "join", "code": code}),
                   warm=FUNCTIONS)
    others = [p for p, ok in zip(others, oks) if ok]  # 못 들어온 사람은 다음 장면에서 빠집니다.

    # ── 3. 첫 더미가 모집 열기. 21명부터는 큰 모집(조 나누기) ──
    total = len(others) + 1
    groups = max(2, -(-total // GROUP_SIZE)) if total > GROUP_SIZE else 0  # -(-a // b): 올림 나눗셈
    create = {"crewId": crew_id, "action": "create", "title": "부하 실험", "client": APP_VERSION}
    if groups:
        create["groups"] = [f"{n}조" for n in range(1, groups + 1)]
    status, text, sec = fn_call(host, "crewRun", create)
    report("모집 열기(1명)", [(status, text, sec)])
    if status != 200:
        sys.exit("모집을 열지 못해 멈춥니다")
    run_id = json.loads(text)["result"]["runId"]
    base = {"crewId": crew_id, "runId": run_id, "client": APP_VERSION}

    # ── 4. 동시에 모집 참여 ──
    oks = together("모집에 동시에 참여", others, lambda p: fn_call(p, "crewRun", dict(base, action="join")))
    runners = [host] + [p for p, ok in zip(others, oks) if ok]

    # ── 5. (큰 모집) 동시에 조 고르기. 번호 순서대로 돌아가며 고르게 나눕니다 ──
    if groups:
        for i, p in enumerate(runners):
            p["group"] = i % groups
        together("동시에 조 고르기", runners,
                 lambda p: fn_call(p, "crewRun", dict(base, action="group", group=p["group"])))

    # ── 6. 팀장이 출발 ──
    status, text, sec = fn_call(host, "crewRun", dict(base, action="start"))
    report("출발(1명)", [(status, text, sec)])
    if status != 200:
        sys.exit("출발하지 못해 멈춥니다")

    # ── 7. 달리기: 모두가 5초마다 같은 순간에 위치를 올리고, 서로의 위치를 계속 듣기 ──
    stop = threading.Event()
    got = Counter()  # 들은 양(바이트)과 듣기 실패 수
    for p in runners:
        for part in ("state", "route"):  # 앱도 이 두 곳을 따로 듣습니다(crew_backend.dart).
            threading.Thread(target=listen, args=(p, run_id, part, stop, got), daemon=True).start()
    for i, p in enumerate(runners):
        p["pace"] = 270 + (i % 10) * 30  # 1km에 걸리는 초(4분30초~9분)
        p["sent"] = 0
    sends = []  # 위치 올리기 답들
    began = time.time()
    tick = 0
    with ThreadPoolExecutor(len(runners)) as pool:
        list(pool.map(lambda p: p["line"].warm(RTDB), runners))
        while True:
            elapsed = min(time.time() - began, seconds)

            def push(p, elapsed=elapsed):
                meters = elapsed / p["pace"] * 1000
                here = point_at(DEFAULT_START, meters)
                points = int(meters // ROUTE_STEP_M) + 1  # 지금까지 길에 찍혀야 할 점 수(15m마다 하나)
                body = {f"state/{p['uid']}": {
                    "km": round(meters / 1000, 2), "sec": int(elapsed), "paused": False,
                    "lat": r5(here[0]), "lng": r5(here[1]), "at": {".sv": "timestamp"},
                }}
                for j in range(p["sent"], points):
                    body[f"route/{p['uid']}/{j}"] = point_text(point_at(DEFAULT_START, j * ROUTE_STEP_M))
                answer = p["line"].send("PATCH", rtdb_url(f"crewLive/{run_id}", p["token"]), body)
                if answer[0] == 200:
                    p["sent"] = points
                return answer

            round_answers = list(pool.map(push, runners))
            sends += round_answers
            failed = sum(1 for a in round_answers if a[0] != 200)
            tick += 1
            print(f"  {int(elapsed)}초 · 위치 올리기 {len(runners) - failed}/{len(runners)}"
                  f" · 가장 느림 {max(a[2] for a in round_answers):.2f}초 · 들은 양 {got['바이트'] / 1e6:.2f}MB")
            if elapsed >= seconds:
                break
            time.sleep(max(0.0, began + tick * TICK_S - time.time()))  # 다음 5초 눈금까지 쉼
    report(f"달리는 동안 위치 올리기({tick}번 × {len(runners)}명)", sends)

    # ── 8. 모두가 동시에 끝내기 ──
    def finish(p):
        km = round(seconds / p["pace"], 2)
        return fn_call(p, "crewRun", dict(base, action="finish", result={
            "recordId": "", "distanceKm": km, "movingSeconds": seconds, "kcal": int(km * 65)}))

    together("동시에 끝내기", runners, finish)

    # 듣기를 멈춥니다. 읽는 중인 연결은 밖에서 끊어 줘야 깨어납니다.
    stop.set()
    for p in runners:
        for conn in p["ears"]:
            try:
                conn.sock.shutdown(socket.SHUT_RDWR)
            except (AttributeError, OSError):
                pass

    # ── 9. 서버에 남은 결과 확인 ──
    time.sleep(3)  # 마지막 사람이 끝낸 뒤 서버가 팀 기록을 정리할 시간
    run = read_doc(f"crews/{crew_id}/runs/{run_id}", host["token"]) or {}
    print(f"\n모집 상태: {run.get('status')} · 명단 {len(run.get('members') or [])}명"
          f" · 정리된 기록 {len(run.get('results') or {})}개 (끝낸 사람이 모두 정리됐으면 'ended'와 {len(runners)}개)")
    mb = got["바이트"] / 1e6
    print(f"위치 듣기: {len(runners)}명이 {seconds}초 동안 받은 양 {mb:.2f}MB"
          f" → 1시간이면 약 {mb * 3600 / max(seconds, 1):.0f}MB (듣기 실패 {got['실패']}번)")
    print(f"도구가 연결을 다시 연 횟수: {RECONNECTS}번")
    print("\n━━ 정리 ━━")
    for line, reasons in SUMMARY:
        print("  " + line)
        for reason, n in reasons.most_common():
            print(f"      실패 {n}번: {reason}")
    print(f"\n더미를 지우려면: node tool/loadtest_accounts.js delete --yes{' --real' if REAL else ''}")


# ─────────────────────────────────────────────
# 큰 부하 실험: 크루 여러 개 × 모집 여러 개가 한꺼번에 (500 → 1,000 → 2,000 → 4,000명)
# ─────────────────────────────────────────────
# python3 tool/crew_sim.py big <결과 폴더> [인원들=500,1000,2000,4000] [달리는 초=120] [--real]
#
# 단계마다:
#   - 더미를 200명씩 크루 하나로(크루 최대 인원), 크루 안에서 100명씩 모집 하나로(큰 모집 최대 인원, 조 5개 × 20명) 묶습니다.
#   - 모든 크루가 '같은 순간에' 크루 참여 → 모집 열기 → 모집 참여 → 조 고르기 → 출발 → 5초마다 위치 올리기 → 끝내기를 합니다.
#   - 실패해도 다시 보내지 않고, 장면마다 성공 수·실패 이유·답 시간을 셉니다.
#   - 끝나면 더미가 만든 크루를 지우고(계정은 그대로) 다음 단계로 갑니다.
#
# 왜 크루마다 프로그램을 따로 띄우나: 파이썬은 한 프로그램 안에서는 사실상 코어 하나만 씁니다.
# 4,000명의 요청을 한 프로그램이 다 만들면 '서버가 느린 것'이 아니라 '도구가 느린 것'이 섞입니다.
# 그래서 크루(200명)마다 프로그램 하나씩 띄우고(multiprocessing), 장면마다 모두가 문 앞(Barrier)에 모였다가 한꺼번에 시작합니다.
# 도구가 늦게 보낸 시간(lag)도 따로 적어서, 느려진 게 서버인지 맥인지 나눠 볼 수 있게 합니다.
import gzip  # noqa: E402
import base64  # noqa: E402
import random  # noqa: E402
import subprocess  # noqa: E402
import multiprocessing as mp  # noqa: E402
from datetime import datetime, timedelta, timezone  # noqa: E402

CREW_SIZE = 200   # 크루 최대 인원(functions/crew_code.js의 MAX_MEMBERS)
RUN_SIZE = 100    # 큰 모집 최대 인원(조 5개 × 20명)
TOKENS_FILE = os.path.expanduser(f"~/.config/jump-loadtest/tokens.{'real' if REAL else 'emu'}.json")
TOKEN_AGE_S = 45 * 60  # 로그인 표는 1시간 쓸 수 있어서, 45분 넘은 표는 새로 받습니다.
# 채팅은 크루에 들어온 직후에만 보냅니다. 러닝 화면에는 채팅이 없어서 달리는 동안에는 보낼 수 없습니다
# (2026-12-11 사용자 지적, 12-10 실험의 '출발 직후·달리는 동안 채팅'은 앱에서 일어날 수 없는 장면이었음).
SCENES = ["크루 만들기", "초대 코드 만들기", "크루에 동시에 들어오기", "크루에 들어온 직후 동시에 채팅", "모집 열기",
          "모집에 동시에 참여", "동시에 조 고르기", "출발", "달리는 동안 위치 올리기", "동시에 끝내기"]
PHONE_WAIT_S = 600  # 폰이 크루·모집에 들어올 때까지 기다리는 최대 시간(초)


def saved_accounts():
    if not os.path.exists(ACCOUNTS_FILE):
        sys.exit(f"더미 계정 목록이 없어요: {ACCOUNTS_FILE}")
    return json.load(open(ACCOUNTS_FILE, encoding="utf-8"))


def login_all(accounts, password, keep=True):
    """accounts 모두의 로그인 표를 준비합니다. 45분이 안 된 표는 다시 쓰고(파일에 보관), 나머지만 20명씩 로그인합니다.
    로그인은 실험 대상이 아니라서 '너무 많이 시도함'으로 거절되면 쉬었다가 다시 합니다(그 횟수는 세어 둡니다).
    keep=False: 파일을 읽지도 쓰지도 않습니다(평소 사용자 프로그램이 큰 실험과 같은 파일을 덮어쓰지 않게)."""
    cache = json.load(open(TOKENS_FILE)) if keep and os.path.exists(TOKENS_FILE) else {}
    now = time.time()
    todo = [a for a in accounts if now - cache.get(a["uid"], {}).get("at", 0) > TOKEN_AGE_S]
    throttled = Counter()
    lock = threading.Lock()

    def one(a):
        for attempt in range(12):
            for key in API_KEYS:
                try:
                    answer = post(f"{AUTH}/accounts:signInWithPassword?key={key}",
                                  {"email": a["email"], "password": password, "returnSecureToken": True})
                    with lock:
                        cache[a["uid"]] = {"token": answer["idToken"], "at": time.time()}
                    return
                except RuntimeError as e:
                    text = str(e)
                    if "API key" in text or "API_KEY" in text:
                        continue  # 이 앱 열쇠로는 안 됨: 다음 열쇠
                    with lock:
                        throttled[text[:90]] += 1
                    break
            time.sleep(min(60, 5 * 2 ** attempt))
        raise RuntimeError(f"{a['nick']} 로그인 못 함")

    if todo:
        print(f"  로그인 {len(todo)}명(표가 있는 {len(accounts) - len(todo)}명은 다시 씀)...", flush=True)
        began = time.time()
        with ThreadPoolExecutor(20) as pool:
            list(pool.map(one, todo))
        if not keep:
            return {a["uid"]: cache[a["uid"]]["token"] for a in accounts}
        os.makedirs(os.path.dirname(TOKENS_FILE), exist_ok=True)
        with open(os.open(TOKENS_FILE, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w") as f:
            json.dump(cache, f)
        print(f"  로그인 끝({time.time() - began:.0f}초) · 거절되어 다시 한 것: {dict(throttled) or '없음'}", flush=True)
    return {a["uid"]: cache[a["uid"]]["token"] for a in accounts}


def listen_many(urls, deadline, got):
    """여러 곳의 실시간 위치를 deadline(시각)까지 동시에 듣고, 받은 양을 got에 더합니다.

    앱은 큰 모집에서 자기 조 사람(최대 20명)의 위치(state/{uid})와 길(route/{uid})을 한 사람씩 따로 듣습니다
    (lib/friends/data/crew_store.dart의 watchLive, crew_backend.dart의 _watchSomeLive). 앱은 연결 하나 안에서
    이걸 다 하지만, 이 도구는 듣는 곳마다 연결을 하나씩 엽니다(한 사람당 최대 40개). 연결마다 일꾼(스레드)을 두면
    수천 개가 되어 맥이 버티지 못하므로, asyncio(파이썬 기본 기능)로 일꾼 하나가 연결 수천 개를 함께 지켜봅니다.
    """
    import asyncio

    async def ear(url, gate):
        parts = urllib.parse.urlsplit(url)
        https = parts.scheme == "https"
        writer = None
        try:
            async with gate:  # 연결을 한꺼번에 수천 개 열지 않고 200개씩 엽니다(여는 것은 실험 대상이 아님).
                reader, writer = await asyncio.wait_for(asyncio.open_connection(
                    parts.hostname, parts.port or (443 if https else 80),
                    ssl=ssl_context() if https else None, server_hostname=parts.hostname if https else None), 60)
                writer.write(f"GET {parts.path}?{parts.query} HTTP/1.1\r\nHost: {parts.netloc}\r\n"
                             "Accept: text/event-stream\r\n\r\n".encode())
                await writer.drain()
                first = await asyncio.wait_for(reader.readline(), 60)
            if b" 200 " not in first:
                got["실패"] += 1
                return
            got["연결"] += 1
            got["바이트"] += len(first)
            while True:
                left = deadline - time.time()
                if left <= 0:
                    break
                try:
                    chunk = await asyncio.wait_for(reader.read(65536), left)
                except asyncio.TimeoutError:
                    break
                if not chunk:
                    got["끊김"] += 1
                    break
                got["바이트"] += len(chunk)
        except (OSError, asyncio.TimeoutError):
            got["실패"] += 1
        finally:
            if writer:
                writer.close()

    async def main():
        gate = asyncio.Semaphore(200)
        await asyncio.gather(*(ear(u, gate) for u in urls))

    asyncio.run(main())


def runs_of(members, first=RUN_SIZE):
    """크루 멤버를 들어온 순서대로 100명씩 나눠 모집 하나씩. 각 묶음의 첫 사람이 모집을 엽니다.
    first: 첫 모집의 더미 수(폰 자리를 비울 때 99)."""
    out = [members[:first]]
    out += [members[i:i + RUN_SIZE] for i in range(first, len(members), RUN_SIZE)]
    return [r for r in out if r]


def chat_write(crew_id, uid, text):
    """채팅 한 마디(앱의 sendMessage와 같음): 메시지 문서 + 크루 문서의 마지막 메시지(채팅 목록 미리보기)를 한 번에."""
    message = write(f"crews/{crew_id}/messages/{secrets.token_hex(10)}",
                    {"uid": uid, "kind": "text", "text": text}, server_time="createdAt")
    last = write(f"crews/{crew_id}", {"lastMessage": {"uid": uid, "text": text}}, server_time="lastMessage.at")
    last["updateMask"] = {"fieldPaths": ["lastMessage"]}
    return {"writes": [message, last]}


def crew_worker(idx, people, seconds, listen_on, barrier, out_path, phone=False):
    """크루 하나(최대 200명)를 맡는 프로그램. 장면마다 barrier에서 다른 크루들과 모였다가 한꺼번에 시작합니다.
    결과는 out_path에 한 줄에 하나씩(JSON) 적습니다. 실패한 사람은 다음 장면에서 빠집니다."""
    out = open(out_path, "w", encoding="utf-8")
    write_lock = threading.Lock()

    def note(**d):
        with write_lock:
            out.write(json.dumps(d, ensure_ascii=False) + "\n")

    def answered(scene, answer, lag=0.0):
        status, text, sec = answer
        note(k="a", s=scene, st=status, r="" if status == 200 else reason_of(status, text), t=round(sec, 3),
             lag=round(lag, 3))
        return status == 200

    def fire(scene, group, job):
        """group 모두가 같은 순간에 job(사람)을 합니다. 성공한 사람 목록을 돌려줍니다."""
        if not group:
            return []
        gate = threading.Barrier(len(group))
        a = time.time()

        def one(person):
            gate.wait()
            return answered(scene, job(person))

        with ThreadPoolExecutor(len(group)) as pool:
            oks = list(pool.map(one, group))
        note(k="m", s=scene, a=a, b=time.time())
        return [p for p, ok in zip(group, oks) if ok]

    for p in people:
        p["line"], p["ears"] = Line(), []
    host = people[0]
    state = {"crew": None, "code": None, "members": [], "runs": []}  # runs: [{"id", "host", "people", "groups"}]

    def s_create():
        crew_id = secrets.token_hex(10)
        crew = write(f"crews/{crew_id}", {
            "name": f"부하 {len(people)}명 {idx + 1}", "owner": host["uid"], "members": [host["uid"]],
            "info": {"intro": "", "place": "", "days": [], "public": False, "approval": False},
        }, server_time="createdAt")
        member = write(f"crews/{crew_id}/members/{host['uid']}", {"muted": False})
        member["updateTransforms"] = [{"fieldPath": f, "setToServerValue": "REQUEST_TIME"}
                                      for f in ("joinedAt", "lastReadAt")]
        a = time.time()
        ok = answered("크루 만들기", host["line"].send(
            "POST", f"{FIRESTORE}:commit", {"writes": [crew, member]}, host["token"]))
        note(k="m", s="크루 만들기", a=a, b=time.time())
        if not ok:
            raise RuntimeError("크루를 못 만듦")
        state["crew"] = crew_id

    def s_code():
        a = time.time()
        answer = fn_call(host, "crewCode", {"action": "issue", "crewId": state["crew"]})
        note(k="m", s="초대 코드 만들기", a=a, b=time.time())
        if not answered("초대 코드 만들기", answer):
            raise RuntimeError("초대 코드를 못 만듦")
        state["code"] = json.loads(answer[1])["result"]["code"]
        if phone:
            print(f"\n  ★ 폰으로 들어올 크루 코드: {state['code']}  (크루 탭 → 코드로 참여)\n", flush=True)

    def s_join_crew():
        joined = fire("크루에 동시에 들어오기", people[1:],
                      lambda p: fn_call(p, "crewCode", {"action": "join", "code": state["code"]}))
        state["members"] = [host] + joined
        if phone:  # 폰이 크루에 들어올 때까지 기다립니다(그동안 다른 크루들도 다음 장면 문 앞에서 기다림).
            dummies = {p["uid"] for p in people}
            began = time.time()
            while time.time() - began < PHONE_WAIT_S:
                crew = read_doc(f"crews/{state['crew']}", host["token"]) or {}
                others = [m for m in crew.get("members") or [] if m not in dummies]
                if others:
                    state["phone"] = others[0]
                    print(f"  ★ 폰이 크루에 들어왔어요({time.time() - began:.0f}초). 채팅방의 모집 카드를 눌러 참여하고 조를 골라 주세요",
                          flush=True)
                    break
                time.sleep(3)
            else:
                print("  ★ 폰이 10분 안에 안 들어와서 폰 없이 갑니다", flush=True)
        for chunk in runs_of(state["members"], first=RUN_SIZE - 1 if phone else RUN_SIZE):
            groups = max(2, -(-len(chunk) // GROUP_SIZE)) if len(chunk) > GROUP_SIZE else 0
            state["runs"].append({"id": None, "host": chunk[0], "people": chunk, "groups": groups})

    def s_open():
        def job(p):
            run = next(r for r in state["runs"] if r["host"] is p)
            data = {"crewId": state["crew"], "action": "create", "title": "부하 실험", "client": APP_VERSION}
            if run["groups"]:
                data["groups"] = [f"{n}조" for n in range(1, run["groups"] + 1)]
            answer = fn_call(p, "crewRun", data)
            if answer[0] == 200:
                run["id"] = json.loads(answer[1])["result"]["runId"]
            return answer

        fire("모집 열기", [r["host"] for r in state["runs"]], job)
        state["runs"] = [r for r in state["runs"] if r["id"]]

    def base(run):
        return {"crewId": state["crew"], "runId": run["id"], "client": APP_VERSION}

    def s_join_run():
        for run in state["runs"]:
            for p in run["people"]:
                p["run"] = run
        joiners = [p for r in state["runs"] for p in r["people"][1:]]
        joined = fire("모집에 동시에 참여", joiners, lambda p: fn_call(p, "crewRun", dict(base(p["run"]), action="join")))
        for run in state["runs"]:
            run["people"] = [run["host"]] + [p for p in run["people"][1:] if p in joined]

    def s_group():
        everyone = []
        for run in state["runs"]:
            if run["groups"]:
                for i, p in enumerate(run["people"]):
                    p["group"] = i % run["groups"]
                everyone += run["people"]
        fire("동시에 조 고르기", everyone,
             lambda p: fn_call(p, "crewRun", dict(base(p["run"]), action="group", group=p["group"])))

    def s_start():
        if phone and state.get("phone") and state["runs"]:
            # 폰이 첫 모집 대기실에 들어오고 조를 고를 때까지 기다립니다(서버의 사람별 대기실 문서로 확인).
            run, began, seen = state["runs"][0], time.time(), None
            path = f"crews/{state['crew']}/runs/{run['id']}/members/{state['phone']}"
            while time.time() - began < PHONE_WAIT_S:
                mine = read_doc(path, host["token"])
                if mine and seen is None:
                    seen = time.time()
                    print("  ★ 폰이 모집에 들어왔어요. 조를 고를 시간 30초 뒤 출발해요", flush=True)
                if seen and (mine or {}).get("group") is not None or seen and time.time() - seen > 30:
                    break
                time.sleep(2)
            else:
                print("  ★ 폰이 모집에 안 들어와서 폰 없이 출발해요", flush=True)
        started = fire("출발", [r["host"] for r in state["runs"]],
                       lambda p: fn_call(p, "crewRun", dict(base(p["run"]), action="start")))
        state["runs"] = [r for r in state["runs"] if r["host"] in started]

    def s_chat_burst():
        # 크루에 들어온 사람 모두가 같은 순간에 한 마디씩(예: "반가워요"). 메시지마다 크루 문서 하나(마지막 메시지)도 고칩니다.
        fire("크루에 들어온 직후 동시에 채팅", state["members"], lambda p: p["line"].send(
            "POST", f"{FIRESTORE}:commit", chat_write(state["crew"], p["uid"], "반가워요 👋"), p["token"]))

    def s_run():
        runners = [p for r in state["runs"] for p in r["people"]]
        stop, got = threading.Event(), Counter()
        ear_thread, listeners = None, 0
        if listen_on:
            # 이 크루의 모집 2개(약 200명)만 앱처럼 듣습니다: 큰 모집은 자기 조 사람만 한 사람씩, 보통 모집은 모집 전체.
            # 조는 출발할 때 서버가 확정하므로(고르지 못한 사람은 서버가 채워 넣음) 모집 문서의 groupOf를 읽어 씁니다.
            urls = []
            for r in state["runs"]:
                run_doc = read_doc(f"crews/{state['crew']}/runs/{r['id']}", host["token"]) or {}
                group_of = run_doc.get("groupOf") or {}
                for p in r["people"]:
                    listeners += 1
                    if r["groups"]:
                        mine = group_of.get(p["uid"])
                        mates = [q["uid"] for q in r["people"] if group_of.get(q["uid"]) == mine] if mine is not None \
                            else [p["uid"]]
                        for uid in mates:
                            for part in ("state", "route"):
                                urls.append(rtdb_url(f"crewLive/{r['id']}/{part}/{uid}", p["token"]))
                    else:
                        for part in ("state", "route"):
                            urls.append(rtdb_url(f"crewLive/{r['id']}/{part}", p["token"]))
            ear_thread = threading.Thread(target=listen_many, args=(urls, time.time() + seconds + 5, got), daemon=True)
            ear_thread.start()
            print(f"    크루1: {listeners}명이 앱처럼 위치 듣기 · 연결 {len(urls)}개", flush=True)
        for i, p in enumerate(runners):
            p["pace"], p["sent"] = 270 + (i % 10) * 30, 0
        began = time.time()
        a = began
        tick = 0
        with ThreadPoolExecutor(max(1, len(runners))) as pool:
            while True:
                due = began + tick * TICK_S  # 이번에 보내야 하는 시각
                elapsed = min(due - began, seconds)

                def push(p, elapsed=elapsed, due=due):
                    lag = time.time() - due  # 도구가 늦게 보낸 시간
                    meters = elapsed / p["pace"] * 1000
                    here = point_at(DEFAULT_START, meters)
                    points = int(meters // ROUTE_STEP_M) + 1
                    body = {f"state/{p['uid']}": {
                        "km": round(meters / 1000, 2), "sec": int(elapsed), "paused": False,
                        "lat": r5(here[0]), "lng": r5(here[1]), "at": {".sv": "timestamp"},
                    }}
                    for j in range(p["sent"], points):
                        body[f"route/{p['uid']}/{j}"] = point_text(point_at(DEFAULT_START, j * ROUTE_STEP_M))
                    answer = p["line"].send("PATCH", rtdb_url(f"crewLive/{p['run']['id']}", p["token"]), body)
                    if answer[0] == 200:
                        p["sent"] = points
                    return answered("달리는 동안 위치 올리기", answer, lag)

                oks = list(pool.map(push, runners))
                if idx == 0:
                    print(f"    {int(elapsed)}초 · 크루1 위치 올리기 {sum(oks)}/{len(runners)}"
                          + (f" · 들은 양 {got['바이트'] / 1e6:.1f}MB" if listen_on else ""), flush=True)
                tick += 1
                if elapsed >= seconds:
                    break
                time.sleep(max(0.0, began + tick * TICK_S - time.time()))
        note(k="m", s="달리는 동안 위치 올리기", a=a, b=time.time())
        stop.set()
        if ear_thread:
            ear_thread.join(timeout=60)
            note(k="l", people=listeners, bytes=got["바이트"], fail=got["실패"], cut=got["끊김"], conns=got["연결"],
                 sec=seconds)

    def s_finish():
        runners = [p for r in state["runs"] for p in r["people"]]

        def job(p):
            km = round(seconds / p["pace"], 2)
            return fn_call(p, "crewRun", dict(base(p["run"]), action="finish", result={
                "recordId": "", "distanceKm": km, "movingSeconds": seconds, "kcal": int(km * 65)}))

        fire("동시에 끝내기", runners, job)

    def s_verify():
        time.sleep(5)  # 마지막 사람이 끝낸 뒤 서버가 팀 기록을 정리할 시간
        for r in state["runs"]:
            run = read_doc(f"crews/{state['crew']}/runs/{r['id']}", host["token"]) or {}
            note(k="v", run=r["id"], status=run.get("status"), members=len(run.get("members") or []),
                 results=len(run.get("results") or {}), expected=len(r["people"]))

    dead = False
    for scene in (s_create, s_code, s_join_crew, s_chat_burst, s_open, s_join_run, s_group, s_start, s_run, s_finish,
                  s_verify):
        try:
            barrier.wait(timeout=3600)
        except threading.BrokenBarrierError:
            note(k="e", msg=f"다른 크루 프로그램이 멈춰 {scene.__name__}에서 멈춤")
            break
        if dead:
            continue  # 앞 장면에서 실패한 크루는 아무것도 안 하고 다른 크루들과 박자만 맞춥니다.
        try:
            scene()
        except Exception as e:  # noqa: BLE001  실패도 결과라서 적고 계속 갑니다.
            note(k="e", msg=f"{scene.__name__}: {e}")
            dead = True
    out.close()


def pct(values, q):
    """values 중 q(0~1) 위치의 값. 0.5면 가운데, 0.95면 100명 중 95번째."""
    v = sorted(values)
    return v[min(len(v) - 1, int(q * len(v)))] if v else 0.0


def summarize(stage, paths):
    """크루 프로그램들이 적은 결과를 장면별로 모아 찍고, 사전으로 돌려줍니다."""
    rows = {s: [] for s in SCENES}
    marks, verify, listens, errors = {}, [], [], []
    for path in paths:
        if not os.path.exists(path):
            continue
        for line in open(path, encoding="utf-8"):
            d = json.loads(line)
            if d["k"] == "a":
                rows[d["s"]].append(d)
            elif d["k"] == "m":
                a, b = marks.get(d["s"], (d["a"], d["b"]))
                marks[d["s"]] = (min(a, d["a"]), max(b, d["b"]))
            elif d["k"] == "v":
                verify.append(d)
            elif d["k"] == "l":
                listens.append(d)
            else:
                errors.append(d["msg"])
    result = {"stage": stage, "scenes": {}, "errors": errors}
    print(f"\n━━ {stage}명 결과 ━━", flush=True)
    for scene in SCENES:
        r = rows[scene]
        if not r:
            continue
        ok = sum(1 for d in r if d["st"] == 200)
        secs = [d["t"] for d in r]
        lags = [d["lag"] for d in r]
        reasons = Counter(d["r"] for d in r if d["st"] != 200).most_common(6)
        a, b = marks.get(scene, (0, 0))
        info = {"ok": ok, "total": len(r), "p50": pct(secs, .5), "p95": pct(secs, .95), "max": max(secs),
                "lag_p50": pct(lags, .5), "lag_max": max(lags), "wall": round(b - a, 1), "reasons": reasons}
        result["scenes"][scene] = info
        extra = f" · 도구 늦음 가운데 {info['lag_p50']:.2f}초·최대 {info['lag_max']:.2f}초" if scene.startswith("달리는") else ""
        print(f"  {scene}: 성공 {ok}/{len(r)} · 답 가운데 {info['p50']:.2f}초 · 95% {info['p95']:.2f}초"
              f" · 가장 느림 {info['max']:.2f}초 · 장면 전체 {info['wall']}초{extra}", flush=True)
        for reason, n in reasons:
            print(f"      실패 {n}번: {reason}", flush=True)
    ended = sum(1 for v in verify if v["status"] == "ended")
    full = sum(1 for v in verify if v["results"] == v["expected"])
    print(f"  모집 {len(verify)}개 중 '끝남' {ended}개 · 기록이 모두 정리된 모집 {full}개", flush=True)
    for v in verify:
        if v["status"] != "ended" or v["results"] != v["expected"]:
            print(f"      모집 {v['run']}: 상태 {v['status']} · 기록 {v['results']}/{v['expected']}", flush=True)
    for l in listens:
        mb = l["bytes"] / 1e6
        per_person_hour = mb / max(l["people"], 1) * 3600 / max(l["sec"], 1)
        print(f"  위치 듣기(크루1, {l['people']}명, 앱처럼 자기 조만): {l['sec']}초에 {mb:.1f}MB 받음 → 한 사람이 1시간"
              f" 달리면 약 {per_person_hour:.1f}MB · 연결 {l.get('conns', '?')}개 · 연결 실패 {l['fail']}번"
              f" · 도중 끊김 {l.get('cut', 0)}번", flush=True)
        result["listen"] = dict(l, mb_per_person_hour=round(per_person_hour, 1))
    for e in errors:
        print(f"  ⚠ {e}", flush=True)
    result["verify"] = {"runs": len(verify), "ended": ended, "full": full}
    result["window"] = [min((m[0] for m in marks.values()), default=0), max((m[1] for m in marks.values()), default=0)]
    return result


def clean_crews():
    """더미가 만든 크루를 지웁니다(계정은 그대로). tool/loadtest_accounts.js clean."""
    began = time.time()
    cmd = ["node", os.path.join(os.path.dirname(__file__), "loadtest_accounts.js"), "clean"] + (["--real"] if REAL else [])
    done = subprocess.run(cmd, capture_output=True, text=True)
    last = [l for l in done.stdout.splitlines() if l.strip()][-1:] or [done.stderr.strip()[-200:]]
    print(f"  크루 정리({time.time() - began:.0f}초): {last[0]}", flush=True)


def step_big(folder, sizes="500,1000,2000,4000", seconds="120"):
    """python3 tool/crew_sim.py big <결과 폴더> [인원들] [달리는 초] [--real]"""
    os.makedirs(folder, exist_ok=True)
    saved = saved_accounts()
    pool = saved["accounts"][:-30] if len(saved["accounts"]) > 30 else saved["accounts"]  # 맨 뒤 30명은 평소 사용자
    sizes, seconds = [int(x) for x in sizes.split(",")], int(seconds)
    ctx = mp.get_context("spawn")
    results = []
    for size in sizes:
        if size > len(pool):
            print(f"더미가 {len(pool)}명뿐이라 {size}명 단계는 건너뜁니다", flush=True)
            continue
        print(f"\n■ {size}명 단계 시작 {time.strftime('%H:%M:%S')}", flush=True)
        accounts = pool[:size]
        tokens = login_all(accounts, saved["password"])
        people = [{"uid": a["uid"], "nick": a["nick"], "token": tokens[a["uid"]]} for a in accounts]
        first = CREW_SIZE - 1 if PHONE else CREW_SIZE  # 폰 자리를 비우면 크루1은 더미 199명
        crews = [people[:first]] + [people[i:i + CREW_SIZE] for i in range(first, len(people), CREW_SIZE)]
        crews = [c for c in crews if len(c) >= 2]  # 혼자 남은 크루는 달릴 수 없어 뺍니다
        barrier = ctx.Barrier(len(crews))
        paths = [os.path.join(folder, f"{size}_{i:02d}.jsonl") for i in range(len(crews))]
        procs = [ctx.Process(target=crew_worker, args=(i, crew, seconds, i == 0, barrier, paths[i], PHONE and i == 0))
                 for i, crew in enumerate(crews)]
        print(f"  크루 {len(crews)}개 · 더미 {sum(len(c) for c in crews)}명 · 달리기 {seconds}초"
              + (" · 크루1·모집1에 폰 자리 하나" if PHONE else ""), flush=True)
        for proc in procs:
            proc.start()
        for proc in procs:
            proc.join()
        result = summarize(size, paths)
        results.append(result)
        with open(os.path.join(folder, "stages.jsonl"), "a", encoding="utf-8") as f:
            f.write(json.dumps(result, ensure_ascii=False) + "\n")
        if PHONE:
            print("  폰이 아직 달리는 중일 수 있어 크루를 자동으로 지우지 않아요(폰을 끝낸 뒤 clean)", flush=True)
        else:
            clean_crews()
    print(f"\n끝 {time.strftime('%H:%M:%S')} · 결과 {folder}/stages.jsonl", flush=True)


# ─────────────────────────────────────────────
# 평소 사용자 30명: 다른 사람들이 몰리는 동안 평범하게 앱을 쓰는 사람들
# ─────────────────────────────────────────────
# python3 tool/crew_sim.py daily <결과 폴더> [최대 분=240] [--real]
# 목록 맨 뒤 30명(node tool/loadtest_accounts.js friends 30 으로 둘씩 친구)이 쉬지 않고 돌아가며:
#   - 기록 탭 열기: 지난번 뒤로 바뀐 러닝 기록 받아 오기(앱의 RecordSync가 하는 것과 같은 질문)
#   - 개인 러닝 저장: 기록 하나(압축한 경로 약 20KB)를 서버에 올리기
#   - 친구 목록 보기: 친구 목록 + 친구 공개 정보 읽기
#   - 친구와 함께 달리기(쌍마다 번갈아): 약속 보내기 → 수락 → 대기실 → 시작 → 30초 동안 5초마다 위치 주고받기 → 끝내기
# 모든 요청의 시각·성공·답 시간을 <결과 폴더>/daily.jsonl에 적습니다. <결과 폴더>/stop 파일이 생기면 멈춥니다.
# 큰 실험의 단계별 시간(stages.jsonl)과 맞춰 '몰리기 전'과 '몰리는 동안'을 비교하는 건 daily_report가 합니다.
def iso(dt):
    """Firestore가 알아듣는 시각 글자(세계 표준시)."""
    return dt.astimezone(timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%fZ")


def fp(key):
    """문서 안 칸 이름(uid)을 주소에 쓸 수 있게. 숫자로 시작하면 `로 감쌉니다."""
    return key if re.match(r"^[A-Za-z_][A-Za-z0-9_]*$", key) else f"`{key}`"


def route_payload():
    """30분 러닝 한 번 분량(1초마다 점 1,800개)의 기록 본문을 앱처럼 JSON → gzip으로 압축합니다."""
    lat, lng, points = 37.5275, 126.9340, []
    for t in range(1800):
        lat += random.uniform(-1, 1) * 2e-5
        lng += random.uniform(-1, 1) * 2e-5
        points.append([round(lat, 6), round(lng, 6), t])
    return base64.b64encode(gzip.compress(json.dumps({"route": points}).encode())).decode()


def png_photo():
    """96×96 PNG 한 장(앱의 공개 정보 사진과 같은 크기). 잡티를 섞어 실제 사진처럼 잘 압축되지 않게 합니다."""
    import struct
    import zlib

    base = [random.randrange(256) for _ in range(3)]
    raw = bytearray()
    for y in range(96):
        raw.append(0)  # 줄마다 붙는 '거르기 없음' 표시
        for x in range(96):
            for c in range(3):
                raw.append((base[c] + x * (c + 1) + y * (3 - c) + random.randrange(48)) & 255)

    def chunk(kind, data):
        body = kind + data
        return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body) & 0xFFFFFFFF)

    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", 96, 96, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(bytes(raw), 9)) + chunk(b"IEND", b""))


def step_daily(folder, minutes="240"):
    """python3 tool/crew_sim.py daily <결과 폴더> [최대 분] [--real]"""
    os.makedirs(folder, exist_ok=True)
    saved = saved_accounts()
    accounts = saved["accounts"][-30:]
    others = [a for a in saved["accounts"][:-30]]  # 신고·차단·사진 보기 대상(다른 더미만, 실제 계정은 건드리지 않음)
    log = open(os.path.join(folder, "daily.jsonl"), "a", encoding="utf-8")
    lock = threading.Lock()
    stop_file = os.path.join(folder, "stop")
    deadline = time.time() + int(minutes) * 60
    users = [{"uid": a["uid"], "nick": a["nick"], "line": Line(), "since": None, "at": 0} for a in accounts]
    payload = route_payload()
    print(f"평소 사용자 {len(users)}명 · 기록 본문 {len(base64.b64decode(payload)) / 1000:.0f}KB", flush=True)

    def refresh(u):
        if time.time() - u["at"] > TOKEN_AGE_S:
            account = next(a for a in accounts if a["uid"] == u["uid"])
            u["token"] = login_all([account], saved["password"], keep=False)[u["uid"]]
            u["at"] = time.time()

    def act(u, name, answer):
        status, text, sec = answer
        with lock:
            log.write(json.dumps({"t": time.time(), "who": u["nick"], "act": name, "st": status, "sec": round(sec, 3),
                                  "r": "" if status == 200 else reason_of(status, text)}, ensure_ascii=False) + "\n")
            log.flush()
        return status == 200

    def commit_as(u, writes):
        return u["line"].send("POST", f"{FIRESTORE}:commit", {"writes": writes}, u["token"])

    def record_tab(u):
        query = {"from": [{"collectionId": "records"}], "orderBy": [{"field": {"fieldPath": "updatedAt"}}]}
        if u["since"]:
            query["where"] = {"fieldFilter": {"field": {"fieldPath": "updatedAt"}, "op": "GREATER_THAN",
                                              "value": {"timestampValue": iso(u["since"])}}}
        began = datetime.now(timezone.utc)
        if act(u, "기록 탭 열기", u["line"].send("POST", f"{FIRESTORE}/users/{u['uid']}:runQuery",
                                             {"structuredQuery": query}, u["token"])):
            u["since"] = began - timedelta(seconds=60)  # 앱처럼 1분 겹치게

    def save_record(u):
        w = {"update": {"name": doc_name(f"users/{u['uid']}/records/{secrets.token_hex(8)}"), "fields": {
            "version": {"integerValue": "1"}, "deleted": {"booleanValue": False},
            "startedAt": {"timestampValue": iso(datetime.now(timezone.utc) - timedelta(minutes=30))},
            "distanceKm": {"doubleValue": round(random.uniform(3, 10), 2)},
            "payload": {"bytesValue": payload}}},
            "updateTransforms": [{"fieldPath": "updatedAt", "setToServerValue": "REQUEST_TIME"}]}
        act(u, "개인 러닝 저장", commit_as(u, [w]))

    def friends_view(u):
        began = time.time()
        answer = u["line"].send("GET", f"{FIRESTORE}/users/{u['uid']}/friends", None, u["token"])
        if answer[0] == 200:
            for d in json.loads(answer[1]).get("documents", []):
                friend = d["name"].split("/")[-1]
                one = u["line"].send("GET", f"{FIRESTORE}/profiles/{friend}", None, u["token"])
                if one[0] != 200:
                    answer = one
                    break
        act(u, "친구 목록 보기", (answer[0], answer[1], time.time() - began))

    def patch(u, doc, fields, mask, transforms=()):
        w = {"update": {"name": doc_name(doc), "fields": fields}, "updateMask": {"fieldPaths": list(mask)}}
        if transforms:
            w["updateTransforms"] = [{"fieldPath": t, "setToServerValue": "REQUEST_TIME"} for t in transforms]
        return commit_as(u, [w])

    def together(a, b):
        tid = secrets.token_hex(10)
        doc = f"together/{tid}"
        made = write(doc, {"host": a["uid"], "members": [a["uid"], b["uid"]],
                           "statuses": {a["uid"]: "accepted", b["uid"]: "pending"}, "goalKm": 0},
                     server_time="createdAt")
        made["update"]["fields"]["startsAt"] = {"timestampValue": iso(datetime.now(timezone.utc))}
        if not act(a, "함께 달리기 약속 보내기", commit_as(a, [made])):
            return
        if not act(b, "약속 수락", patch(b, doc, {"statuses": {"mapValue": {"fields": {
                b["uid"]: {"stringValue": "accepted"}}}}}, [f"statuses.{fp(b['uid'])}"])):
            return
        for u in (a, b):
            act(u, "대기실 들어가기", patch(u, doc, {}, [f"ready.{fp(u['uid'])}"], [f"ready.{fp(u['uid'])}"]))
        if not act(a, "함께 시작", patch(a, doc, {}, ["startedAt"], ["startedAt"])):
            return
        tails = {a["uid"]: [], b["uid"]: []}
        for tick in range(7):  # 30초 동안 5초마다: 둘 다 올린 뒤 서로의 것을 받습니다(앱은 받기를 계속 듣고 있음).
            for u in (a, b):
                here = point_at(DEFAULT_START, tick * 20)
                tails[u["uid"]].append(f"{tick},{r5(here[0])},{r5(here[1])}")
                live = {"distanceKm": {"doubleValue": tick * 0.02}, "movingSeconds": {"integerValue": str(tick * 5)},
                        "paused": {"booleanValue": False}, "lat": {"doubleValue": r5(here[0])},
                        "lng": {"doubleValue": r5(here[1])},
                        "tail": to_value(tails[u["uid"]]), "chunks": {"integerValue": "0"}}
                w = {"update": {"name": doc_name(f"{doc}/live/{u['uid']}"), "fields": live},
                     "updateTransforms": [{"fieldPath": "updatedAt", "setToServerValue": "REQUEST_TIME"}]}
                act(u, "함께 달리기 위치 올리기", commit_as(u, [w]))
            for u, other in ((a, b), (b, a)):
                act(u, "친구 위치 받기", u["line"].send("GET", f"{FIRESTORE}/{doc}/live/{other['uid']}", None,
                                                    u["token"]))
            time.sleep(TICK_S)
        for u in (a, b):
            result = {"mapValue": {"fields": {
                "recordId": {"stringValue": ""}, "distanceKm": {"doubleValue": 0.12},
                "movingSeconds": {"integerValue": "30"}, "kcal": {"integerValue": "8"},
                "finishedAt": {"timestampValue": iso(datetime.now(timezone.utc))}}}}
            act(u, "함께 달리기 끝내기", patch(u, doc, {"results": {"mapValue": {"fields": {u["uid"]: result}}}},
                                         [f"results.{fp(u['uid'])}"]))
            act(u, "함께 달리기 위치 지우기", commit_as(u, [{"delete": doc_name(f"{doc}/live/{u['uid']}")}]))

    def change_photo(u):
        # 프로필에서 사진 바꾸기: 공개 정보의 photo 칸만 바꿉니다(규칙이 닉네임·검색어가 그대로인지 함께 확인).
        photo = base64.b64encode(png_photo()).decode()
        w = {"update": {"name": doc_name(f"profiles/{u['uid']}"), "fields": {"photo": {"bytesValue": photo}}},
             "updateMask": {"fieldPaths": ["photo"]}}
        act(u, "프로필 사진 바꾸기", commit_as(u, [w]))

    def view_photos(u):
        # 크루원 얼굴처럼 다른 사람 20명의 공개 정보(사진 포함)를 한 번에 읽기.
        names = [doc_name(f"profiles/{o['uid']}") for o in random.sample(others, min(20, len(others)))]
        act(u, "다른 사람 사진 20명 보기", u["line"].send("POST", f"{FIRESTORE}:batchGet", {"documents": names},
                                                   u["token"]))

    def report(u):
        # 신고: 앱의 신고하기와 같은 모양. 실제 신고함(reports)에 쌓이니 실험 뒤 지우기 도구가 지웁니다.
        target = random.choice(others)
        w = write(f"reports/{secrets.token_hex(10)}", {
            "reporter": u["uid"], "target": target["uid"],
            "reason": random.choice(["abuse", "inappropriate", "fakeRecord", "spam", "other"]),
            "detail": "부하 실험 더미 신고(지워질 예정)"}, server_time="createdAt")
        act(u, "신고하기", commit_as(u, [w]))

    def block(u):
        # 차단했다가 잠시 뒤 풀기.
        target = random.choice(others)
        doc = f"users/{u['uid']}/blocks/{target['uid']}"
        if act(u, "차단하기", commit_as(u, [write(doc, {}, server_time="since")])):
            time.sleep(random.uniform(1, 3))
            act(u, "차단 풀기", commit_as(u, [{"delete": doc_name(doc)}]))

    def pair_loop(a, b):
        turn = 0
        while time.time() < deadline and not os.path.exists(stop_file):
            try:
                for u in (a, b):
                    refresh(u)
                for u in random.sample([a, b], 2):
                    jobs = [record_tab, save_record, friends_view, view_photos]
                    jobs += [j for j in (change_photo, report, block) if random.random() < 0.3]  # 가끔 하는 일
                    for job in random.sample(jobs, len(jobs)):
                        job(u)
                        time.sleep(random.uniform(2, 6))
                if turn % 2 == 0:
                    together(a, b)
                turn += 1
            except Exception as e:  # noqa: BLE001  도구 쪽 문제는 적고 계속합니다.
                with lock:
                    log.write(json.dumps({"t": time.time(), "who": a["nick"], "act": "도구 오류", "st": -1,
                                          "sec": 0, "r": str(e)[:200]}, ensure_ascii=False) + "\n")
                time.sleep(5)

    for u in users:
        refresh(u)
    threads = [threading.Thread(target=pair_loop, args=(users[i], users[i + 1]))
               for i in range(0, len(users) - 1, 2)]
    for t in threads:
        t.start()
    for t in threads:
        t.join()
    print("평소 사용자 멈춤", flush=True)


def step_daily_report(folder):
    """python3 tool/crew_sim.py daily_report <결과 폴더>
    평소 사용자의 요청을 '몰리지 않을 때'와 큰 실험 단계마다 '몰리는 동안'으로 나눠 비교합니다."""
    stages = [json.loads(l) for l in open(os.path.join(folder, "stages.jsonl"), encoding="utf-8")]
    rows = [json.loads(l) for l in open(os.path.join(folder, "daily.jsonl"), encoding="utf-8")]

    def window_of(t):
        for s in stages:
            if s["window"][0] <= t <= s["window"][1]:
                return f"{s['stage']}명 몰리는 동안"
        return "몰리지 않을 때"

    names = ["몰리지 않을 때"] + [f"{s['stage']}명 몰리는 동안" for s in stages]
    table = {}
    for r in rows:
        table.setdefault(r["act"], {}).setdefault(window_of(r["t"]), []).append(r)
    print("평소 사용자 30명: 요청 종류 × 시간대별 성공·답 시간")
    for act_name, by in table.items():
        print(f"  {act_name}")
        for w in names:
            got = by.get(w, [])
            if not got:
                continue
            ok = sum(1 for r in got if r["st"] == 200)
            secs = [r["sec"] for r in got]
            reasons = Counter(r["r"] for r in got if r["st"] != 200).most_common(3)
            print(f"    {w}: 성공 {ok}/{len(got)} · 가운데 {pct(secs, .5):.2f}초 · 95% {pct(secs, .95):.2f}초"
                  f" · 가장 느림 {max(secs):.2f}초" + "".join(f" · 실패 {n}번 {x}" for x, n in reasons))


# ─────────────────────────────────────────────
# 결과 카드 실험: 크루 함께 달리기를 끝낸 뒤 채팅방에 결과 카드가 언제 나오는지
# ─────────────────────────────────────────────
# python3 tool/crew_sim.py card <결과 폴더> A|B [--real]
# 12-10 1만 명 실험에서 폰이 끝내기를 눌렀는데 결과 카드가 안 나왔습니다(QA.md 문제 5). 카드는 모집이 '끝남'이 되어야
# 나오고, 큰 모집은 멤버 전원이 끝내야 '끝남'이 됩니다. 추정: 모집 참여에 빈 오류(HTTP 500)를 받았지만 실제로는 들어가
# 있던 더미가 끝내기를 안 보내서 팀이 끝나지 않았다.
#   A: 더미 3명 + 폰이 모두 끝냄 → 폰이 끝낸 뒤 바로 '끝남'이 되는지
#   B: A에 더해 더미 1명은 모집에 들어오기만 하고 위치도 끝내기도 안 보냄(빈 오류를 받은 사람 흉내) → 언제 '끝남'이 되는지
# 크루는 지우지 않습니다(폰 화면에서 카드를 본 뒤 node tool/loadtest_accounts.js clean).
CARD_RUN_S = 60       # 더미가 달리는 시간(초)
CARD_WAIT_S = 20 * 60  # 폰이 끝낸 뒤 '끝남'을 기다리는 최대 시간(초)


def step_card(folder, case="A"):
    case = case.upper()
    if case not in ("A", "B"):
        sys.exit("A 또는 B를 골라 주세요")
    os.makedirs(folder, exist_ok=True)
    log = open(os.path.join(folder, f"card_{case}.log"), "a", encoding="utf-8")

    def say(text):
        line = f"[{time.strftime('%H:%M:%S')}] {text}"
        print(line, flush=True)
        log.write(line + "\n")
        log.flush()

    saved = saved_accounts()
    accounts = saved["accounts"][:5]  # 큰 실험과 같은 앞쪽 더미(맨 뒤 30명은 평소 사용자)
    tokens = login_all(accounts, saved["password"], keep=False)
    people = [{"uid": a["uid"], "nick": a["nick"], "token": tokens[a["uid"]], "line": Line()} for a in accounts]
    host, runners_extra, ghost = people[0], people[1:4], people[4] if case == "B" else None
    dummies = {p["uid"] for p in people}

    def must(answer, what):
        if answer[0] != 200:
            raise SystemExit(f"{what} 실패: HTTP {answer[0]} {answer[1][:200]}")
        return json.loads(answer[1]) if answer[1] else {}

    # 크루 만들기(앱처럼 크루 문서 + 방장 멤버 문서)
    crew_id = secrets.token_hex(10)
    crew = write(f"crews/{crew_id}", {
        "name": f"카드 실험 {case}", "owner": host["uid"], "members": [host["uid"]],
        "info": {"intro": "", "place": "", "days": [], "public": False, "approval": False},
    }, server_time="createdAt")
    member = write(f"crews/{crew_id}/members/{host['uid']}", {"muted": False})
    member["updateTransforms"] = [{"fieldPath": f, "setToServerValue": "REQUEST_TIME"} for f in ("joinedAt", "lastReadAt")]
    must(host["line"].send("POST", f"{FIRESTORE}:commit", {"writes": [crew, member]}, host["token"]), "크루 만들기")
    code = must(fn_call(host, "crewCode", {"action": "issue", "crewId": crew_id}), "초대 코드")["result"]["code"]
    others = runners_extra + ([ghost] if ghost else [])
    for p in others:
        must(fn_call(p, "crewCode", {"action": "join", "code": code}), f"{p['nick']} 크루 참여")
    say(f"크루 '카드 실험 {case}' 만듦 · ★ 폰 크루 코드: {code} (크루 탭 → 코드로 참여)")

    phone, began = None, time.time()
    while time.time() - began < PHONE_WAIT_S and not phone:
        doc = read_doc(f"crews/{crew_id}", host["token"]) or {}
        phone = next((m for m in doc.get("members") or [] if m not in dummies), None)
        time.sleep(2)
    if not phone:
        raise SystemExit("폰이 10분 안에 크루에 안 들어왔어요")
    say("폰이 크루에 들어왔어요")

    # 큰 모집(조 2개)으로 엽니다(1만 명 실험의 폰 모집과 같은 종류).
    run_id = must(fn_call(host, "crewRun", {"crewId": crew_id, "action": "create", "title": f"카드 실험 {case}",
                                            "groups": ["1조", "2조"], "client": APP_VERSION}), "모집 열기")["result"]["runId"]
    base = {"crewId": crew_id, "runId": run_id, "client": APP_VERSION}
    for p in others:
        must(fn_call(p, "crewRun", dict(base, action="join")), f"{p['nick']} 모집 참여")
    say("★ 채팅방의 모집 카드를 눌러 참여해 주세요" + (" (B: 더미 1명은 들어오기만 하고 달리지 않아요)" if ghost else ""))
    seen, began = None, time.time()
    while time.time() - began < PHONE_WAIT_S:
        mine = read_doc(f"crews/{crew_id}/runs/{run_id}/members/{phone}", host["token"])
        if mine and seen is None:
            seen = time.time()
            say("폰이 모집에 들어왔어요. 조를 고르면(또는 30초 뒤) 출발해요")
        if seen and ((mine or {}).get("group") is not None or time.time() - seen > 30):
            break
        time.sleep(2)
    else:
        raise SystemExit("폰이 10분 안에 모집에 안 들어왔어요")
    must(fn_call(host, "crewRun", dict(base, action="start")), "출발")
    say(f"출발! 더미 {1 + len(runners_extra)}명이 {CARD_RUN_S}초 달리고 끝내요. 그 뒤에 폰에서 끝내기를 눌러 주세요")

    movers = [host] + runners_extra
    for p in movers:
        p["sent"] = 0
    start = time.time()
    tick = 0
    while True:
        elapsed = min(tick * TICK_S, CARD_RUN_S)
        for i, p in enumerate(movers):
            meters = elapsed / (300 + i * 30) * 1000
            here = point_at(DEFAULT_START, meters)
            points = int(meters // ROUTE_STEP_M) + 1
            body = {f"state/{p['uid']}": {"km": round(meters / 1000, 2), "sec": int(elapsed), "paused": False,
                                          "lat": r5(here[0]), "lng": r5(here[1]), "at": {".sv": "timestamp"}}}
            for j in range(p["sent"], points):
                body[f"route/{p['uid']}/{j}"] = point_text(point_at(DEFAULT_START, j * ROUTE_STEP_M))
            if p["line"].send("PATCH", rtdb_url(f"crewLive/{run_id}", p["token"]), body)[0] == 200:
                p["sent"] = points
        tick += 1
        if elapsed >= CARD_RUN_S:
            break
        time.sleep(max(0.0, start + tick * TICK_S - time.time()))
    for i, p in enumerate(movers):
        km = round(CARD_RUN_S / (300 + i * 30), 2)
        must(fn_call(p, "crewRun", dict(base, action="finish", result={
            "recordId": "", "distanceKm": km, "movingSeconds": CARD_RUN_S, "kcal": int(km * 65)})), f"{p['nick']} 끝내기")
    say("더미들이 끝냈어요" + (" (B: 더미 1명은 안 끝냄)" if ghost else "") + ". ★ 지금 폰에서 끝내기를 눌러 주세요")

    path = f"crews/{crew_id}/runs/{run_id}"
    finished_at, began = None, time.time()
    while time.time() - began < PHONE_WAIT_S + CARD_WAIT_S:
        if finished_at is None and read_doc(f"{path}/results/{phone}", host["token"]):
            finished_at = time.time()
            say("폰이 끝냈어요. 모집이 '끝남'이 되기를 기다려요")
        run = read_doc(path, host["token"]) or {}
        if run.get("status") == "ended":
            after = f"폰이 끝낸 뒤 {time.time() - finished_at:.0f}초" if finished_at else "폰이 끝내기 전"
            say(f"━━ 모집이 '끝남'이 됨 ({after}) · 팀 기록 {len(run.get('team') or {})}명 · 이제 채팅방에 결과 카드가 보여야 해요")
            break
        if finished_at and time.time() - finished_at > CARD_WAIT_S:
            say(f"━━ 폰이 끝낸 뒤 {CARD_WAIT_S // 60}분이 지나도 '끝남'이 안 됨 · 상태 {run.get('status')}")
            break
        time.sleep(3)
    say("크루는 지우지 않았어요(폰에서 카드 확인 뒤 clean)")


STEPS = {"accounts": step_accounts, "all": step_all, "host": step_host, "verify": step_verify, "chat": step_chat,
         "load": step_load, "big": step_big, "daily": step_daily, "daily_report": step_daily_report,
         "card": step_card}

if __name__ == "__main__":
    words = [a for a in sys.argv[1:] if a not in ("--real", "--phone")]  # 위에서 이미 읽었으니 빼고 봅니다.
    if not words or words[0] not in STEPS:
        print("사용법: python3 tool/crew_sim.py " + " | ".join(STEPS))
        sys.exit(1)
    # 진짜 서버로는 부하 실험만 보냅니다. 다른 단계는 연습 서버에만 있는 관리자 표를 쓰고, 지우는 도구도 없습니다.
    if REAL and words[0] not in ("load", "big", "daily", "daily_report", "card"):
        sys.exit("--real은 load·big·daily·card에만 쓸 수 있어요")
    STEPS[words[0]](*words[1:])

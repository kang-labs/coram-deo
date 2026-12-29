# 기능별 메모

고치려는 기능의 절만 읽으세요. 설계는 `DESIGN.md`.

## 파일 지도

- `lib/core/models/course.dart`: `Course`, `WeekInfo`(date·book·title·verses·sharing·off), `ExtraRow`, `ItemDef`, `PartDef`, `PartType`(mark/ox/attend/days, 저장 키 = name, 예전 'dawn'은 days로 읽음), `MarkValue`(o/late/x, 저장 값 = code). 값 비교 `==` 있음.
- `lib/core/models/course_defaults.dart`: 기본 항목 15개(`defaultItems`), 기록요령(`defaultGuide`), `newItemId`, `fillWeeks`. **`tool/dev/seed.py`와 같아야 함**(테스트가 확인).
- `lib/core/dates.dart`: 날짜만(UTC 자정) 도우미 — `tryParseYmd`, `ymd`, `md`, `mdw`, `addDays`.
- `lib/features/week/logic/week_math.dart`: 주차 계산(순수 Dart). `week_providers.dart`: `todayProvider`(앱 다시 열 때 갱신), `pickedWeekProvider`(고른 주, null = 오늘 주), `shownWeekIndexProvider`.
- `lib/features/record/`: 폰 기록. `data/course_record.dart`(JSON), `data/local_store.dart`(prefs 키), `logic/record_providers.dart`(고른 반·내 이름·기록), `logic/part_display.dart`(표 글자·합계), `ui/part_inputs.dart`(항목 카드 + 칸 종류별 공통 입력).
- `lib/features/course/`: Firestore `courses` 저장소·provider, 반 고르기 화면/시트.
- `lib/features/home/ui/home_shell.dart`: 하단 탭 이번 주·내 기록·공지(+ 양육국 로그인하면 양육국). 설정은 오른쪽 위 톱니. 알림을 눌러 열기도 여기(`_openPush`).
- 양육국 기능 폴더: `staff/`(탭·로그인·등록), `score/`(감점 계산·과정 틀·총점 창), `notice/`, `feedback/`, `export/`(엑셀), 알림 서버는 저장소 맨 위 `push/`. 자세히는 아래 '양육국 관리'.
- `lib/features/{week,table,schedule,settings}/ui/`: 이번 주, 체크표, 일정표(둘은 `home/ui/record_tab.dart`가 '내 기록'으로 묶음), 설정 화면. `schedule/ui/week_details.dart`는 이번 주 카드와 일정표가 같이 씀.
- `lib/features/newcomer/`: 새 사람 확인. `data/roll_repository.dart`(명단·내보낸 사람), `logic/`(새로 들어온 사람 목록, 기다리는지), `ui/`(창들, 글자 고르기, 느낌표). 이름 바꾸기·글자 저장은 `roster/data/`(`staff_name.dart`, `name_letters.dart`, `roster_repository.dart`).
- `lib/features/not_applicable/`: 해당 없는 항목(카드, 고르는 창, 저장). 날짜 규칙과 반 합치기는 `lib/core/models/na_cells.dart`.
- `lib/features/admin/`: 반과 학기(반 목록), 반 편집.
- `lib/app/`: 테마(성경가계부에서 가져와 줄임), 공통 위젯, `showAppSheet`, 대화상자.

## 주차 계산

- 한 주 = 그 주 훈련날로 끝나는 7일: `weekRange(date)` = date−6 ~ date.
- 오늘 주 = 훈련 날짜가 오늘 이후(같은 날 포함)인 첫 주. 학기 전이면 1주, 끝났으면 마지막 주. 주 사이에 빈 날이 있으면 그 뒤 주.
- 날짜는 전부 `DateTime.utc(y, m, d)`로 맞춰서 시간대·시각 영향 없음.
- 아직 오지 않은 날은 요일 칸을 누를 수 없음. 고르는 칸(○/X)은 그 주가 시작한 뒤부터 고를 수 있음(예습 등은 주 안에서 미리 체크 가능).

## 기록 (폰에만)

- 키: `courseId`, `name`, `rec.{courseId}` = `{"6": {"attend": {"att": "o"}, "bible": {"main": 127}}}`. 주차(1부터) → 항목 id → 칸 id.
- 칸 id(`PartDef.id`): 기본 칸은 att/review/pulpit, 칸 하나면 main, 새 칸은 `p_<시각36진법>`. 서버 문서에 id가 없으면 `legacyPartId`(기본 항목의 같은 순번 칸 id, 아니면 p0·p1…)로 채움. 폰의 v1 목록 형식도 같은 규칙으로 옮겨 읽음.
- 빈 값(null·0)만 남은 항목·주차는 지워서 JSON을 작게 유지. 깨진 JSON은 빈 기록으로 읽음.
- 체크할 때마다 바로 저장(SharedPreferences는 메모리 값을 먼저 바꾸고 디스크는 뒤에서 씀).
- 화면은 칸 하나만 `select`로 watch → 체크 하나에 그 칸만 다시 그림(체크표 칸도 같음).
- 주의: 기록은 **주차 순번**으로 이어짐. 관리자가 일정 중간에 주를 넣거나 빼면 그 뒤 기록이 한 주씩 밀려 보임(편집은 끝에서만 더하기·빼기). 날짜만 바꾸는 건 괜찮음. 항목·칸 id는 바뀌지 않음.

## 화면

- 이번 주: ◀ N주차 · 날짜 범위 ▶, 오늘 주가 아니면 '이번 주로'. 일정 카드(교재·훈련 내용·암송구절·나눔, 휴강 배지). 항목 카드: 칸이 하나면 항목 이름을 제목으로, 여러 칸이면 항목 이름 아래 칸마다 한 줄.
- 요일 칸: 요일 + M/d, 높이 58, 오늘 굵은 테두리, 미래는 흐리고 못 누름, 옆에 합계(성경 5/7, 새벽 2/7).
- 체크표: 첫 열(주차) 고정, 나머지 가로 스크롤. 여러 칸 항목은 머리를 두 줄(항목 이름 / 칸 이름). 이번 주 줄 강조, 휴강 주 흐리게. 줄을 누르면 그 주 '이번 주'로.
  - 표 표시: 고리(했어요)·시계(지각)·엑스(안 했어요) 아이콘, days = 한 날 수(0이면 빈칸).
- 일정표: 주차 + 추가 줄(개강·졸업예배)을 날짜순으로. 주차를 누르면 그 주로.
- 설정: 맨 위 이름(연필, 앱바에 기수·학기 · 이름으로 표시)·반(바꾸기 아이콘, 시트), 기록요령, 지난 출석부, 기록 저장·불러오기, 테마, 피드백 보내기, 양육국 로그인. 줄은 `_SettingRow` 목록(묶음별)으로 그려요.
- 앱바: 반 이름 + '기수·학기 · 내 이름'(모든 탭 공통).
- 기록요령: `features/settings/ui/guide_sheet.dart`(카드), `logic/guide_content.dart`(반 항목 → 카드·줄). 새벽기도 줄의 숫자는 기본 과정 틀 값이라(훈련생은 과정 틀을 못 읽어요), 과정 틀의 새벽기도 기준을 바꾸면 이 문구도 함께 바꿔야 해요. '결석 3회면 과락'은 고정 문구.

## 반과 학기 (양육국 > 관리)

- 양육국(`staff/{uid}`)과 관리자(`adminEmails`)가 씀. 규칙도 같은 조건(`isManager()`).
- 반 목록: 추가(기본 항목·기록요령, 숨김으로 시작), 새 학기로 복사(새 id, 숨김, 학기 글에 '(새 학기)'), 숨기기/보이기, 삭제(확인).
- 반 편집(탭 4개, 저장을 눌러야 서버에 올라감, 안 저장하고 나가면 확인):
  - 기본 정보: 이름, 기수·학기, 요일, 시간, 순서, 보이기.
  - 일정표: 1주 날짜 + 주 수 → '7일씩 채우기'(이미 적은 내용은 순서대로 유지). 1주 날짜 요일이 훈련 요일과 다르면 경고. 주마다 날짜·휴강·교재·훈련 내용·암송구절·나눔. 추가 줄.
  - 체크 항목: 끌어서 순서, 이름, 칸 추가·삭제·종류. 새 항목 id = `item_<시각36진법>`. 기존 id는 안 바뀜. 칸 이름이 비면 항목 이름으로 저장.
  - 기록요령: 글, 기본 글로 되돌리기. 기본 글에 없는 줄만 훈련생 화면의 '우리 반 안내'에 보여요(`classNote`).
- 입력 칸은 `TextFormField(initialValue)` + 키. 목록을 통째로 바꿀 때(자동 채우기, 줄 삭제)는 `_gen`을 올려 칸을 새로 만듦.

## Firestore

- `courses/{id}`만 씀. 반 목록은 `orderBy('order')` 한 번에 받아 숨김은 앱에서 거름(복합 색인 필요 없음).
- 저장은 `set`(통째로) + `updatedAt` 서버 시각. 오프라인 캐시는 안드로이드 기본값(켜짐).
- 규칙(`firestore.rules`): 읽기 누구나, 쓰기 `isAdmin()` + 필드 타입·크기 가볍게 검사.

## 아직 안 한 것 (설계서 §8)

- 기록 백업·복원, 매일 저녁 알림, 체크표 이미지 공유, 앱 아이콘(지금은 Flutter 기본 아이콘).

## 2차 수정 (2026-10-14)

- 칸 종류: mark ○/X/·(dot), ox ○/X(구절암송), attend ○/X/지각(표는 '지'). 표시는 `record/ui/mark_glyph.dart`(직접 그린 ○·X·점, 지각은 글자) — 버튼·체크표 공통. 고른 버튼은 옅은 색 바탕 + 진한 표시, 안 고른 버튼은 흐린 표시.
- 기본 테마 = 슬레이트(네이비 #2F3E5C + #F6F7F9). 테마를 고른 적 없으면(저장값 없음) 슬레이트, 블러썸 등은 고를 수 있음. 카드는 옅은 테두리.
- 오늘: 자정 타이머 + 앱 다시 열 때 확인, 날짜가 바뀌면 고른 주차 초기화. '이번 주' 배지·강조는 오늘이 그 주 범위 안일 때만(`todayWeekIndexProvider`), 자동으로 고르는 주는 `currentWeekIndexProvider`(학기 전 1주, 끝나면 날짜 있는 마지막 주).
- 체크표 칸 폭: 머리 글자를 띄어쓰기에서만 줄 바꾸고, 가장 긴 낱말이 들어가게 화면 글꼴로 재서 정함.
- 주 날짜 범위: 한 줄에 안 들어가면 '10/11~10/17'로 짧게(보통 폰 폭에서는 짧은 쪽).
- 관리자: 저장 검사 `admin/logic/course_validation.dart`(규칙과 같은 제한 `core/models/course_limits.dart`, 주 날짜 7일 이상 간격, id 겹침). 서버 확인은 5초까지만 기다리고(`CourseRepository.confirmedWithin`) 안 오면 '인터넷이 연결되면 올라가요'. 새 학기 복사는 날짜를 비움.

## 3차 수정 (2026-10-14)

- · 사유: `CourseRecord`에 `{"v","note"}`로 저장, `value()`는 값만, `note()`·`entry()`. `MarkValue.needsNote`(·)면 고를 때 `showTextInputDialog`(취소 = 그대로). 다른 값으로 바꾸면 사유 지움. 이번 주 카드는 줄 아래 '사유: …'(눌러서 고치기), 주별 보기는 · 옆 글자, 표는 작은 점 + 누르면 사유 창.
- 암송구절: `WeekInfo.verses` = `List<Verse{ref, text}>`. 서버의 예전 여러 줄 글은 줄마다 장절로 읽음(`Verse.listFrom`). 화면은 본문 크게 + 장절 작게(`schedule/ui/week_details.dart`). 관리자 편집은 구절마다 장절·본문(여러 줄), 추가·삭제(주마다 6개), 저장 때 빈 구절 뺌. seed는 장절만(본문 비움, 저작권).
- 나눔은 한 줄로 seed ('제자삼는 세계비전 part1 1,2장', 'part2 1,2장').
- 체크표 탭: `table/logic/table_view_provider.dart`(prefs `tableView`, 기본 주별). 주별 = `table/ui/week_pages_view.dart`(PageView, 오늘 주부터, 줄 높이 60 이상, 값 26sp, 값 칸은 줄 폭의 64%까지), 값 하나 = `table/ui/big_value.dart`(칸 값만 watch). 표 = 예전 표(`_GridView`).
- `SelectPills` 알약은 글자 폭만큼(Container alignment 대신 Center widthFactor 1 — Wrap 안에서 한 줄을 다 차지하던 것).
- 주 날짜 범위 글자는 `week/ui/week_range_text.dart`(이번 주·주별 보기 공통).

## 4차 수정 (2026-10-14)

- `PartDef.dotReason`(기본 true, true면 저장에서 뺌, 없으면 true로 읽음). false면 ·를 사유 창 없이 바로 고르고 사유 줄도 숨김(`PartDef.needsNote`). 기본·seed: 강사 특별과제만 false. 관리자 항목 편집에서 mark 칸에만 '· 고를 때 사유 받기' 스위치.
- 서버 읽기 관대하게(`course.dart`의 `_str`·`_int`·`_bool`·`_maps`: 타입이 다르면 기본값, 모양 다른 항목 건너뜀), 반 문서 하나 실패는 `CourseRepository.parseCourse`가 null → 목록에서 빠짐. 새 필드는 추가만.
- 이번 주 카드: 본문 없는 암송구절끼리는 줄 간격 없이(훈련 내용 줄처럼), 본문 있는 구절 사이만 띄움.
- 주별 보기 여러 칸 항목: '칸 이름 + 값' 작은 줄을 오른쪽 정렬로 쌓음. ○·X·· ·지·– 는 모두 36 상자 안(줄마다 위치 같음), ·는 점을 키움(지름 = 크기의 36%), 사유는 값 아래 작은 글씨 최대 두 줄.

## 5차 수정 (2026-10-14)

- 새벽기도 점수 없앰: `PartType.dawn`·`dawnScore`·`scoreText`·`isScoredWeek` 삭제. 새벽기도 = days(한 날 수, 'N/7'), 점수는 사용자가 계산. 서버의 'dawn'은 `PartType.fromName`이 days로 읽음. 기록요령 글은 그대로.
- 암송구절 표시: 본문 + ' (장절)'을 `Text.rich` 한 문단(장절은 2 작게·흐리게). seed는 1주 '고후 1:20'만 본문.
- 표·주별 보기: ·는 사유가 없으면 점, 있으면 말풍선(2026-12-29 사용자 결정). 표에서는 누르면 사유 창.
- 사유 입력 예시: '예: 휴일'.
- seed.py: 서버에 이미 있는 반은 건너뜀('건너뛰었어요'), `--force`일 때만 덮어씀(관리자가 앱에서 고친 내용 보호).


## 웹앱 (아이폰용, 2026-10-16)

- 주소 https://coram-deo-biblekang.web.app (Firebase Hosting, `build/web`). Firebase 웹 앱 `1:188449985743:web:cb60bd56ccb1c61a7413ba`, `firebase_options.dart`의 `web`.
- 기록은 `shared_preferences` → 브라우저 localStorage(`flutter.` 접두). 서버로 가지 않음.
- `lib/core/web_env.dart`: `isBrowserTab`(홈 화면 아이콘이 아니면 true), `isAppleDevice`, `requestPersistentStorage()`(main에서 기다리지 않고 호출). 안드로이드는 stub.
- `features/install/ui/install_guide.dart`: 브라우저 탭이면 반 고르기·홈 화면 맨 위에 안내 띠(닫으면 이번 실행 동안만 숨김), 설정에 '홈 화면에 추가'(웹만). 아이폰/안드로이드 단계가 다름.
- 아이폰은 사파리와 홈 화면 아이콘의 저장 공간이 따로라 아이콘에서 반을 처음 다시 골라야 함.
- 관리자 로그인: 웹은 `signInWithPopup`. 콘솔에서 Google 로그인 사용 설정이 되어 있어야 함(실기기 확인 안 함).
- 아이콘: 언덕 위 십자가 — 남색(#2F3E5C) 바탕, 흰(#F6F7F9) 십자가, 회청색(#5E7A99) 언덕. `python tool/dev/make_icons.py`로 안드로이드(mipmap-*/ic_launcher.png 둥근 사각형, mipmap-anydpi-v26 적응형: 전경 언덕+십자가 72/108배, 배경 @color/ic_launcher_background, monochrome은 십자가만)와 웹(Icon-*, maskable 0.8배, apple-touch 꽉 찬 사각형, favicon)을 한 번에 다시 만든다. 세로 막대는 언덕 속까지 그려 아래가 묻히게.

## 과정·기수·학기, 지난 출석부 (2026-10-17)

- 반에 `program`(Program enum id)·`cohort`·`semester` 추가(추가만, 없으면 ''/0/0). `config/app.semester` = 지금 학기. 머리글 `Course.groupTitle`(예: 25기 양육훈련, 없으면 term).
- 반 고르기: `visibleCoursesProvider` = visible && semester == 지금 학기. `groupCourses()`로 과정 순서 → 기수 큰 것 → order로 묶음.
- 학기 동기화: `selectedCourseOutdatedProvider` = 고른 반 semester < 서버 semester. `RootGate`가 listen → `SelectedCourseController.clear()`(기록 `rec.*`·사본 `snap.*`은 남음). 반 문서의 학기는 안 바뀌므로 늦게 업데이트한 폰도 풀림.
- `watchSemester`는 모르면 null: 캐시에서 문서 없음(서버에 없다고 확인한 뒤 끊긴 것은 0), 이 폰이 시작한 새 학기가 서버 확인 전(`SemesterState.of`). 관리자 학기 넘기기 카드는 null이면 안 보임(거꾸로 넘기기 방지), 반 고르기는 첫 값까지 로딩·null이면 visible만.
- 규칙: config/app.semester는 1씩만 올라감(처음 1). 반의 program·cohort·semester는 한 번 생기면 지우는 저장 거절(예전 앱 저장 방지).
- 사본: `currentCourseProvider`가 받을 때마다 `LocalStore.saveSnapshot`(같으면 안 씀). 지난 출석부 `pastBooksProvider`(autoDispose) = 기록 있는 반 − 지금 반(방학에는 지금 반도 `justEnded`로 맨 앞), 사본 없으면 서버 반.
- 지난 출석부 보기: `PastBookScreen`이 중첩 ProviderScope로 `courseRecordProvider`(고정 기록)·`recordReadOnlyProvider`(true)·`currentWeekIndexProvider`·`todayWeekIndexProvider`(null)를 덮고 `CheckTableTab(gridOnly: true)` 사용(주별 고르기 없이 표만). 읽기 전용이면 주차 줄 누르기·'체크하러 가기' 없음.
- 관리자: `_SemesterCard` 다음 학기 준비하기(`prepareNextSemester`, batch) / 새 학기 시작하기(`startSemester`: semester == 새 번호인 반만 visible, 예전 앱도 새 반만 보이게). 반 메뉴 '다음 기수로 복사' = `nextSemesterCopy`(기수 +1, 날짜 비움, 12주 채움, 숨김).
- 새 반은 빈 날짜 12주로 시작. 일정표에서 1주 날짜를 고르면 날짜가 빈 뒤 주를 7일씩 채움(`_setFirstDate`).
- 서버 기존 7반 과정·기수: `python tool/dev/seed.py --set-cohorts` (25 양육, 24 제자학교, 23 제자대학1, 22 제자대학2).
- 예전 앱(v1.0.1 이하)은 학기를 몰라서 새 학기에 반이 풀리지 않음(반은 숨겨지니 목록엔 새 반만) — 업데이트하면 바로 풀림.
- 검토(opus) 반영: 학기 모를 때 0으로 믿지 않기, 늦은 업데이트, 규칙.

## Play 스토어 준비 (2026-10-22)

- 업로드 키: `secrets/coram_deo/coram-deo-upload.jks`(2026-12-23부터, 예전 `Security/Android_upload_key`)(alias upload, PKCS12, ~2054), 비밀번호 `coram-deo-key.properties`(storePassword·keyPassword). git 밖.
- `android/app/build.gradle.kts`: 환경 변수 `CORAM_UPLOAD_SIGN=1`이면 업로드 키로 release 서명(키 없으면 GradleException), 아니면 debug. 평소 APK(GitHub·기기)는 debug라 기존 설치 위에 덮어 설치 가능.
- Firebase Android 앱 SHA-1: debug `f9:82:33…d2:05`, 업로드 `67:48:F2…93:BF`. Play 앱 서명 키 SHA-1은 첫 업로드 뒤 추가할 것.
- 결정(2026-10-22): 개인 계정(비공개 테스트 12명·14일), 기록 내보내기 없음, Play 정식 공개 뒤 GitHub 배포 정리, 앱 서명 키는 Google 관리(기본).
- 인앱 업데이트: `in_app_update` 5.0.0. `features/update/data/play_update.dart`(`PlayUpdate.hasUpdate`: 안드로이드만, 새 버전 있고 즉시 업데이트 가능할 때, 실패는 false) + `ui/update_prompt.dart`(`UpdatePrompt`가 `RootGate`를 감싸 앱 열 때 한 번 확인 → 공통 확인 창 '업데이트/나중에' → `performImmediateUpdate`). Play에서 받은 앱만 동작, GitHub APK·웹은 조용히 건너뜀(에뮬레이터에서 확인). 실제 업데이트 흐름은 Play 테스트 트랙에 두 버전이 올라간 뒤에만 확인 가능.

## 기록 저장·불러오기 (2026-10-22)

- 설정 > 기록 저장·불러오기 → `features/backup/ui/backup_sheet.dart`. 파일 창은 `file_picker` 13 (`BackupFiles.save`/`pick`, 테스트에서 바꿔 끼움).
- 파일 `coram-deo-backup-YYYYMMDD.json`: `{app:'coram_deo', format:1, savedAt, name, courseId, records:{id: 기록 JSON}, snapshots:{id: 반 문서}}`. `Backup.parse`는 관대하게(다른 앱 파일·깨진 파일 null, 깨진 반은 건너뜀).
- 불러오기: 파일에 든 반만 덮어씀, 다른 반은 그대로. 이름은 파일에 있을 때만, 고른 반은 폰에 없을 때만. 끝나면 selectedCourseId·myName·courseRecord·pastBooks provider 다시 읽음.
- 용도: GitHub판(debug 서명) → Play판(서명 다름, 덮어 설치 불가)으로 옮길 때, 폰 바꿀 때, 아이폰 웹 ↔ 안드로이드.

## 반장·총무 출석부, 관리자 숫자 비밀번호, 표 가로 보기 (2026-10-25)

> 숫자 비밀번호와 `set_admin_pin.py`는 2026-12-22에 없앴어요(구글 로그인만). 아래 비밀번호 이야기는 지난 기록이에요. 출석부 탭은 '내 기록 > 우리 반'으로 옮겼어요.

- 처음 실행: `RootGate` → 이름이 비면 `NameScreen`(본명, 같은 이름은 A·B·C). 설정 이름은 빈 값 불가.
- 기록 올리기: 기본 Firebase 앱 익명 로그인(`memberAuthProvider`, `memberUidProvider`) → `courses/{반}/members/{uid}` {name, record, updatedAt}. `memberSyncProvider`(HomeShell watch): 3초 디바운스, prefs `sent.{반}`과 같으면 안 올림. Firebase 없으면(테스트) 건너뜀.
- 관리자: 두 번째 Firebase 앱 `admin`(main에서 초기화)에서 이메일/비밀번호 = bible4217@gmail.com + 숫자 6자리. 비밀번호는 PC에서 `python tool/dev/set_admin_pin.py`(사용자가 직접 입력, owner 토큰으로 accounts:update, emailVerified true). 구글 로그인은 '비밀번호를 잊었어요'로 작게. 관리자 쓰기는 `adminCourseRepositoryProvider`·`adminRosterRepositoryProvider`.
- 반장·총무: 반 문서 `leaders {chief, treasurer}`(공개), 코드 `courses/{반}/private/codes {code}`(관리자만). 관리자 반 메뉴 '반장·총무 정하기'(랜덤 4자리), 이름·코드 바뀌면 `leaders/*` 지움. 이름이 맞는 폰은 반마다 한 번 코드 창(prefs `leaderAsked.{반}`), 설정 '반장·총무 코드 넣기'. 인정 = `courses/{반}/leaders/{uid}` {name(띄어쓰기 뺌), code, at}를 규칙이 private 코드·이름과 비교. 새 학기 사본은 반장·총무 비움 → 권한 회수.
- 출석부: 하단 탭 `HomeTab.roster`(인정된 폰만), `RosterView`(주차 고르기, 사람 가나다순, 같은 이름은 최근 것만 `latestByName`). 관리자 반 메뉴 '출석부 보기' = 모든 반·주차 + 이미지 저장.
- 표: `features/table/ui/record_grid.dart` 공통 표(`RecordGrid`, scroll/fit/full, regular/compact), 가로(폭>높이 또는 600dp↑)는 compact fit, 세로는 밀어 보기 + '이미지로 저장'(내 표만, 이름 들어감, `gal` 2.3.3, 웹은 file_picker 내려받기). 가로일 때 제목줄 44로 낮춤.
- 규칙 시험: `firebase emulators:exec --only firestore "python tool/dev/rules_test.py"` (JAVA_HOME = Android Studio jbr). 24/24.
- 로그인 방식: 이메일/비밀번호·익명을 켬(`set_admin_pin.py --providers-only`).
- 실제 서버 없이 흐름 시험: `firebase emulators:start --only firestore,auth` → `python tool/dev/emu_setup.py`(반 7개, 제자대학2학기 반장 TestChief·코드 4321, 시험 관리자 PIN 135790은 에뮬레이터 전용) → `flutter build apk --debug --dart-define=USE_FIREBASE_EMULATOR=true`(main `_connectEmulators`, 10.0.2.2; debug 매니페스트만 http 허용). 2026-10-25 에뮬레이터에서 반장·틀린 코드·비반장·빈 반 떠나기·관리자·이미지 저장·반장 바꾸면 권한 해제 모두 통과.
- 남은 결정: 4자리 코드·6자리 관리자 비밀번호 무작위 대입 위험 → App Check(Play 정식 공개 후, GitHub판 정리와 함께) 추천해 둠.

## 다듬기 (2026-10-25 2차)

- 이름 칸: 라벨 '이름', 아래 흐린 안내 `nameHelper`(동명이인 A·B·C까지). 공통 입력 창에 `helper`·`message`·`digitsOnly`.
- 관리자 비밀번호 바꾸기: 구글로 로그인했을 때만(`signedInWithGoogleProvider` = idToken signInProvider 'google.com') 앱바 열쇠 버튼 → 6자리 두 번 → `user.updatePassword`. 숫자 비밀번호로 들어오면 숨김.
- 반 편집 기본 정보 맨 아래 '반장·총무' 카드 = `LeadersForm`(반 메뉴 창과 같은 위젯, 바로 서버 저장). 저장하면 편집 화면의 `_draft`·`_baseline` 둘 다 맞춰 '저장하지 않고 나갈까요' 안 뜸. 새 반은 저장 뒤에.
- 일정표 주 카드: 날짜 버튼을 Expanded+Align(Spacer와 폭 나눠 꺾이던 것), 글자 한 줄 FittedBox.
- 출석부 순서 `rosterOrder`: 반장 → 총무 → 가나다, 줄 아래 '반장'/'총무'. 관리자 목록이 보이면 지금 학기 반 members를 미리 한 번 get(`adminPrefetchProvider`, 키는 id 이은 글자) → 열 때 캐시가 바로 보임. 관리자 출석부 구독은 닫고 2분 뒤 끝냄.
- 관리자 사람 지우기 (2026-10-26, 1.2.2; 1.2.4부터 사용자 관리 창에서): 사람 누르기 → 확인 → `removeMembersNamed`가 같은 이름(normalizeName) members 문서를 서버에서 읽어 모두 지우고 leaders/{uid}도 같이 지움(옛 uid 문서가 대신 나타나지 않게). 그 사람 폰 기록은 그대로, 내용이 바뀌어 다시 올리면 다시 생김(sent 캐시 때문에 바로는 안 생김). 그림 저장(full)에는 누르기 없음.
- 지워진 폰 (1.2.2): HomeShell이 앱 열 때·돌아올 때(15분에 한 번) `checkRemovedByAdmin` — `sent.{cid}`가 있는데 서버 members/{uid}가 없으면(서버에서만 읽음) 안내 후 반 고르기. 기록은 폰에 그대로.
- 사용자 관리 (1.2.4, 2026-10-26, 1.2.2 '예전 기록 돌려주기'를 옮김): 관리자 모드 맨 위 카드 → `UsersScreen`. `adminUsersProvider`가 모든 반(숨김·지난 학기 포함) members를 반마다 한 번 get(`fetchMembers`, 구독 아님, 당겨서 새로 고침) → `UserEntry`(반, 사람) 이름순·반 순서(`sortUsers`), 옆에 반 이름 배지, `nameMatches` 찾기. 누르면 `showMemberSheet`(반·마지막 올린 날·주 수): '데이터 가져와 주기' → `importCandidates`(같은 반만, 같은 이름(older) 먼저, 다른 이름은 찾아서, 빈 기록·본인 제외) 하나 고르기 → 확인(이름이 다르면 경고) → `giveBack(cid, to, [from])` = from 기록 합쳐(+안 가져간 상자) `restores/{to uid}`에 넣고 from 문서·leaders 지움(batch). 폰은 `takeRestoredRecord` → `CourseRecord.fillFrom`(빈 칸만) 저장 후 상자 삭제. '출석부에서 지우기'도 이 창. 출석부는 보기만(번호·누르기 없음). uid 번호는 어디에도 안 보임(설정 '내 번호'·이름 화면 '반장·총무가 이 이름으로 봐요' 문구도 뺌). 규칙 restores: 관리자만 쓰기, 본인·관리자 읽기·삭제. 반마다 기록 항목·주차가 달라서 다른 반 기록은 가져오지 않음.
- 반 옮기기 (2026-10-26, 1.2.8부터 바로 옮김): 사용자 관리 창 '반 옮기기' → `_CoursePicker`(visibleCoursesProvider, 지금 반 빼고 groupCourses) → 확인 → `moveMember(from, m, to, phoneCid)` batch: 새 반 members/{uid}에 사본(m+older 기록 `onlyFor(to)`, 규칙상 관리자도 members 쓰기 가능) + 옛 반 m·older 문서·leaders 삭제 + 폰이 아직 있는 반(phoneCid = 옮기기 상자가 있는 반, 없으면 from)에 `moves/{uid}` {to, record, at}. 폰 있는 반으로 되돌리면 상자 삭제(상자 기록은 restores로). 상자를 못 읽거나 못 끝내면 `takeMove`가 pending → 지워짐 확인 건너뜀(옛 반 문서가 이미 없어서). 반 선택은 폰에만 있어서 폰이 `_checkServer`에서 `takeMove`를 **checkRemovedByAdmin보다 먼저** 봄: 새 반 서버에서 fetch → (옛 반 기록 + move.record).`onlyFor(새 반)`(같은 항목·칸 id, 칸 종류에 맞는 값, 그 반 주 수까지) → 새 반 기록 빈 칸만 채워 저장 → select → `finishMove`(moves·members·leaders 내 문서 batch 삭제). 옛 반 기록은 지난 출석부로. 목록은 새 반에 바로 보이고, 창에 '그 사람 폰은 아직 OO에 있어요'(`fetchMoves`로 phoneCid, 못 읽으면 빈 목록). 규칙 moves: 관리자만 쓰기(to는 있는 다른 반), 본인·관리자 읽기·삭제. deleteStale도 moves 정리.
- 서버 사본 보관 2년: 무료 요금제라 Cloud Functions 대신 관리자 화면이 하루 한 번(`staleCleanedAt`) `deleteStale` — updatedAt 2년 지난 members(+leaders)와 at 2년 지난 restores 삭제. 원본은 폰에.
- 테마 '다크'(검정·회색, OLED 배터리) 추가. '미드나잇'은 네이비 다크.
- Play 앱 서명 키 SHA-1·SHA-256 Firebase 등록(이제 4개).
- 기기 종류 (1.2.6~1.2.x 시험 운영 때만, **1.3.0부터 끔**): `lib/core/device_kind.dart` `collectDeviceKind = false`. 올리지도, 보여 주지도, 반을 옮길 때 넣지도 않음. 서버 `members`에 남은 `device`는 그 사람이 새 앱으로 한 번 열면(올리는 내용이 달라져 다시 올림) 없어지고, 안 연 사람 것은 2년 정리 때 지워짐. privacy.html에서도 뺌. 규칙은 옛 앱 때문에 device를 계속 받음.

## 반장·총무를 출석부에서 고르기 (1.2.9, 2026-11-03)

- 이름+4자리 코드 방식 없앰(위 2026-10-25 절의 코드·`leaderAsked`·설정 '코드 넣기'·`leader_code.dart`). 관리자 '반장·총무 정하기'(반 메뉴 창·반 편집 기본 정보 카드, 같은 `LeadersForm`) = 그 반 출석부(`adminClassMembersProvider`) 사람 중 반장·총무 드롭다운, '없음' 가능, 같은 사람 두 역할 불가.
- 저장 `saveLeaders(c, chief:, treasurer:)` 한 batch: 반 문서 `leaders {chief, treasurer, chiefUid, treasurerUid}`(이름은 표시용), `leaders/{uid}` {name, role chief|treasurer, at} set, 고르지 않은 leaders 문서는 지움(서버에서 읽음). 같은 사람을 다시 고르면 권한 그대로.
- 규칙: `leaders/{uid}` 만들기·고치기는 관리자만(keys name·role·at). 1.2.8까지 스스로 만든 {name, code, at} 문서는 그대로 인정(사용자 결정 '기존 반장 유지'). `private/codes`는 안 씀(관리자만 읽기 규칙은 남김).
- 폰: `Course.leaderRole(uid, name)` — uid가 있는 반은 uid로만, 예전 반(uid 없음)은 이름으로. `leaderNamedProvider`(bool, 1.3.0부터 지금 학기 훈련 중인 반만)가 참일 때만 `leaders/{uid}` 구독. `rosterOrder` 역할 글도 같은 함수.
- 예전 반에 이름만 있고 코드를 안 넣은 사람은 관리자가 다시 골라야 함. 고르는 창이 같은 이름인 사람을 미리 고르고, 출석부에 없으면 '… 님은 출석부에 없어서 다시 골라야 해요'.
- 1.2.8 앱 호환: 이름으로 걸러 leaders 문서를 보므로 관리자가 고른 사람은 옛 앱에서도 출석부가 보임(코드 창은 안 뜸). 옛 관리자 앱으로 반을 저장하면 uid가 빠지지만 이름 판단으로 돌아가 권한은 유지.
- 출석부에서 빠질 때 `_clearLeaders`(같은 batch, 반 문서를 서버에서 읽음, 계산은 `leadersWithout`): 반 옮기기·사람 지우기·기록 잇기(`giveBack`) 모두 그 사람 역할을 반 문서에서 비우고 `leaders/{옛 uid}`를 지움. **새 폰에는 권한을 주지 않음**(1.3.0, 이름만 같은 사람이 권한을 받는 일 막기). 기록을 이은 뒤 알림의 '정하기'(`link_records.dart`)로 다시 고름. uid 없는 예전 반은 기록 잇기 때만 같은 이름 역할을 비움. `deleteStale`(2년)은 안 건드림.
- 규칙: 반 문서에 `leaders.chiefUid`가 있으면 저장할 때 chiefUid·treasurerUid가 꼭 있어야 함 → 1.2.8 관리자 앱의 반 저장·반장 저장은 거절(지정이 지워지지 않게). 관리자 폰은 1.2.9로 올려야 반 편집 가능.
- 배포 순서: 규칙 먼저 → 관리자 폰 1.2.9 → 반장·총무 고르기. 규칙 시험 66/66.
- 표 요일 칸 0 (1.2.9, 2026-11-06): 요일 칸을 하나도 안 했으면 시작된 주(`weekCountsZero` = 휴강 아님·날짜 있음·`weekStarted`)는 흐린 '0'(`p.inkSoft`), 아직 안 온 주는 빈칸. 내 체크표(주차 줄마다)·반 출석부(고른 주) 모두. `dailyCellText(value, started:)`.
- 양육국 (1.2.9, 2026-11-06): 반 문서 `leaders.staff: [{uid, name}]`(`StaffRef`, 여럿), `leaders/{uid}` role 'staff'. 반장·총무처럼 출석부 보기만. 고르기 창 아래 FilterChip(반장·총무로 고른 사람은 빠짐), 저장 버튼 '저장'. 출석부 순서는 반장 → 총무 → 나머지(양육국 포함) 가나다, 줄 아래 '양육국' 글. `_clearLeaders`가 양육국 역할도 비움(넘기지 않음). 규칙 시험 69/69.

## 강사 특별과제 점수 (1.2.10, 2026-11-08)

- 새 칸 종류 `PartType.score`('점수 (+숫자)', 값 = int 1~999, 0·빈칸 = 없음). `isDaily`는 이제 `this == days`(예전엔 choices 비었는지라 score와 겹침), `isScore`.
- 입력 `_ScoreInput`(part_inputs): 버튼 '점수 적기' / '+10' → 숫자 창(3자리, 비우면 지움), 주 시작 전엔 막힘. 표·출석부(`RecordCellView`, FittedBox)·주별 보기(`BigValue`)는 `scoreText` = '+n'. 점수 칸에 예전 ○/X/· 문자열이 있으면 그 기호로 보여 줌(`onlyFor`도 남김).
- 기본 항목 task = score(dotReason 없앰), seed.py 같이. 서버 8개 반은 `tool/dev/task_to_score.py`로 바꿈(끝나서 지움, git 기록에 있음)(items만, updateTime 조건). 옛 앱은 모르는 종류를 mark로 읽어 ○/X/·로 보임, 숫자 값은 빈칸.

## 양육국 관리 (2026-12-22)

설계와 이유: `docs/superpowers/specs/2026-12-22-nurture-team-design.md`('바뀐 결정' 절이 우선).

- 권한: 관리자(`adminEmails`) = 전부 + 받은 피드백. 양육국장 = 양육국 등록까지. 양육국원 = 등록만 빼고 전부. 구글 로그인은 두 번째 Firebase 앱 `admin`에서만 하고, 본인 체크 기록은 훈련생처럼 기본 앱의 익명 uid로 올라가요.
- 기록 고치기: 고친 값은 `members`(원본)에 쓰고, 누가·언제·고치기 전 값은 `fixes/{uid}`에 같이 둬요. `shownRecordProvider`가 폰 기록 위에 고친 칸을 겹치므로 옛 앱이 통째로 올려도 고친 값이 보여요. 고친 칸은 본인이 못 바꿔요.
- 점수(`score/logic/score_math.dart`): 다 하면 0, 안 하면 감점, 한 주 최대 −10. **그 반 `items`에 있는 칸만** 계산해요. 배점은 과정 틀(`programs/{과정}`)에서 항목·칸 id로 찾고, 틀에 없는 칸은 그 반에 둔 배점(없으면 0). 휴강·시작 전 주는 0, 이번 주의 안 적은 칸은 아직 안 빼고, 지난 주의 안 적은 칸은 빼요. 강사 특별과제는 자른 뒤 더해요.
- 총점 바꾸기: `scores/{uid}.weeks.{주차}` {score, by, at}. 있으면 계산값 대신 써요. 총점·누적 열은 이름 바로 옆. 반장·총무 화면에는 점수가 없어요.
- 검토: `reviews/{주차}`에 그때의 사람별 점수를 두고, 지금 계산과 다르면 '검토 뒤 바뀜'.
- 항목 스위치(반 편집 > 체크 항목): 끄면 `items`에서만 빠지고 기록은 남아요. 행복모임은 '행복모임'과 '행복모임 인도' 중 하나(같은 id `happy`).
- 새 폰 이어 주기: 사용자 관리의 '같은 사람인가요?'와 새로 들어온 사람의 '누군지 보기'. 자동으로 잇지 않아요.
- 공지: 제목 20자, 내용 100자, 네 줄까지(앱과 규칙이 같음). 폰 알림은 `push/`(준비는 `push/README.md`). `lib/core/push_config.dart`가 비어 있으면 알림 단추가 꺼져 있고 공지는 앱 안에서만 보여요. 쓰기는 양육국 모두, 지우기는 양육국장과 관리자만(규칙 `isDirector`).
- 엑셀: `export/data/roster_excel.dart`. 한 반은 요약 + 주마다 시트, 전체는 반마다 시트.
- 규칙 시험 467개(`tool/dev/rules_test.py`), 알림 서버 시험 `node --test push/worker.test.mjs`.
- 실제 서버 없이 보기: 에뮬레이터를 켜고 `python tool/dev/emu_setup.py`, 앱은 `--dart-define=USE_FIREBASE_EMULATOR=true`. 포트가 겹치면 환경 변수·dart-define `FIRESTORE_PORT`, `AUTH_PORT`.
- 출시 순서: 양육국·관리자 폰부터 새 앱 → 규칙 배포 → 국장 등록. 새 규칙은 숫자 비밀번호 로그인을 거절해요. 그다음 Firebase 콘솔 > Authentication > 로그인 방법에서 이메일/비밀번호를 꺼요(남의 이메일로 계정을 미리 만드는 것 막기).

## 훈련 종료와 방학 (1.3.0, 2026-12-23)

- 데이터: `config/app {semester, endedSemester, endedAt}`. 방학 = endedSemester == semester. 칸이 없으면 null이고 **0으로 읽지 않음**(0학기를 끝낸 것과 다름). 문서가 없으면 0학기, 훈련 중. 읽기는 `course/data/semester_state.dart` 한곳.
- 쓰기(`CourseRepository`): `endSemester`(문서가 없으면 만들고, 있으면 두 칸만 update), `reopenSemester`(두 칸 지움, 실행 취소도 같음). `startSemester`는 set으로 통째로 써서 방학이 저절로 끝남. 이 set을 update나 merge로 바꾸지 않기.
- 규칙: 양육국·관리자만 시작·종료·다시 열기(셋은 따로 검사). `isLeader()` = 인정 문서 있음 + 반 학기 == 지금 학기 + 안 끝남. 그래서 옛 버전 앱의 반장·총무도 방학에는 출석부를 못 읽고, 다시 열면 돌아옴. leaders 문서는 지우지 않음. 규칙이 읽는 문서는 한 번에 많아야 4개(staff, leaders, 반, config; 제한 10).
- 앱 provider: `semesterStateProvider`, `vacationProvider`(폰에 남은 값이 '훈련 중'이거나 모르면 서버 답을 1초까지만 기다림, 그 뒤와 오류는 훈련 중), `confirmedVacation`(알림을 눌렀을 때, 서버 답을 5초까지), `staffSemesterProvider`(양육국 화면용. 쓰기에 쓰는 admin 저장소를 봐서 인터넷 없이 끝내도 바로 바뀜. 그 저장소가 null이면 null 그대로. 그동안 학기 카드와 반 추가·복사를 막음: `staffSemesterUnknownProvider`. 훈련생 탭은 서버에 올라간 뒤 바뀜).
- 훈련생: `VacationView`가 '이번 주'와 '내 기록'을 대신함(반장·총무였던 사람도 같음). 인터넷 없음 줄은 3초 넘게 이어질 때만. 등록 알림을 눌러도 방학 화면만 보임.
- 양육국 탭: 방학에는 끝낸 날(`endedAt`의 한국 날짜, 아직 모르면 오늘)까지 훈련한 마지막 주(`lastHeldWeekIndex`, 휴강은 건너뜀)로 열림. 제목은 가장 늦은 반 기준 'N주차 훈련 현황'이고, 짧은 반은 자기 마지막 주에 머묾. 끝낸 날 뒤의 주는 여기서 안 보임.
- 알림 단추: `actionSnackBar`(8초, `persist: false`). Flutter는 단추가 있으면 안 사라지는 것이 기본. '실행 취소'는 화면을 나간 뒤에도 되게 `_SemesterSwitch`가 저장소·메신저를 미리 잡음.
- 줄바꿈: `app/text/keep_all.dart`(`KeepAllText`, `personName`, `courseTitle`). 숨은 글자가 들어가서 시험에서는 `find.text` 대신 `findKr`(`test/helpers/kr_finders.dart`).
- 시험용 `test/helpers/fake_firestore.dart`: 저장소가 실제로 쓰는 값을 봄(확인·인터넷 없음·권한 없음).
- 일찍 끝낸 반의 점수: 하지 않은 남은 주는 날짜가 지나면 빈칸으로 계산됨. 양육국이 반 편집에서 남은 주를 휴강으로 표시하면 빠짐.
- 출시 순서: 양육국 폰에 새 앱 설치 → 규칙 배포 → 그다음에만 '훈련 종료하기'. 규칙을 배포하기 전에는 로그인이 맞아도 서버가 거절해서 '종료하지 못했어요'가 나옴.

## 점검에서 나온 것 고침 (2026-12-23)

- 반 삭제: 사람 기록(members·moves·restores·reviews)이 있으면 막고 숨기기 안내(`hasRecords`). 반 문서만 지우면 아래 기록이 서버에 영영 남아서.
- 반을 바꾸면(`leaveCourseProvider`) 기록이 있어도 예전 반 members에서 빠짐. 단, 같은 학기일 때만(지난 학기 출석부는 그대로). 방학에는 기록이나 고친 칸이 있으면 안 빼고(마친 반 출석부에서 기록이 사라지지 않게), 빈 반만 뺌. 고친 칸·바꾼 총점·leaders는 남아서 돌아오면 이어짐.
- `moveMember`: 새 반에 본인 문서가 더 최근이면(`already`) 새 반은 그대로 두고 옛 반에서만 뺌, 상자 없음, 고친 칸도 안 옮김. 아니면 새 반에 있던 칸을 먼저로 합침.
- 반 저장(`CourseRepository.save`)은 `leaders`를 안 보냄(merge). 반장·총무는 `saveLeaders`와 `_clearLeaders`(비우기만)만 바꿈. 그래서 편집 화면을 열어 둔 사이 비운 역할도 저장으로 되살아나지 않음.
- `deleteStale`: 사본 없이 남은 fixes(updatedAt)·scores(weeks의 at)도 2년 지나면 지움. 사본이 있는 사람 것은 오래돼도 남김(지우면 폰의 고친 칸도 풀림).
- `currentCourseProvider`: 폰 사본을 먼저 보여 주고, 캐시의 '없음'은 건너뜀(웹은 캐시가 없어서 느리면 '반을 찾을 수 없어요'가 나왔음). 사본이 먼저 와도 체크 화면은 `vacationProvider`가 정해진 뒤에만 보임.
- 반 현황은 반마다 `classDataProvider(cid)`. 출석부를 보고 오면 그 반만 새로 읽음, 당기면 전부.
- 같은 이름이 둘이면 양육국 출석부 이름 아래 '같은 이름 N명', 반 카드에 안내.
- 서버 흐름 시험: `test/roster_repository_test.dart` (fake_cloud_firestore, 시험에만 씀).

## 새 사람 확인과 동명이인 (1.3.0, 2026-12-29)

- 명단 `roll/ok`는 앱 전체에 하나. **문서가 없으면 모두 확인된 것**이라 켜기 전에는 예전과 똑같음. 켜기는 `tool/dev/start_roll.py`(기본은 세어 보기만, `--create`로 만듦, 실제 서버는 `--production`도). 끄기는 콘솔에서 문서 삭제.
- 출석부는 `splitByRoll`이 확인된 폰만 남긴 **뒤에** `latestByName`으로 합침. 그래서 모르는 사람이 같은 이름을 적어도 진짜 기록을 못 가림. 못 읽으면(규칙 배포 전) null = 모두 보임.
- 확인되는 때: 확인 단추, 다른 사람, 이름 직접 정하기, 기록 이어 주기(`giveBack`), 반 옮기기(`moveMember`).
- `removeMember`(출석부에서 지우기)는 그 uid만 지움. 다른 반(숨긴 반, 지난 학기 반까지)에 문서가 없을 때만 확인도 풀고, 못 읽으면 그대로 둠. 예전처럼 같은 이름을 모두 지우지 않음. 반 옮기기는 같은 이름 예전 문서(older)를 여전히 함께 옮김.
- 내보내기(`expel`): 사본을 `out/{uid}`에 두고 members·leaders 삭제. 규칙 `isOut()`이 모든 반의 members와 피드백 쓰기를 막음. 폰의 기록은 그대로. 그 폰에도 느낌표는 그대로 보임(내보냈다고 알리지 않음).
- 정한 이름(`StaffName`)은 fixes의 name + nameFrom. 폰이 올린 이름이 nameFrom에 있을 때만 덮으므로, 옛 앱이 옛 이름을 다시 올려도 남고 본인이 다른 이름으로 바꾸면 그 이름이 보임. 새 앱은 `myNameTodoProvider`로 폰의 이름도 바꿈.
- 정한 이름과 고른 글자가 다르면 고른 글자(names의 내 칸)가 먼저(`nameStep`). 양육국이 이름을 바꾸면 내 칸도 같은 transaction에서 바뀌므로 칸이 늘 더 새것. 본인에게 물을 때는 nameFrom에서 글자 붙은 같은 이름을 뺌(`StaffName.letGo`): 안 빼면 A를 골라도 정한 이름 '김철수'로 되돌아가 끝없이 바뀜. name은 안 지움(아직 못 받은 폰이 받아야 물을 수 있음). 막는 장치로 한 번 켠 동안 저절로 바꾸기는 5번까지.
- transaction 안에서 우리 예외를 던지지 말 것: 웹에서는 다른 예외로 바뀌어 `on ScreenOutdated`가 안 맞음. 결과로 돌려주고 밖에서 던짐. 시험의 `FakeServerDb`가 웹처럼 바꿈.
- 글자 묻기: `askLetters`가 names 문서와 fixes.ask를 함께 씀. 폰은 fixes를 이미 구독하고 있어서 ask가 있을 때만 names를 한 번 읽음. 창을 닫으면 다음에 앱을 켤 때 다시 물음. 고르기는 transaction(인터넷이 없으면 실패). ask가 있는 폰은 이름이 같아도 합치지 않음(앱과 `push/worker.mjs` 둘 다).
- 이름으로 반장·총무를 정한 옛 반(uid 없음)에서 그 사람 이름은 못 바꿈('반장·총무를 먼저 다시 정해 주세요.').
- names 문서(이름이 들어 있음)는 반을 삭제할 때 함께, 아니면 2년 정리(`deleteStale`) 때 지움. 명단에서는 확인한 지 2년이 지났고 어느 반에도 문서가 없는 폰만 뺌(한 번에 20개, 규칙과 같음).
- `giveBack`은 transaction. 화면의 기록을 믿지 않고 서버에서 다시 읽음. 그사이 사람이 빠졌으면 `ScreenOutdated`. `askLetters`도 uid로 다시 읽고, 이미 고른 글자는 겹칠 때만 다시 물음.
- 묻는 중인데 이름 끝에 이미 글자가 있는 사람(옛 앱에서 직접 붙임)은, 그 글자가 혼자 것이면 다음에 글자 문서를 맞출 때(`_letters`) 고른 것으로 적음. 두 사람이 같은 글자면 그대로 둘 다 물음.
- `rename`도 바꿀 사람과 글자 문서(`picks`)에 있는 사람을 transaction 안에서 다시 읽음. 창을 연 뒤 남이 시작한 글자 묻기가 안 지워짐.
- 양육국이 이름을 바꾸거나 되돌릴 때, 묻던 사람에게 준 글자를 남이 이미 쓰거나 골랐으면(폰이 아직 안 올렸어도) 그 글자로 정하지 않고 본인에게 다시 물음. 같은 이름이 둘 생기지 않게. A와 B 맞바꾸기는 다시 안 묻고, 묻지 않은 사람에게 정해 준 이름은 그대로 정해짐.
- 이름 바꾸기는 고른 폰만. 합쳐져 숨은 예전 문서는 동명이인일 수 있어서 함께 바꾸지 않음.
- 알려진 것: 확인 전인 폰도 `user_{uid}` 푸시 토픽을 구독할 수 있음. 등록 알림 글만 가고 이름이나 기록은 없음. 공지는 예전처럼 누구나 읽음.
- 옛 앱(1.2.10, 웹 +18): 훈련생은 똑같이 씀(느낌표와 글자 창만 없음. 양육국이 '이름을 직접 정하기'로 나눠 줌). 옛 양육국 앱은 명단을 몰라 모두 보임.
- 출시 순서: 규칙 → 웹과 앱 → 푸시 워커 → 양육국 폰이 모두 새 앱인지 확인 → `start_roll.py`로 세어 보기 → `--create --production`.

## 해당 없는 항목 (2026-12-29)

- 저장: 반 문서의 `na.{주일 날짜}.{항목}.{칸}: true`. 훈련생 폰이 이미 구독하는 문서라 읽기가 늘지 않음. 옛 앱은 이 값을 모르고, 반 편집(`save`)은 merge이고 `na`를 빼고 써서 안 지워짐. 새 학기 사본에는 비움.
- 키가 주차 번호가 아니라 날짜인 까닭: 반마다 훈련 요일이 다르고 휴강으로 밀림. `naSunday`가 그 주(훈련날로 끝나는 7일)에 든 주일을 찾음. 금요기도회(`friday`)만 그 주의 금요일 + 2일: 토요일 반에서는 다른 항목보다 한 주 앞 주차. 토요일 반 마지막 금요일은 다른 반에 없는 주간이라 창에서 금요기도회만 있는 쪽으로 나옴.
- 겹치기: `CourseRecord.withNa` 한 곳. 훈련생은 `shownRecordProvider`, 양육국은 `Member.shownIn(course)`. **서버에 올리는 값은 `fixedRecordProvider`**(고친 칸까지만)라 섞이지 않음. 값은 사유 없는 'dot'이라 점수, 표, 엑셀, 출석 수가 그대로 처리함.
- 쓰기(`NaRepository`): transaction으로 모든 반을 한 번에. 서버 값과 다른 칸만 쓰고 바꾼 칸을 돌려줘서, 실행 취소는 그 칸이 아직 내가 쓴 값일 때만 되돌림. 한 반이라도 켜져 있으면 켜진 것으로 보임.
  - 저장은 항목·칸이 있는 반이면 그 주간 날짜가 없어도 적고, 보여 줄 때 날짜로 거름(나중에 날짜를 넣어도 적용됨).
  - 나중에 보이게 하거나 새로 만든 반은 안 켜져 있음(`NaWeek.partial`). 창에서 그 주간을 보고 '모든 반에 저장'을 누르면 다시 누르지 않아도 그 반까지 켜짐.
  - 15초를 넘겨 실패로 보여도 뒤늦게 저장될 수 있어서, 보내던 칸을 `onTry`로 기억했다가 저장된 것이 보이면 저장으로 알리고 실행 취소도 줌.
- 이번 주간(`currentSunday`) = 여러 반의 다음 훈련날 중 가장 이른 날의 주간(반 카드의 오늘 주와 같은 규칙). 정할 수 있는 끝(`lastSunday`) = 달력의 이번 주일 + 7일, 그사이 훈련이 없으면 그 뒤 첫 주간.
- 고르는 창은 `showAppSheet(ownHandle: true)`: 끌어서 닫기는 PopScope를 거치지 않아서 손잡이를 직접 다룸.
- 등록 알림(`push/worker.mjs`의 `isNa`)도 같은 날짜 규칙. 바꾸면 함께 고침.

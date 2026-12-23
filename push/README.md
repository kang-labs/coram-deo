# 폰 알림 서버

공지, 출석 등록 알림, 새 피드백을 폰 알림으로 보내는 작은 서버예요(Cloudflare Worker, 무료). 이 서버가 없어도 앱은 그대로 돌아가고 알림 단추만 꺼져 있어요.

- 누가 보낼 수 있는지는 `firestore.rules`가 정해요. 서버는 부른 사람의 로그인으로 Firestore를 읽어 확인해요.
- 비밀값은 `SERVICE_ACCOUNT`(FCM을 보내는 서비스 계정 키 JSON) 하나예요. git에 올리지 않고 `secrets/coram_deo/`에 둬요.
- 시험: `node --test push/worker.test.mjs`

## 처음 한 번 준비

1. **서비스 계정 키**: Google Cloud 콘솔(프로젝트 `coram-deo-biblekang`) > IAM > 서비스 계정 > 만들기. 역할은 **Firebase Cloud Messaging API 관리자** 하나만. 키 추가 > JSON을 받아 `<작업 폴더>/secrets/coram_deo/push-service-account.json`으로 둬요.
2. **서버 올리기** (이 폴더에서):
   ```powershell
   npx wrangler login
   npx wrangler deploy
   Get-Content -Raw ..\..\..\secrets\coram_deo\push-service-account.json | npx wrangler secret put SERVICE_ACCOUNT
   ```
   `deploy`가 끝나면 `https://coram-deo-push.….workers.dev` 주소가 나와요.
3. **웹(아이폰) 알림 키**: Firebase 콘솔 > 프로젝트 설정 > 클라우드 메시징 > 웹 푸시 인증서 > 키 쌍 생성.
4. `lib/core/push_config.dart`에 두 값(`pushUrl`은 끝의 `/` 없이, `webPushKey`)을 적고 앱과 웹을 다시 빌드해요. 둘 다 공개돼도 되는 값이에요.

## 주소

| 주소 | 누가 | 하는 일 |
|---|---|---|
| `/send` {id} | 양육국, 관리자 | 10분 안에 올린 공지를 전체나 고른 반에 |
| `/remind` {course, week} | 반장, 총무(훈련 중에만), 양육국 | 그 주 출석을 안 적은 사람에게. 같은 주는 1시간에 한 번 |
| `/feedback` {id} | 피드백을 보낸 본인 | 관리자에게 새 피드백이 왔다고 (내용은 안 보냄) |
| `/topics` {token, add, remove} | 웹앱 | 웹은 받을 주제를 스스로 못 골라서 대신 넣어 줘요 |

받는 주제: `all`, `course_{반}`, `user_{익명 uid}`, `admin`.
안드로이드는 앱이 주제를 스스로 골라요. 그래서 알림에는 공지 글과 "등록해 주세요"만 적고 개인 기록이나 피드백 내용은 적지 않아요.

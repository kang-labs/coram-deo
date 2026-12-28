/// 폰 알림 설정. 둘 다 공개돼도 되는 값이에요(비밀 키는 알림 서버에만 있어요).
/// 비어 있으면 알림만 꺼지고 공지는 앱 안에서 그대로 보여요. 정하는 방법: push/README.md
library;

/// 알림 서버 주소 (push/worker.mjs를 Cloudflare에 올리면 나와요)
const pushUrl = 'https://coram-deo-push.sdmem7.workers.dev';

/// 웹(아이폰) 알림 공개 키 (Firebase 콘솔 > 프로젝트 설정 > 클라우드 메시징 > 웹 푸시 인증서)
const webPushKey = 'BFk7QxrxQtCB0-Fy_A_MDxZAvW9j_MHMXfbbit_hqIrB_GmkICw6r7znH-kQ8wCNok0L3Ilp7Lbzq3y9tHzEC-w';

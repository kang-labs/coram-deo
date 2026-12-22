// 웹(아이폰 홈 화면 앱) 폰 알림. 받은 알림을 띄우고, 누르면 앱을 그 내용으로 열어요(lib/features/home/ui/home_shell.dart).
self.addEventListener('push', (e) => {
  const m = e.data?.json() ?? {};
  const n = m.notification ?? {};
  e.waitUntil(
    self.registration.showNotification(n.title ?? '하나님앞에서', {
      body: n.body,
      icon: new URL('icons/Icon-192.png', self.location).href,
      data: m.data ?? {},
      tag: n.tag ?? '',
    }),
  );
});

self.addEventListener('notificationclick', (e) => {
  e.notification.close();
  const url = new URL('./', self.location);
  for (const [k, v] of Object.entries(e.notification.data)) url.searchParams.set(k, v);
  e.waitUntil(self.clients.openWindow(url.href));
});

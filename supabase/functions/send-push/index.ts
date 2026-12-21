// Gửi Web Push cho người nhận tin nhắn / lịch hẹn và nhân viên quản trị (báo cáo, ký gửi mới, tin nhắn cần giám sát). Được gọi bởi trigger private.notify_push.
// Khóa nằm trong Vault (push_webhook_secret, vapid_private_key) và đọc qua public.push_config(); khóa công khai: VAPID_PUBLIC_KEY.
// Triển khai với verify_jwt = false (xác thực bằng header x-push-secret).
// App Android đăng ký với endpoint "fcm:<token>" và được gửi qua Firebase Cloud Messaging (HTTP v1).
// Khóa tài khoản dịch vụ Firebase (JSON) đặt trong secret FCM_SERVICE_ACCOUNT của Edge Function;
// thiếu secret này thì chỉ bỏ qua thiết bị Android, Web Push vẫn chạy như cũ.
import { createClient } from 'npm:@supabase/supabase-js@2';
import webpush from 'npm:web-push@3.6.7';

const db = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);
const VAPID_PUBLIC_KEY = Deno.env.get('VAPID_PUBLIC_KEY') ??
  'BONknq6TEe_5p3nNwQvlEnp6THk4V21XxrGkPQmij7l3pj1K1kcdNLCC59pqZ_JWsP_aRzUskO-pjUeCpuSnOhA';
let config: { webhook: string; vapid_private: string } | null = null;
async function loadConfig() {
  if (config) return config;
  const { data, error } = await db.rpc('push_config');
  if (error || !data?.webhook || !data?.vapid_private) throw new Error('push_config_missing');
  config = data;
  webpush.setVapidDetails('mailto:admin@passy.id.vn', VAPID_PUBLIC_KEY, config!.vapid_private);
  return config!;
}

// ---- Firebase Cloud Messaging (app Android) ----
type ServiceAccount = { client_email: string; private_key: string; project_id: string };
const fcmAccount: ServiceAccount | null = (() => {
  try {
    const raw = Deno.env.get('FCM_SERVICE_ACCOUNT');
    return raw ? JSON.parse(raw) as ServiceAccount : null;
  } catch {
    console.error('fcm_service_account_invalid');
    return null;
  }
})();
let fcmToken: { value: string; expires: number } | null = null;
const b64url = (data: ArrayBuffer | Uint8Array | string) => {
  const bytes = typeof data === 'string' ? new TextEncoder().encode(data) : new Uint8Array(data);
  let bin = '';
  for (const b of bytes) bin += String.fromCharCode(b);
  return btoa(bin).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
};
async function fcmAccessToken(account: ServiceAccount) {
  if (fcmToken && fcmToken.expires > Date.now() + 60_000) return fcmToken.value;
  const now = Math.floor(Date.now() / 1000);
  const unsigned = `${b64url(JSON.stringify({ alg: 'RS256', typ: 'JWT' }))}.${b64url(JSON.stringify({
    iss: account.client_email, scope: 'https://www.googleapis.com/auth/firebase.messaging',
    aud: 'https://oauth2.googleapis.com/token', iat: now, exp: now + 3600,
  }))}`;
  const pem = account.private_key.replace(/-----[^-]+-----/g, '').replace(/\s+/g, '');
  const der = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey('pkcs8', der, { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' }, false, ['sign']);
  const signature = await crypto.subtle.sign('RSASSA-PKCS1-v1_5', key, new TextEncoder().encode(unsigned));
  const res = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({ grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion: `${unsigned}.${b64url(signature)}` }),
  });
  const json = await res.json();
  if (!res.ok || !json.access_token) throw new Error(`fcm_oauth_${res.status}`);
  fcmToken = { value: json.access_token, expires: Date.now() + (json.expires_in ?? 3600) * 1000 };
  return fcmToken.value;
}
/** Returns 'sent', 'gone' (token no longer valid) or 'failed'. */
async function sendFcm(token: string, t: { title: string; body: string; thread: string }) {
  if (!fcmAccount) return 'failed';
  const access = await fcmAccessToken(fcmAccount);
  const res = await fetch(`https://fcm.googleapis.com/v1/projects/${fcmAccount.project_id}/messages:send`, {
    method: 'POST',
    headers: { Authorization: `Bearer ${access}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ message: {
      token,
      notification: { title: t.title, body: t.body },
      data: { thread: t.thread },
      android: { priority: 'high', ttl: '86400s', collapse_key: `passy-thread-${t.thread}`,
        notification: { tag: `passy-thread-${t.thread}`, color: '#FF6F32' } },
    } }),
  });
  if (res.ok) return 'sent';
  const text = (await res.text()).slice(0, 160);
  errors.push(`fcm ${res.status}:${text}`);
  return res.status === 404 || text.includes('UNREGISTERED') ? 'gone' : 'failed';
}

const clip = (text: string, n = 120) => {
  const t = text.replace(/\s+/g, ' ').trim();
  return t.length > n ? `${t.slice(0, n - 1)}…` : t;
};
const name = (p: { name?: string } | null) => p?.name?.trim() || 'Hàng xóm';
const errors: string[] = [];

async function targets(kind: string, id: string) {
  if (kind === 'message') {
    const { data: m, error: e1 } = await db.from('messages').select('body,sender_id,conversation_id').eq('id', id).maybeSingle();
    if (e1) errors.push(`message:${e1.message}`);
    if (!m) return [];
    const { data: c, error: e2 } = await db.from('conversations')
      .select('id,buyer_id,seller_id,listings(title),buyer:profiles!buyer_id(name),seller:profiles!seller_id(name)')
      .eq('id', m.conversation_id).maybeSingle();
    if (e2) errors.push(`conversation:${e2.message}`);
    if (!c) return [];
    const item = (c.listings as { title?: string } | null)?.title ?? 'Passy';
    // Tin của đội Passy (người gửi không phải người mua hay người bán): báo cho cả hai bên.
    if (m.sender_id !== c.buyer_id && m.sender_id !== c.seller_id) {
      return [c.buyer_id, c.seller_id].map((user) => ({
        user, thread: c.id, title: `Passy hỗ trợ · ${item}`, body: clip(m.body),
      }));
    }
    const fromBuyer = m.sender_id === c.buyer_id;
    const to = fromBuyer ? c.seller_id : c.buyer_id;
    const sender = fromBuyer ? c.buyer : c.seller;
    const list = [{
      user: to, thread: c.id,
      title: `${name(sender as never)} · ${item}`,
      body: clip(m.body),
    }];
    // Quản trị viên giám sát hội thoại (quyền messages.read): theo chế độ thông báo của từng người,
    // gom tối đa 1 thông báo mỗi 10 phút cho mỗi cuộc chat. Bấm vào mở đúng cuộc chat trong khu quản trị.
    const { data: monitors, error: e6 } = await db.rpc('push_chat_monitor_targets', { msg: id });
    if (e6) errors.push(`monitors:${e6.message}`);
    for (const row of (monitors ?? []) as { user_id: string }[]) {
      list.push({
        user: row.user_id, thread: `admin:threads:${c.id}`,
        title: `Tin nhắn mới · ${item}`,
        body: clip(`${name(sender as never)}: ${m.body}`),
      });
    }
    return list;
  }
  if (kind === 'report' || kind === 'consignment') {
    const isReport = kind === 'report';
    const { data: row, error: e4 } = isReport
      ? await db.from('reports').select('reporter_id,reason,listings(title)').eq('id', id).maybeSingle()
      : await db.from('consignment_requests').select('owner_id,title').eq('id', id).maybeSingle();
    if (e4) errors.push(`${kind}:${e4.message}`);
    if (!row) return [];
    const { data: ids, error: e5 } = await db.rpc('push_staff_targets', { perm: isReport ? 'reports.handle' : 'consignments.handle' });
    if (e5) errors.push(`staff:${e5.message}`);
    const author = isReport ? (row as { reporter_id: string }).reporter_id : (row as { owner_id: string }).owner_id;
    const body = isReport
      ? clip(`${(row as { listings?: { title?: string } }).listings?.title ?? 'Tin đăng'}: ${(row as { reason: string }).reason}`)
      : clip((row as { title: string }).title);
    return ((ids ?? []) as string[]).filter((user) => user !== author).map((user) => ({
      user, thread: isReport ? 'admin:reports' : 'admin:consignments',
      title: isReport ? 'Báo cáo mới cần xử lý' : 'Yêu cầu ký gửi mới', body,
    }));
  }
  const { data: a, error: e3 } = await db.from('appointments')
    .select('status,proposer_id,conversation_id,buyer_done,seller_done,conversations(buyer_id,seller_id,listings(title))')
    .eq('id', id).maybeSingle();
  if (e3) errors.push(`appointment:${e3.message}`);
  if (!a) return [];
  const c = a.conversations as unknown as { buyer_id: string; seller_id: string; listings?: { title?: string } };
  const other = a.proposer_id === c.buyer_id ? c.seller_id : c.buyer_id;
  const item = c.listings?.title ?? 'giao dịch';
  const base = { thread: a.conversation_id };
  if (a.status === 'proposed') return [{ ...base, user: other, title: 'Lịch hẹn mới', body: `Bạn có lịch hẹn mới cho “${item}”.` }];
  if (a.status === 'accepted') return [{ ...base, user: a.proposer_id, title: 'Lịch hẹn được đồng ý', body: `Lịch hẹn “${item}” đã được xác nhận.` }];
  if (a.status === 'cancelled') return [{ ...base, user: other, title: 'Lịch hẹn đã hủy', body: `Lịch hẹn “${item}” đã bị hủy.` }];
  if (a.status === 'completed') return [c.buyer_id, c.seller_id].map((user) => ({ ...base, user, title: 'Giao dịch hoàn tất', body: `“${item}” đã hoàn tất. Hãy để lại đánh giá nhé.` }));
  return [];
}

Deno.serve(async (req) => {
  const { webhook } = await loadConfig();
  if (req.headers.get('x-push-secret') !== webhook) {
    return new Response('forbidden', { status: 403 });
  }
  const { kind, id } = await req.json();
  if (!['message', 'appointment', 'report', 'consignment'].includes(kind) || typeof id !== 'string') return new Response('bad request', { status: 400 });
  let sent = 0;
  errors.length = 0;
  const list = await targets(kind, id);
  for (const t of list) {
    const { data: subs, error: subsError } = await db.from('push_subscriptions').select('id,endpoint,p256dh,auth').eq('user_id', t.user);
    if (subsError) errors.push(`subs:${subsError.message}`);
    const payload = JSON.stringify({ title: t.title, body: t.body, thread: t.thread, tag: `passy-thread-${t.thread}` });
    await Promise.all((subs ?? []).map(async (s) => {
      if (s.endpoint.startsWith('fcm:')) {
        try {
          const result = await sendFcm(s.endpoint.slice(4), t);
          if (result === 'sent') sent++;
          if (result === 'gone') await db.from('push_subscriptions').delete().eq('id', s.id);
        } catch (e) {
          errors.push(`fcm:${String(e).slice(0, 160)}`);
        }
        return;
      }
      try {
        await webpush.sendNotification({ endpoint: s.endpoint, keys: { p256dh: s.p256dh, auth: s.auth } }, payload, { TTL: 86400, urgency: 'high' });
        sent++;
      } catch (e) {
        const code = (e as { statusCode?: number }).statusCode;
        const body = String((e as { body?: unknown }).body ?? e).slice(0, 160);
        errors.push(`${code ?? 'err'}:${body}`);
        console.error('push_failed', code, body);
        if (code === 404 || code === 410) await db.from('push_subscriptions').delete().eq('id', s.id);
      }
    }));
  }
  return new Response(JSON.stringify({ sent, targets: list.length, errors }), { headers: { 'Content-Type': 'application/json' } });
});

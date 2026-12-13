// Gửi Web Push cho người nhận tin nhắn / lịch hẹn và nhân viên quản trị (báo cáo, ký gửi mới). Được gọi bởi trigger private.notify_push.
// Khóa nằm trong Vault (push_webhook_secret, vapid_private_key) và đọc qua public.push_config(); khóa công khai: VAPID_PUBLIC_KEY.
// Triển khai với verify_jwt = false (xác thực bằng header x-push-secret).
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
    const fromBuyer = m.sender_id === c.buyer_id;
    const to = fromBuyer ? c.seller_id : c.buyer_id;
    const sender = fromBuyer ? c.buyer : c.seller;
    return [{
      user: to, thread: c.id,
      title: `${name(sender as never)} · ${(c.listings as { title?: string } | null)?.title ?? 'Passy'}`,
      body: clip(m.body),
    }];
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

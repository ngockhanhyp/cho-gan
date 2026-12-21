// Đăng nhập bằng Zalo cho Passy (Supabase Auth không có sẵn Zalo).
//
// GET  /functions/v1/zalo-auth          -> { enabled, app_id }  (app_id là mã công khai)
// POST /functions/v1/zalo-auth          body { code, code_verifier }
//      -> đổi mã Zalo (Social API v4, PKCE) lấy hồ sơ id/tên/ảnh, tìm hoặc tạo tài khoản
//         Passy gắn với mã Zalo đó, rồi trả { token_hash } dùng một lần; app gọi
//         auth.verifyOTP(type: magiclink, tokenHash) để có phiên đăng nhập bình thường.
//
// Secret (Supabase > Edge Functions > Secrets): ZALO_APP_ID, ZALO_APP_SECRET.
// Thiếu một trong hai thì GET trả enabled=false và app ẩn nút Zalo.
// Triển khai với verify_jwt = false: người gọi chưa đăng nhập; mã PKCE và state
// (app tự kiểm) chống giả mạo, và mỗi IP chỉ được thử 20 lần trong 10 phút.
// Zalo không trả email, nên tài khoản dùng một địa chỉ nội bộ không nhận thư
// (zalo-<id>@zalo.passy.id.vn); Passy không bao giờ gửi thư tới địa chỉ này.
import { createClient } from 'npm:@supabase/supabase-js@2';

const APP_ID = (Deno.env.get('ZALO_APP_ID') ?? '').trim();
const APP_SECRET = (Deno.env.get('ZALO_APP_SECRET') ?? '').trim();
const enabled = /^[0-9]{5,32}$/.test(APP_ID) && APP_SECRET.length >= 8;

const db = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, {
  auth: { autoRefreshToken: false, persistSession: false },
});

const ALLOWED_ORIGINS = new Set(['https://passy.id.vn', 'https://www.passy.id.vn']);
function cors(req: Request): Record<string, string> {
  const origin = req.headers.get('origin') ?? '';
  const allowed = ALLOWED_ORIGINS.has(origin) || /^http:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/.test(origin);
  return {
    ...(allowed ? { 'Access-Control-Allow-Origin': origin } : {}),
    'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
    'Access-Control-Allow-Headers': 'authorization, apikey, content-type, x-client-info',
    'Vary': 'Origin',
  };
}
function json(req: Request, status: number, body: unknown, extra: Record<string, string> = {}) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json', 'Cache-Control': 'no-store', ...cors(req), ...extra },
  });
}
const fail = (req: Request, status: number, error: string) => json(req, status, { error });

async function sha256Hex(text: string) {
  const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text));
  return [...new Uint8Array(digest)].map((b) => b.toString(16).padStart(2, '0')).join('');
}

function clientIp(req: Request) {
  const forwarded = req.headers.get('x-forwarded-for') ?? '';
  return forwarded.split(',')[0].trim() || req.headers.get('cf-connecting-ip') || 'unknown';
}

type ZaloProfile = { id: string; name: string; picture: string | null };

async function exchangeCode(code: string, verifier: string): Promise<string> {
  const res = await fetch('https://oauth.zaloapp.com/v4/access_token', {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded', 'secret_key': APP_SECRET },
    body: new URLSearchParams({ code, app_id: APP_ID, grant_type: 'authorization_code', code_verifier: verifier }),
  });
  const data = await res.json().catch(() => ({}));
  if (!res.ok || typeof data.access_token !== 'string' || !data.access_token) {
    // Không ghi mã, token hay khóa vào log; chỉ ghi mã lỗi của Zalo.
    console.error('zalo_token_failed', res.status, data?.error ?? data?.error_name ?? '');
    throw new Error('zalo_code_rejected');
  }
  return data.access_token;
}

// Graph API của Zalo đòi appsecret_proof = HMAC-SHA256(khóa bí mật, access_token), dạng hex.
async function appSecretProof(accessToken: string) {
  const key = await crypto.subtle.importKey('raw', new TextEncoder().encode(APP_SECRET),
    { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  const mac = await crypto.subtle.sign('HMAC', key, new TextEncoder().encode(accessToken));
  return [...new Uint8Array(mac)].map((b) => b.toString(16).padStart(2, '0')).join('');
}

async function graphMe(accessToken: string, fields: string) {
  const res = await fetch(`https://graph.zalo.me/v2.0/me?fields=${fields}`, {
    headers: { 'access_token': accessToken, 'appsecret_proof': await appSecretProof(accessToken) },
  });
  const data = await res.json().catch(() => ({}));
  if (!res.ok || (data.error && data.error !== 0)) {
    console.error('zalo_graph_failed', fields, res.status, data?.error ?? '', String(data?.message ?? '').replace(/[0-9.]{7,}/g, '').slice(0, 120));
    return null;
  }
  return data;
}

// Zalo giới hạn tên và ảnh khi máy chủ gọi từ ngoài Việt Nam (máy chủ Supabase ở nước ngoài),
// nên chỉ mã id là bắt buộc; tên và ảnh lấy được thì dùng, không thì để trống.
async function fetchProfile(accessToken: string): Promise<ZaloProfile> {
  const data = await graphMe(accessToken, 'id');
  const id = data?.id == null ? '' : String(data.id);
  if (!/^[0-9]{1,32}$/.test(id)) throw new Error('zalo_profile_failed');
  const extra = await graphMe(accessToken, 'name,picture');
  const name = typeof extra?.name === 'string' ? extra.name.trim().slice(0, 80) : '';
  const picture = typeof extra?.picture?.data?.url === 'string' ? extra.picture.data.url : null;
  return { id, name, picture };
}

// Chép ảnh đại diện Zalo vào kho ảnh của Passy (chỉ khi tạo tài khoản mới).
async function copyAvatar(userId: string, url: string | null): Promise<string | null> {
  try {
    if (!url) return null;
    const parsed = new URL(url);
    const host = parsed.hostname.toLowerCase();
    if (parsed.protocol !== 'https:' || !(host.endsWith('.zadn.vn') || host.endsWith('.zalo.me') || host.endsWith('.zaloapp.com'))) return null;
    const res = await fetch(parsed, { redirect: 'error' });
    const type = (res.headers.get('content-type') ?? '').split(';')[0].trim();
    const ext = ({ 'image/jpeg': 'jpg', 'image/png': 'png', 'image/webp': 'webp' } as Record<string, string>)[type];
    if (!res.ok || !ext) return null;
    const bytes = new Uint8Array(await res.arrayBuffer());
    if (bytes.length < 100 || bytes.length > 2_000_000) return null;
    const path = `${userId}/avatar-${Date.now()}000.${ext}`;
    const { error } = await db.storage.from('listing-images').upload(path, bytes, {
      contentType: type, cacheControl: '31536000', upsert: false,
    });
    return error ? null : path;
  } catch {
    return null;
  }
}

async function findOrCreateUser(profile: ZaloProfile): Promise<{ id: string; email: string }> {
  const { data: existing, error: lookupError } = await db.rpc('zalo_identity_user', { p_zalo_id: profile.id });
  if (lookupError) throw new Error('lookup_failed');
  if (existing) {
    const { data, error } = await db.auth.admin.getUserById(existing);
    if (error || !data.user?.email) throw new Error('user_unavailable');
    if (data.user.banned_until && new Date(data.user.banned_until) > new Date()) throw new Error('user_banned');
    await db.rpc('zalo_identity_link', { p_zalo_id: profile.id, p_user: existing });
    return { id: data.user.id, email: data.user.email };
  }

  const email = `zalo-${profile.id}@zalo.passy.id.vn`;
  let created = await db.auth.admin.createUser({
    email,
    email_confirm: true,
    user_metadata: { name: profile.name || 'Thành viên Zalo', full_name: profile.name || null, passy_sign_in: 'zalo' },
    app_metadata: { zalo_id: profile.id, providers: ['zalo'] },
  });
  if (created.error) {
    // Lần đăng nhập trước có thể đã tạo tài khoản nhưng chưa kịp ghi liên kết.
    const { data: list } = await db.auth.admin.listUsers({ page: 1, perPage: 1000 });
    const found = list?.users.find((u) => u.email === email);
    if (!found) {
      console.error('zalo_create_user_failed', created.error.code ?? created.error.message);
      throw new Error('create_failed');
    }
    created = { data: { user: found }, error: null } as typeof created;
  }
  const user = created.data.user!;
  const linked = await db.rpc('zalo_identity_link', { p_zalo_id: profile.id, p_user: user.id });
  if (linked.error) throw new Error('link_failed');
  if (linked.data && linked.data !== user.id) {
    // Một lần đăng nhập khác cùng lúc đã liên kết tài khoản khác; dùng tài khoản đó.
    const { data } = await db.auth.admin.getUserById(linked.data);
    if (!data.user?.email) throw new Error('user_unavailable');
    return { id: data.user.id, email: data.user.email };
  }
  if (!user.user_metadata?.passy_avatar_path) {
    const avatar = await copyAvatar(user.id, profile.picture);
    if (avatar) {
      await db.auth.admin.updateUserById(user.id, {
        user_metadata: { ...user.user_metadata, passy_avatar_path: avatar },
      });
    }
  }
  return { id: user.id, email };
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response(null, { status: 204, headers: cors(req) });
  if (req.method === 'GET') {
    return json(req, 200, enabled ? { enabled: true, app_id: APP_ID } : { enabled: false },
      { 'Cache-Control': 'public, max-age=60' });
  }
  if (req.method !== 'POST') return fail(req, 405, 'method_not_allowed');
  if (!enabled) return fail(req, 503, 'zalo_not_configured');

  let body: { code?: unknown; code_verifier?: unknown };
  try {
    body = await req.json();
  } catch {
    return fail(req, 400, 'bad_request');
  }
  const code = typeof body.code === 'string' ? body.code.trim() : '';
  const verifier = typeof body.code_verifier === 'string' ? body.code_verifier : '';
  if (!code || code.length > 2048 || !/^[A-Za-z0-9\-._~]{43,128}$/.test(verifier)) {
    return fail(req, 400, 'bad_request');
  }

  const { data: allowed, error: throttleError } = await db.rpc('zalo_login_throttle', {
    p_ip_hash: await sha256Hex(`passy-zalo:${clientIp(req)}`),
  });
  if (throttleError) return fail(req, 500, 'server_error');
  if (!allowed) return fail(req, 429, 'too_many_attempts');

  try {
    const accessToken = await exchangeCode(code, verifier);
    const profile = await fetchProfile(accessToken);
    const user = await findOrCreateUser(profile);
    const { data, error } = await db.auth.admin.generateLink({ type: 'magiclink', email: user.email });
    const tokenHash = data?.properties?.hashed_token;
    if (error || !tokenHash) {
      console.error('zalo_link_failed', error?.code ?? error?.message ?? '');
      return fail(req, 500, 'server_error');
    }
    return json(req, 200, { token_hash: tokenHash, type: 'magiclink' });
  } catch (error) {
    const reason = error instanceof Error ? error.message : 'server_error';
    if (reason === 'zalo_code_rejected') return fail(req, 400, 'zalo_code_rejected');
    if (reason === 'user_banned') return fail(req, 403, 'user_banned');
    if (reason === 'zalo_profile_failed') return fail(req, 502, 'zalo_profile_failed');
    console.error('zalo_auth_failed', reason);
    return fail(req, 500, 'server_error');
  }
});

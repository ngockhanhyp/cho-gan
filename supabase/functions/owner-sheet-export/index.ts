// Exports an owner_data resource to a Google Sheet in the platform owner's Drive.
// Images are copied once into a separate Drive folder and linked from the sheet.
// Secrets: GOOGLE_CLIENT_ID, GOOGLE_CLIENT_SECRET, GOOGLE_REFRESH_TOKEN (scope drive.file).
import { createClient } from 'npm:@supabase/supabase-js@2';

const REPORT_FOLDER = 'Passy - Báo cáo';
const IMAGE_FOLDER = 'Passy - Ảnh';
const MAX_IMAGE_COLUMNS = 10;
const TIME_BUDGET_MS = 100_000;
const IMAGE_CONCURRENCY = 6;
const FOLDER_MIME = 'application/vnd.google-apps.folder';
const SHEET_MIME = 'application/vnd.google-apps.spreadsheet';
const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
};

const reply = (body: unknown, status = 200) => new Response(JSON.stringify(body), {
  status, headers: { ...CORS, 'Content-Type': 'application/json' },
});

const cell = (value: unknown): string =>
  value == null ? '' : typeof value === 'object' ? JSON.stringify(value) : String(value);

async function googleToken(): Promise<string> {
  const body = new URLSearchParams({
    client_id: Deno.env.get('GOOGLE_CLIENT_ID')!,
    client_secret: Deno.env.get('GOOGLE_CLIENT_SECRET')!,
    refresh_token: Deno.env.get('GOOGLE_REFRESH_TOKEN')!,
    grant_type: 'refresh_token',
  });
  const response = await fetch('https://oauth2.googleapis.com/token', { method: 'POST', body });
  const json = await response.json();
  if (!response.ok || !json.access_token) throw new Error('google_auth_failed');
  return json.access_token;
}

async function google(token: string, url: string, init: RequestInit = {}) {
  const response = await fetch(url, {
    ...init,
    headers: { Authorization: `Bearer ${token}`, ...(init.headers ?? {}) },
  });
  if (!response.ok) throw new Error(`google_${response.status}`);
  return response.json();
}

const quote = (text: string) => text.replaceAll('\\', '\\\\').replaceAll("'", "\\'");

async function ensureFolder(token: string, name: string): Promise<string> {
  const q = encodeURIComponent(`name='${quote(name)}' and mimeType='${FOLDER_MIME}' and trashed=false`);
  const found = await google(token, `https://www.googleapis.com/drive/v3/files?q=${q}&fields=files(id)&pageSize=1`);
  if (found.files?.length) return found.files[0].id;
  const created = await google(token, 'https://www.googleapis.com/drive/v3/files?fields=id', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ name, mimeType: FOLDER_MIME }),
  });
  return created.id;
}

async function listFolder(token: string, folder: string): Promise<Map<string, string>> {
  const files = new Map<string, string>();
  let pageToken = '';
  do {
    const q = encodeURIComponent(`'${folder}' in parents and trashed=false`);
    const page = await google(token,
      `https://www.googleapis.com/drive/v3/files?q=${q}&fields=nextPageToken,files(name,webViewLink)&pageSize=1000${pageToken ? `&pageToken=${pageToken}` : ''}`);
    for (const file of page.files ?? []) files.set(file.name, file.webViewLink);
    pageToken = page.nextPageToken ?? '';
  } while (pageToken);
  return files;
}

async function uploadImage(token: string, folder: string, name: string, bytes: Uint8Array, mime: string): Promise<string> {
  const boundary = `passy${crypto.randomUUID()}`;
  const meta = JSON.stringify({ name, parents: [folder] });
  const head = new TextEncoder().encode(
    `--${boundary}\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n${meta}\r\n--${boundary}\r\nContent-Type: ${mime}\r\n\r\n`);
  const tail = new TextEncoder().encode(`\r\n--${boundary}--`);
  const body = new Uint8Array(head.length + bytes.length + tail.length);
  body.set(head); body.set(bytes, head.length); body.set(tail, head.length + bytes.length);
  const created = await google(token,
    'https://www.googleapis.com/upload/drive/v3/files?uploadType=multipart&fields=webViewLink', {
      method: 'POST', headers: { 'Content-Type': `multipart/related; boundary=${boundary}` }, body,
    });
  return created.webViewLink;
}

const imageMime = (path: string) =>
  path.endsWith('.png') ? 'image/png' : path.endsWith('.webp') ? 'image/webp'
  : /\.jpe?g$/.test(path) ? 'image/jpeg' : null;

// Storage paths of images per record id, for the resources that have photos.
// Read through owner_export_media (owner-only) because service_role has no table SELECT.
async function imagePaths(caller: ReturnType<typeof createClient>, resource: string, ids: string[]) {
  const byId = new Map<string, { bucket: string; path: string }[]>();
  const bucket = resource === 'listings' ? 'listing-images' : resource === 'consignment_requests' ? 'consignment-media' : null;
  if (!bucket || !ids.length) return byId;
  const { data, error } = await caller.rpc('owner_export_media', { resource, ids });
  if (error) throw new Error(`image_lookup_failed: ${error.message}`);
  for (const row of data ?? []) {
    byId.set(row.id, (row.paths ?? [])
      .filter((path: string) => path && imageMime(path))
      .map((path: string) => ({ bucket, path })));
  }
  return byId;
}

Deno.serve(async (request) => {
  if (request.method === 'OPTIONS') return new Response('ok', { headers: CORS });
  const started = Date.now();
  try {
    if (!Deno.env.get('GOOGLE_CLIENT_ID') || !Deno.env.get('GOOGLE_CLIENT_SECRET') || !Deno.env.get('GOOGLE_REFRESH_TOKEN')) {
      return reply({ error: 'not_configured' }, 503);
    }
    const { resource, reason, title } = await request.json();
    const url = Deno.env.get('SUPABASE_URL')!;
    // The caller's own JWT runs owner_data, so the owner check and its rules apply unchanged.
    const caller = createClient(url, Deno.env.get('SUPABASE_ANON_KEY')!, {
      global: { headers: { Authorization: request.headers.get('Authorization') ?? '' } },
    });
    const { data, error } = await caller.rpc('owner_data', { resource, operation: 'export', reason });
    if (error) return reply({ error: 'forbidden', message: error.message }, error.code === '42501' ? 403 : 400);
    const columns: string[] = data.columns;
    const rows: Record<string, unknown>[] = data.rows;

    const token = await googleToken();
    const admin = createClient(url, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);
    const reportFolder = await ensureFolder(token, REPORT_FOLDER);

    // Images: copy new ones into the image folder, reuse earlier copies.
    const hasId = columns.includes('id');
    const photos = hasId ? await imagePaths(caller, resource, rows.map((row) => String(row.id))) : new Map();
    const links = new Map<string, string>();
    let uploaded = 0, pending = 0, total = 0;
    if ([...photos.values()].some((items) => items.length)) {
      const imageFolder = await ensureFolder(token, IMAGE_FOLDER);
      const existing = await listFolder(token, imageFolder);
      const todo: { bucket: string; path: string; name: string }[] = [];
      for (const items of photos.values()) {
        for (const { bucket, path } of items.slice(0, MAX_IMAGE_COLUMNS)) {
          total++;
          const name = `${bucket}_${path.replaceAll('/', '_')}`;
          const known = existing.get(name);
          if (known) links.set(`${bucket}/${path}`, known);
          else todo.push({ bucket, path, name });
        }
      }
      // Copy missing photos a few at a time; stop starting new ones when time runs out.
      let next = 0;
      const worker = async () => {
        while (next < todo.length) {
          const { bucket, path, name } = todo[next++];
          if (Date.now() - started > TIME_BUDGET_MS) { pending++; continue; }
          try {
            const file = await admin.storage.from(bucket).download(path);
            if (file.error || !file.data) { pending++; continue; }
            const link = await uploadImage(token, imageFolder, name, new Uint8Array(await file.data.arrayBuffer()), imageMime(path)!);
            links.set(`${bucket}/${path}`, link);
            uploaded++;
          } catch (error) {
            console.error('image copy failed', name, error);
            pending++;
          }
        }
      };
      await Promise.all(Array.from({ length: Math.min(IMAGE_CONCURRENCY, todo.length) }, worker));
    }

    const imageColumns = Math.min(MAX_IMAGE_COLUMNS,
      Math.max(0, ...[...photos.values()].map((items) => items.length)));
    const header = [...columns, ...Array.from({ length: imageColumns }, (_, i) => `Ảnh ${i + 1}`)];
    const data2D = [header, ...rows.map((row) => columns.map((column) => cell(row[column])))];

    const stamp = new Date().toLocaleString('sv-SE', { timeZone: 'Asia/Ho_Chi_Minh' }).slice(0, 16);
    const sheet = await google(token, 'https://www.googleapis.com/drive/v3/files?fields=id,webViewLink', {
      method: 'POST', headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ name: `${title ?? resource} - ${stamp}`, mimeType: SHEET_MIME, parents: [reportFolder] }),
    });
    const sheets = `https://sheets.googleapis.com/v4/spreadsheets/${sheet.id}`;
    const json = { 'Content-Type': 'application/json' };
    // HYPERLINK formulas need "," separators, which depend on the sheet locale; pin it to en_US.
    await google(token, `${sheets}:batchUpdate`, {
      method: 'POST', headers: json, body: JSON.stringify({ requests: [
        { updateSpreadsheetProperties: { properties: { locale: 'en_US' }, fields: 'locale' } },
      ] }),
    });
    // Data goes in RAW so a cell starting with "=" can never run as a formula.
    await google(token, `${sheets}/values/A1?valueInputOption=RAW`, {
      method: 'PUT', headers: json, body: JSON.stringify({ values: data2D }),
    });
    if (imageColumns) {
      const formulas = rows.map((row) => {
        const items = (hasId ? photos.get(String(row.id)) : null) ?? [];
        return Array.from({ length: imageColumns }, (_, i) => {
          const item = items[i];
          const link = item && links.get(`${item.bucket}/${item.path}`);
          return link ? `=HYPERLINK("${link}","Ảnh ${i + 1}")` : '';
        });
      });
      const first = columnName(columns.length);
      await google(token, `${sheets}/values/${first}2?valueInputOption=USER_ENTERED`, {
        method: 'PUT', headers: json, body: JSON.stringify({ values: formulas }),
      });
    }
    await google(token, `${sheets}:batchUpdate`, {
      method: 'POST', headers: json, body: JSON.stringify({ requests: [
        { repeatCell: { range: { sheetId: 0, startRowIndex: 0, endRowIndex: 1 },
          cell: { userEnteredFormat: { textFormat: { bold: true }, backgroundColor: { red: .95, green: .95, blue: .95 } } },
          fields: 'userEnteredFormat(textFormat,backgroundColor)' } },
        { updateSheetProperties: { properties: { sheetId: 0, gridProperties: { frozenRowCount: 1 } },
          fields: 'gridProperties.frozenRowCount' } },
        { autoResizeDimensions: { dimensions: { sheetId: 0, dimension: 'COLUMNS', startIndex: 0, endIndex: header.length } } },
      ] }),
    });
    return reply({ url: sheet.webViewLink, rows: rows.length, images: total, uploaded, pending });
  } catch (error) {
    console.error(error);
    return reply({ error: 'export_failed', message: String((error as Error).message ?? error) }, 500);
  }
});

function columnName(count: number): string { // 1-based index of the first image column
  let n = count + 1, name = '';
  while (n > 0) { name = String.fromCharCode(65 + ((n - 1) % 26)) + name; n = Math.floor((n - 1) / 26); }
  return name;
}

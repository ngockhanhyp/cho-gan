"""Publish only static files from the staging artifact. Run this script from main."""
import base64
import json
import mimetypes
import os
from pathlib import Path
from urllib.request import Request, urlopen
from uuid import uuid4

from blake3 import blake3

root = Path('site')
project = '/accounts/' + os.environ['CF_ACCOUNT_ID'] + '/pages/projects/passy-staging'
api_token = os.environ['CF_PAGES_TOKEN']
if not api_token:
    raise SystemExit('Missing Pages API token in staging-publish')


def api(path, token, payload=None, content_type='application/json'):
    if isinstance(payload, dict) or isinstance(payload, list):
        payload = json.dumps(payload).encode()
    req = Request('https://api.cloudflare.com/client/v4' + path, data=payload,
                  headers={'Authorization': 'Bearer ' + token,
                           'Content-Type': content_type})
    with urlopen(req, timeout=180) as response:
        data = json.load(response)
    if not data['success']:
        raise RuntimeError('Cloudflare operation failed')
    # Successful upload and upsert responses may omit the result entirely.
    if path in ('/pages/assets/upload', '/pages/assets/upsert-hashes'):
        return None
    return data['result']


bundle = (root / 'main.dart.js').read_bytes()
if b'efhxwiqbbmtctwjzunpw' not in bundle or b'yfqvfkmbvaaujheiivuz' in bundle:
    raise SystemExit('Refusing an unexpected backend')
manifest = {}
assets = {}
for file in root.rglob('*'):
    if file.is_symlink() or not file.resolve().is_relative_to(root.resolve()):
        raise SystemExit('Invalid artifact path')
    if not file.is_file():
        continue
    path = '/' + file.relative_to(root).as_posix()
    if path in ('/CNAME', '/_redirects', '/_routes.json') or path.startswith('/_worker.js'):
        raise SystemExit('Only static staging content is accepted')
    if path == '/_headers':
        continue
    value = base64.b64encode(file.read_bytes()).decode()
    key = blake3((value + file.suffix[1:]).encode()).hexdigest()[:32]
    manifest[path] = key
    mime = mimetypes.guess_type(file.name)[0] or 'application/octet-stream'
    assets[key] = dict(key=key, value=value, base64=True, metadata={'contentType': mime})

jwt = api(project + '/upload-token', api_token)['jwt']
missing = api('/pages/assets/check-missing', jwt, {'hashes': list(assets)})
batch = []
size = 0
for key in missing:
    batch.append(assets[key])
    size += len(assets[key]['value'])
    if size > 10000000:
        api('/pages/assets/upload', jwt, batch)
        batch, size = [], 0
if batch:
    api('/pages/assets/upload', jwt, batch)
api('/pages/assets/upsert-hashes', jwt, {'hashes': list(assets)})
if api('/pages/assets/check-missing', jwt, {'hashes': list(assets)}):
    raise RuntimeError('Incomplete asset upload')

boundary = uuid4().hex
body = bytearray()
fields = {'manifest': json.dumps(manifest), 'branch': 'staging',
          'commit_hash': os.environ['STAGING_SHA'],
          '_headers': '/*\n  X-Robots-Tag: noindex, nofollow\n  Cache-Control: no-cache\n  Referrer-Policy: strict-origin-when-cross-origin\n'}
for name, value in fields.items():
    filename = '; filename="_headers"' if name == '_headers' else ''
    body.extend(f'--{boundary}\r\nContent-Disposition: form-data; name="{name}"{filename}\r\n\r\n{value}\r\n'.encode())
body.extend(f'--{boundary}--\r\n'.encode())
print(api(project + '/deployments', api_token, bytes(body),
          'multipart/form-data; boundary=' + boundary)['url'])

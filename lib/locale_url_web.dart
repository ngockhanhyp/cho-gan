import 'dart:js_interop';

import 'package:web/web.dart' as web;

void updateLocaleUrl(String code) {
  final current = Uri.parse(web.window.location.href);
  final next = current.replace(
    queryParameters: {...current.queryParameters, 'lang': code},
  );
  web.window.history.replaceState(null, '', next.toString());
  web.window.document.documentElement?.setAttribute('lang', code);
}

void reloadPassyHome() {
  final current = Uri.parse(web.window.location.href);
  final preview = current.path.startsWith('/test/');
  final target = Uri(
    scheme: current.scheme,
    host: current.host,
    port: current.hasPort ? current.port : null,
    path: preview ? '/test/' : '/',
    queryParameters: {
      'app': '1',
      if (current.queryParameters['lang'] case final code?) 'lang': code,
    },
  );
  if (current.path == target.path && current.query == target.query) {
    if (current.hasFragment) web.window.history.replaceState(null, '', target.toString());
    web.window.location.reload();
  } else {
    web.window.location.assign(target.toString());
  }
}

/// A part of Passy that loads on demand (the admin console, donations...) did not
/// load. Almost always this tab opened before a new version was published, so
/// its parts no longer match: reload once to get the new version. Returns false
/// when a reload was already tried in the last minute, so it never loops.
bool reloadForNewBuild() {
  const key = 'passy-reload-new-build';
  final session = web.window.sessionStorage;
  final last = int.tryParse(session.getItem(key) ?? '');
  final now = DateTime.now().millisecondsSinceEpoch;
  if (last != null && now - last < 60000) return false;
  session.setItem(key, '$now');
  web.window.location.reload();
  return true;
}

void reloadPassyPage() => web.window.location.reload();

void protectPassyOAuthBack(Uri entry) {
  final callback = entry.queryParameters.containsKey('code') ||
      entry.fragment.contains('access_token=');
  final key = entry.path.startsWith('/test/') ? 'passy-test-back' : 'passy-back';
  final session = web.window.sessionStorage;
  final atRoot = entry.path == '/' || entry.path == '/test/';
  final createGuard = callback ||
      (atRoot && entry.fragment.isEmpty && session.getItem(key) != '1');
  final home = entry.replace(
    path: entry.path.startsWith('/test/') ? '/test/' : '/',
    queryParameters: {
      'app': '1',
      if (entry.queryParameters['lang'] case final code?) 'lang': code,
    },
    fragment: '',
  ).removeFragment().toString();
  final history = web.window.history;
  if (createGuard) {
    session.setItem(key, '1');
    history.replaceState('passy-oauth-home'.toJS, '', home);
    history.pushState(null, '', home);
  }
  web.window.addEventListener('popstate', ((web.Event event) {
    final state = (event as web.PopStateEvent).state;
    if (state.isA<JSString>() && (state as JSString).toDart == 'passy-oauth-home') {
      event.stopImmediatePropagation();
      history.pushState(null, '', home);
      web.window.location.reload();
    }
  }).toJS, true.toJS);
}

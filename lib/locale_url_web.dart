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

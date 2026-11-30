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
  final target = current.replace(
    path: preview ? '/test/' : '/',
    queryParameters: {
      'app': '1',
      if (current.queryParameters['lang'] case final code?) 'lang': code,
    },
    fragment: '',
  );
  if (target.toString() == web.window.location.href) {
    web.window.location.reload();
  } else {
    web.window.location.assign(target.toString());
  }
}

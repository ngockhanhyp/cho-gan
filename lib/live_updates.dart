part of 'cloud_app.dart';

/// One table that [LiveRefresh] listens to through Supabase Realtime.
/// Row-level security still decides which changes this account receives.
class LiveTable {
  const LiveTable(this.table, {this.event = PostgresChangeEvent.all, this.column, this.value});
  final String table;
  final PostgresChangeEvent event;
  final String? column;
  final Object? value;
}

/// Whether Passy is on screen. Flutter reports a hidden browser tab and an
/// app in the background through the same lifecycle states.
bool get passyVisible {
  final state = WidgetsBinding.instance.lifecycleState;
  return state == null || state == AppLifecycleState.resumed || state == AppLifecycleState.inactive;
}

/// Refreshes data when the database reports a change, instead of asking the
/// server every few seconds.
///
/// * While Realtime is connected, [refresh] runs after each change (bundled
///   for [debounce]) and once every [fallback] as a safety net.
/// * While Realtime is not connected, it runs every [offline] instead.
/// * Nothing runs while Passy is in the background or the tab is hidden; on
///   return it refreshes once and continues.
class LiveRefresh with WidgetsBindingObserver {
  LiveRefresh({
    required this.name,
    required this.refresh,
    this.tables = const [],
    this.fallback = const Duration(seconds: 60),
    this.offline = const Duration(seconds: 20),
    this.debounce = const Duration(milliseconds: 400),
    this.signedInOnly = true,
  });

  final String name;
  final Future<void> Function() refresh;
  final List<LiveTable> tables;
  final Duration fallback, offline, debounce;
  final bool signedInOnly;

  RealtimeChannel? _channel;
  String? _channelAccount;
  Timer? _poll, _pending;
  StreamSubscription<AuthState>? _auth;
  bool _started = false, _connected = false, _running = false, _again = false;
  static int _serial = 0;

  bool get connected => _connected;

  void start() {
    if (_started) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    _auth = db.auth.onAuthStateChange.listen((_) => _resume(), onError: (_) {});
    _resume();
  }

  void dispose() {
    if (!_started) return;
    _started = false;
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_auth?.cancel());
    _pause();
  }

  /// Asks for a refresh soon, bundling bursts of changes into one request.
  void poke([Duration? delay]) {
    if (!_started || !passyVisible) return;
    _pending?.cancel();
    _pending = Timer(delay ?? debounce, _run);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _resume();
    } else if (state == AppLifecycleState.hidden || state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _pause();
    }
  }

  void _resume() {
    if (!_started || !passyVisible) return;
    _subscribe();
    _schedule();
    poke(Duration.zero);
  }

  void _pause() {
    _poll?.cancel();
    _poll = null;
    _pending?.cancel();
    _pending = null;
    _unsubscribe();
  }

  void _schedule() {
    _poll?.cancel();
    if (!_started || !passyVisible) return;
    if (signedInOnly && db.auth.currentUser == null) return;
    final every = tables.isEmpty || _connected ? fallback : offline;
    _poll = Timer.periodic(every, (_) => _run());
  }

  Future<void> _run() async {
    if (!_started || !passyVisible) return;
    if (_running) {
      _again = true;
      return;
    }
    _running = true;
    try {
      await refresh();
    } catch (error, stack) {
      reportPassyError(error, stack, 'live:$name');
    } finally {
      _running = false;
      if (_again) {
        _again = false;
        poke();
      }
    }
  }

  void _subscribe() {
    final uid = db.auth.currentUser?.id;
    if (tables.isEmpty) return;
    if (_channel != null && _channelAccount == uid) return;
    _unsubscribe();
    if (signedInOnly && uid == null) return;
    _channelAccount = uid;
    final channel = db.channel('passy-$name-${++_serial}');
    for (final t in tables) {
      channel.onPostgresChanges(
        event: t.event,
        schema: 'public',
        table: t.table,
        filter: t.column == null
            ? null
            : PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: t.column!, value: t.value),
        callback: (_) => poke(),
      );
    }
    _channel = channel;
    channel.subscribe((status, error) {
      if (!identical(_channel, channel)) return;
      final now = status == RealtimeSubscribeStatus.subscribed;
      if (now == _connected) return;
      _connected = now;
      _schedule();
      // Catch up on anything missed while the connection was down.
      if (now) poke();
    });
  }

  void _unsubscribe() {
    final channel = _channel;
    _channel = null;
    _channelAccount = null;
    if (_connected) {
      _connected = false;
    }
    if (channel != null) unawaited(db.removeChannel(channel).catchError((_) => 'error'));
  }
}

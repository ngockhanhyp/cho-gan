import 'market_map_viewport.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'i18n.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:math' show Random;
import 'dart:typed_data' show BytesBuilder, Uint8List;
import 'package:http/http.dart' as http;

import 'package:flutter/foundation.dart' show TargetPlatform, ValueListenable, defaultTargetPlatform, kIsWeb, mapEquals;
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'listing_photo_stub.dart' if (dart.library.js_interop) 'listing_photo_web.dart';
import 'listing_video_stub.dart' if (dart.library.js_interop) 'listing_video_web.dart';
import 'passy_camera_stub.dart' if (dart.library.js_interop) 'passy_camera_web.dart';
import 'package:latlong2/latlong.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:shared_preferences/shared_preferences.dart';

import 'location_picker.dart';
import 'listing_url.dart';
import 'locale_url_stub.dart' if (dart.library.js_interop) 'locale_url_web.dart' show reloadPassyHome;
import 'inbox_notifications_stub.dart' if (dart.library.js_interop) 'inbox_notifications_web.dart';
import 'google_map_stub.dart' if (dart.library.js_interop) 'google_map_web.dart';
import 'social_auth.dart';
import 'owner_export_stub.dart' if (dart.library.js_interop) 'owner_export_web.dart';

import 'place_search.dart';
import 'consignment_frame_stub.dart' if (dart.library.js_interop) 'consignment_frame_web.dart';

part 'neighborhood.dart';
part 'location_trial.dart';
part 'account_privacy.dart';
part 'trust.dart';
part 'trade_preview.dart';
part 'owner_console.dart';
part 'admin_people.dart';
part 'admin_shell.dart';
part 'root_data.dart';
part 'staff_permissions.dart';
part 'owner_data.dart';
part 'owner_import.dart';
part 'community.dart';
part 'listing_edit.dart';
part 'market_map.dart';
part 'consignment.dart';
part 'consignment_intake.dart';
part 'consignment_workflow.dart';
part 'market_home.dart';
part 'account_places.dart';
part 'account_hub.dart';
part 'passy_media.dart';
part 'market_price.dart';
part 'inbox_updates.dart';
part 'chat.dart';
part 'passy_story.dart';
part 'public_story.dart';
part 'donation.dart';

const brand = Color(0xFFFF6F32);
final db = Supabase.instance.client;

/// Address that relative site links resolve against. On the web it is the page
/// itself; in the Android app there is no page, so links go to passy.id.vn.
Uri get passySiteBase => kIsWeb ? Uri.base : Uri.parse('https://passy.id.vn/');
String? authRedirectUrl() =>
    kIsWeb ? Uri.base.resolve(passyBasePath(Uri.base)).toString() : null;
String money(dynamic value) => value == 0
    ? tr('Cho tặng')
    : '${value.toString().replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+(?!\d))'), (m) => '${m[1]}.')} ${PassyLocale.current.value.languageCode == 'vi' ? 'đ' : 'VND'}';
String friendly(Object e) {
  if (e is AuthException) {
    final m = e.message.toLowerCase();
    if (m.contains('invalid login')) return 'Email hoặc mật khẩu chưa đúng.';
    if (m.contains('email not confirmed')) {
      return 'Bạn cần xác nhận email trước khi đăng nhập.';
    }
    if (m.contains('rate limit')) {
      return 'Đã gửi quá nhiều yêu cầu. Vui lòng đợi vài phút.';
    }
    if (m.contains('email address') || m.contains('sending confirmation')) {
      return 'Chưa gửi được email xác nhận. Vui lòng liên hệ quản trị để kiểm tra dịch vụ email.';
    }
    return e.message;
  }
  if (e is PostgrestException) {
    return e.code == 'P0001'
        ? e.message
        : e.code == '23505'
        ? 'Bạn đã thực hiện thao tác này rồi.'
        : e.code == '42501'
        ? 'Thao tác không được phép. Kiểm tra quyền hoặc trạng thái chặn.'
        : 'Không thể cập nhật dữ liệu. Vui lòng thử lại (${e.code}).';
  }
  return 'Không kết nối được. Kiểm tra mạng và thử lại.';
}

void notice(BuildContext context, String text, {SnackBarAction? action}) {
  final messenger = ScaffoldMessenger.of(context);
  final width = MediaQuery.sizeOf(context).width;
  final inset = ((width - 420) / 2).clamp(12.0, double.infinity);
  messenger
    ..clearSnackBars()
    ..showSnackBar(SnackBar(
      content: PassyText(text),
      behavior: SnackBarBehavior.floating,
      margin: EdgeInsets.fromLTRB(inset, 0, inset, 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      duration: Duration(seconds: action == null ? 2 : 3),
      action: action,
    ));
}

const ink = Color(0xFF1A1C20);
const muted = Color(0xFF6B7078);
const line = Color(0xFFEBECEE);
const soft = Color(0xFFF6F7F8);
const brandSoft = Color(0xFFFFF1E8);

/// Passy's own icon set (SVG, generated by tool/icons.py).
Widget emoji(String name, double size) => SvgPicture.asset(
  'assets/icons/$name.svg',
  width: size,
  height: size,
);

const categoryIcons = {
  'Tất cả': 'all',
  'Thời trang': 'tshirt',
  'Điện tử': 'laptop',
  'Gia dụng': 'pot',
  'Đồ em bé': 'all',
  'Nội thất': 'couch',
  'Sách': 'books',
  'Thể thao': 'all',
  'Khác': 'all',
};

bool listingIsGift(Map<String, dynamic> listing) =>
    listing['price'] == 0 || listing['category'] == 'Cho tặng';

String listingProductCategory(Map<String, dynamic> listing) =>
    listing['category'] == 'Cho tặng' ? 'Đồ cũ' : '${listing['category'] ?? ''}';

bool isWide(BuildContext c) => MediaQuery.sizeOf(c).width >= 900;

String timeAgo(dynamic iso) {
  final t = DateTime.tryParse('${iso ?? ''}');
  if (t == null) return '';
  final d = DateTime.now().difference(t.toLocal());
  if (d.inMinutes < 1) return tr('vừa xong');
  if (d.inMinutes < 60) return tr('${d.inMinutes} phút trước');
  if (d.inHours < 24) return tr('${d.inHours} giờ trước');
  if (d.inDays < 30) return tr('${d.inDays} ngày trước');
  return '${t.day}/${t.month}/${t.year}';
}

ThemeData appTheme() {
  final shape12 = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));
  OutlineInputBorder border(Color c, [double w = 1]) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(14),
    borderSide: BorderSide(color: c, width: w),
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(
      seedColor: brand,
      primary: brand,
      surface: Colors.white,
    ),
    scaffoldBackgroundColor: Colors.white,
    dividerTheme: const DividerThemeData(color: line, space: 1),
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.white,
      foregroundColor: ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        color: ink,
        fontSize: 18,
        fontWeight: FontWeight.w800,
      ),
      shape: Border(bottom: BorderSide(color: line)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: soft,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      labelStyle: const TextStyle(color: muted),
      floatingLabelStyle: const TextStyle(color: brand, fontWeight: FontWeight.w600),
      border: border(Colors.transparent),
      enabledBorder: border(Colors.transparent),
      focusedBorder: border(brand, 1.5),
      errorBorder: border(const Color(0xFFE5484D)),
      focusedErrorBorder: border(const Color(0xFFE5484D), 1.5),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: brand,
        foregroundColor: Colors.white,
        disabledBackgroundColor: const Color(0xFFE9E9EB),
        minimumSize: const Size(0, 52),
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
        shape: shape12,
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: ink,
        minimumSize: const Size(0, 52),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        side: const BorderSide(color: line),
        shape: shape12,
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: brand,
        shape: shape12,
        textStyle: const TextStyle(fontWeight: FontWeight.w600),
      ),
    ),
    cardTheme: CardThemeData(
      color: Colors.white,
      surfaceTintColor: Colors.white,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: line),
      ),
    ),
    chipTheme: const ChipThemeData(
      backgroundColor: Colors.white,
      side: BorderSide(color: line),
      shape: StadiumBorder(),
      labelStyle: TextStyle(color: ink, fontWeight: FontWeight.w600),
    ),
    listTileTheme: const ListTileThemeData(
      iconColor: muted,
      titleTextStyle: TextStyle(color: ink, fontSize: 15, fontWeight: FontWeight.w600),
      subtitleTextStyle: TextStyle(color: muted, fontSize: 13),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.white,
      showDragHandle: true,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: ink,
      shape: shape12,
    ),
    navigationBarTheme: const NavigationBarThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.white,
      indicatorColor: Color(0xFFFFE5D5),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: brand),
  );
}

/// Centered, width-limited page body used by every inner page.
class PageBody extends StatelessWidget {
  final List<Widget> children;
  final double maxWidth;
  final EdgeInsets? padding;
  const PageBody({
    super.key,
    required this.children,
    this.maxWidth = 720,
    this.padding,
  });
  @override
  Widget build(BuildContext c) => ListView(
    padding: EdgeInsets.zero,
    children: [
      Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: Padding(
            padding: padding ??
                EdgeInsets.symmetric(horizontal: isWide(c) ? 24 : 16, vertical: 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
          ),
        ),
      ),
    ],
  );
}

class SectionTitle extends StatelessWidget {
  final String text;
  final String? sub;
  final Widget? trailing;
  const SectionTitle(this.text, {super.key, this.sub, this.trailing});
  @override
  Widget build(BuildContext c) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              PassyText(
                text,
                style: TextStyle(
                  fontSize: isWide(c) ? 22 : 19,
                  fontWeight: FontWeight.w800,
                  color: ink,
                ),
              ),
              if (sub != null) ...[
                const SizedBox(height: 4),
                PassyText(sub!, style: const TextStyle(color: muted)),
              ],
            ],
          ),
        ),
        ?trailing,
      ],
    ),
  );
}

class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title, text;
  final Widget? action;
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.text,
    this.action,
  });
  @override
  Widget build(BuildContext c) => Container(
    padding: const EdgeInsets.symmetric(vertical: 44, horizontal: 24),
    decoration: BoxDecoration(color: soft, borderRadius: BorderRadius.circular(20)),
    child: Column(
      children: [
        Container(
          width: 72,
          height: 72,
          decoration: const BoxDecoration(color: brandSoft, shape: BoxShape.circle),
          child: Icon(icon, size: 34, color: brand),
        ),
        const SizedBox(height: 16),
        PassyText(
          title,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: ink),
        ),
        const SizedBox(height: 6),
        PassyText(text, textAlign: TextAlign.center, style: const TextStyle(color: muted, height: 1.5)),
        if (action != null) ...[const SizedBox(height: 18), action!],
      ],
    ),
  );
}

class Avatar extends StatelessWidget {
  final String name;
  final double size;
  final String? path;
  const Avatar({super.key, required this.name, this.size = 44, this.path});
  @override
  Widget build(BuildContext c) {
    if (path != null) return ClipOval(child: ListingImage(path: path!, size: size));
    final palette = [
      brand,
      const Color(0xFF2E9E6B),
      const Color(0xFF3B6FE0),
      const Color(0xFF9B5DE5),
      const Color(0xFFE2A23B),
    ];
    final letter = name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase();
    final color = palette[name.hashCode.abs() % palette.length];
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: color.withValues(alpha: 0.14), shape: BoxShape.circle),
      child: PassyText(
        letter,
        style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: size * 0.42),
      ),
    );
  }
}

class StatusBadge extends StatelessWidget {
  final String? status;
  const StatusBadge(this.status, {super.key});
  @override
  Widget build(BuildContext c) {
    final (text, color) = switch (status) {
      'sold' => ('Đã bán', ink),
      'reserved' => ('Đang hẹn', const Color(0xFF2E9E6B)),
      'hidden' => ('Đã xóa', muted),
      _ => ('Đang bán', brand),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: PassyText(text, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w700)),
    );
  }
}

class ChoGan extends StatelessWidget {
  final String? authMessage;
  const ChoGan({super.key, this.authMessage});
  @override
  Widget build(BuildContext c) => ValueListenableBuilder<Locale>(
    valueListenable: PassyLocale.current,
    builder: (c, activeLocale, _) => MaterialApp(
    title: 'Passy',
    locale: activeLocale,
    supportedLocales: const [Locale('vi'), Locale('en'), Locale('ko')],
    localizationsDelegates: const [
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    debugShowCheckedModeBanner: false,
    theme: appTheme(),
    builder: (context, child) => ColoredBox(color: Colors.white, child: child!),
    onGenerateInitialRoutes: kIsWeb && isListingAddress(browserListingRoute(Uri.base))
        ? (route) => [_listingLinkRoute(RouteSettings(name: route))]
        : null,
    onGenerateRoute: (settings) {
      if (settings.name == '/trade-preview' && kIsWeb && Uri.base.path.startsWith('/test/')) {
        return MaterialPageRoute(settings: settings, builder: (_) => const TradePreview());
      }
      if (settings.name == '/chat-preview' && kIsWeb && Uri.base.path.startsWith('/test/')) {
        return MaterialPageRoute(settings: settings, builder: (_) => const Chat.preview());
      }
      final n = settings.name ?? '';
      if (n == '/consignment-preview' && kIsWeb && Uri.base.path.startsWith('/test/')) {
        return MaterialPageRoute(settings: settings, builder: (_) => const ConsignmentRequestPage.preview());
      }
      if (n == '/donation-preview' && kIsWeb && Uri.base.path.startsWith('/test/')) {
        return MaterialPageRoute(settings: settings, builder: (_) => const DonationPage(preview: true));
      }
      if (n == '/donation-register-preview' && kIsWeb && Uri.base.path.startsWith('/test/')) {
        return MaterialPageRoute(settings: settings, builder: (_) => const DonationPage(preview: true, registerOnOpen: true));
      }
      if (n == '/donation-register' || n == '/donation') {
        return MaterialPageRoute(settings: settings, builder: (_) => DonationPage(registerOnOpen: n == '/donation-register'));
      }
      if (n == '/consignment') return MaterialPageRoute(settings: settings, builder: (_) => const ConsignmentLandingPage());
      if (n == '/admin') return MaterialPageRoute(settings: settings, builder: (_) => const AdminShell());
      if (isListingAddress(n)) return _listingLinkRoute(settings);
      return null;
    },
    home: Home(authMessage: authMessage),
  ));
}

class Home extends StatefulWidget {
  final String? authMessage;
  const Home({super.key, this.authMessage});
  @override
  State<Home> createState() => _Home();
}

class _Home extends State<Home> {
  int page = 0;
  String area = nationwideMarket, category = 'Tất cả', search = '';
  LatLng? browseCenter;
  int browseRadius = 3;
  bool wholeProvince = false;
  int refreshVersion = 0;
  String transactionFilter = 'Tất cả';
  bool availableOnly = false;
  bool passyHandledOnly = false;
  String marketSort = 'default';
  final feedScroll = ScrollController();
  final marketSearchController = TextEditingController();
  bool marketListView = false;
  bool marketViewChanged = false;
  static const marketViewPreference = 'passy.market.list-view';
  bool introductionOpen = false;
  final listingAnchor = GlobalKey();
  int accountSection = 0;
  late final inboxUpdates = InboxUpdates(this);
  final inboxRevision = ValueNotifier(0);
  List<Map<String, dynamic>> listings = [], threads = [];
  Set<String> favorites = {};
  bool loading = true;
  String? error;
  StreamSubscription<AuthState>? auth;
  Timer? staffTimer;
  String? staffAccount;
  StaffSummary staff = const StaffSummary();
  bool staffLoaded = false;
  bool staffAnnounced = false;
  int staffRequest = 0;

  Future<void> refreshStaff({bool announce = false}) async {
    final uid = db.auth.currentUser?.id;
    final version = ++staffRequest;
    if (staffAccount != uid) {
      setState(() {
        staffAccount = uid;
        staff = const StaffSummary();
        staffLoaded = false;
        staffAnnounced = false;
      });
    }
    if (uid == null) return;
    try {
      final current = await StaffSummary.load();
      if (!mounted || version != staffRequest || db.auth.currentUser?.id != uid) return;
      final newReports = current.reports && current.pendingReports > staff.pendingReports;
      final newConsignments = current.consignments && current.pendingConsignments > staff.pendingConsignments;
      final updates = [if (newReports) 'báo cáo', if (newConsignments) 'yêu cầu ký gửi'];
      setState(() {
        staff = current;
        staffLoaded = true;
      });
      setInboxBadge(inboxUpdates.unreadCount + current.total);
      if (announce && updates.isNotEmpty && staffAnnounced) {
        final message = 'Có ${updates.join(' và ')} mới cần xử lý.';
        final section = newReports && !newConsignments ? 'reports' : newConsignments && !newReports ? 'consignments' : 'overview';
        playInboxSound();
        if (ModalRoute.of(context)?.isCurrent ?? false) {
          notice(context, 'Quản trị: $message', action: SnackBarAction(
            label: 'Xem',
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => AdminShell(initial: section))),
          ));
        }
        await showInboxNotification(message, title: 'Quản trị Passy', thread: 'admin:$section');
      }
      staffAnnounced = true;
    } catch (_) {
      // Retain the latest counts through a temporary connection failure.
    }
  }

  final categories = categoryIcons.keys.toList();
  LatLng? firstVisitPosition;
  String? firstVisitArea;
  List<Map<String, dynamic>>? nearbyPreviewRows;
  int nearbyPreviewVersion = 0;
  LatLng? marketAreaPoint;
  @override
  void initState() {
    super.initState();
    if (_usesStaticFeedThumbnails) unawaited(_feedThumbnailIndex);
    unawaited(restoreMarketView());
    refresh();
    inboxUpdates.start();
    unawaited(refreshStaff());
    staffTimer = Timer.periodic(const Duration(seconds: 8), (_) => refreshStaff(announce: true));
    if (kIsWeb) WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && isWide(context)) unawaited(requestFirstVisitLocation());
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => maybeIntroducePassy());
    if (widget.authMessage != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) notice(context, widget.authMessage!);
      });
    }
    var centerAccount = db.auth.currentUser?.id;
    auth = db.auth.onAuthStateChange.listen((state) {
      if (mounted && centerAccount != db.auth.currentUser?.id) {
        centerAccount = db.auth.currentUser?.id;
        setState(() {
          browseCenter = null;
          favorites = {};
        });
      }
      refresh();
      unawaited(refreshStaff());
      if (state.event == AuthChangeEvent.signedIn) {
        WidgetsBinding.instance.addPostFrameCallback((_) => maybeIntroducePassy());
      }
      if (state.event == AuthChangeEvent.passwordRecovery) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const PasswordRecoveryPage()),
          );
        });
      }
    }, onError: (Object error) {
      if (mounted) notice(context, socialAuthErrorMessage(error));
    });
  }

  @override
  void dispose() {
    auth?.cancel();
    staffTimer?.cancel();
    inboxUpdates.dispose();
    inboxRevision.dispose();
    feedScroll.dispose();
    marketSearchController.dispose();
    super.dispose();
  }

  Future<void> refresh() async {
    final version = ++refreshVersion;
    final currentArea = area;
    final expanded = wholeProvince;
    final uid = db.auth.currentUser?.id;
    bool current() => mounted && version == refreshVersion && db.auth.currentUser?.id == uid;

    var publicRows = <Map<String, dynamic>>[];
    var ownRows = <Map<String, dynamic>>[];
    void showListings() {
      if (!current()) return;
      final merged = {for (final row in [...publicRows, ...ownRows]) row['id']: row};
      final ordered = merged.values.toList()
        ..sort((a, b) => ('${b['created_at']}').compareTo('${a['created_at']}'));
      setState(() {
        listings = ordered;
        loading = false;
        error = null;
      });
    }

    Future<void> loadAccount() async {
      if (!current()) return;
      if (uid == null) {
        if (favorites.isNotEmpty) setState(() => favorites = {});
        unawaited(inboxUpdates.load());
        return;
      }
      await Future.wait([
        inboxUpdates.load(),
        () async {
          try {
            ownRows = await db.from('listings').select('*,profiles!owner_id(name)')
                .eq('owner_id', uid).order('created_at', ascending: false);
            await _loadStagePins(ownRows);
            if (publicRows.isNotEmpty || (current() && !loading)) showListings();
          } catch (_) {
            // Account data can be retried independently of the public feed.
          }
        }(),
        () async {
          try {
            final rows = await db.from('favorites').select('listing_id').eq('user_id', uid);
            if (current()) setState(() => favorites = rows.map((row) => row['listing_id'] as String).toSet());
          } catch (_) {
            // Keep the current favorite state across a network interruption.
          }
        }(),
      ]);
    }

    try {
      final local = isListingMarketArea(currentArea) || currentArea == hanoiMarket;
      final firstBatch = !local && listings.isEmpty;
      const feedFields = 'id,owner_id,title,price,category,area,image_path,status,created_at,pickup_lat,pickup_lng,handled_by_passy';
      final latest = db.from('listings').select(feedFields)
          .order('created_at', ascending: false).order('id', ascending: false);
      if (local) {
        final province = marketProvince(currentArea);
        final labels = expanded || currentArea == hanoiMarket
            ? {...?marketAreasByProvince[province], currentArea,
                if (province == hanoiProvince) ...passyAreas}.toList()
            : [currentArea];
        final batches = await Future.wait([
          latest.limit(200),
          for (var start = 0; start < labels.length; start += 40)
            db.from('listings').select(feedFields)
                .inFilter('area', labels.skip(start).take(40).toList())
                .order('created_at', ascending: false).limit(200),
        ]);
        publicRows = batches.expand((batch) => batch).toList();
      } else if (firstBatch) {
        publicRows = await latest.limit(24);
      } else {
        publicRows = await latest.limit(200);
      }
      await _loadStagePins(publicRows);
      if (!current()) return;
      showListings();
      unawaited(refreshNearbyPreview());
      await Future.wait([
        loadAccount(),
        if (firstBatch && publicRows.length == 24)
          () async {
            try {
              final remaining = await latest.range(24, 199);
              await _loadStagePins(remaining);
              publicRows = [...publicRows, ...remaining];
              showListings();
            } catch (_) {
              // Keep the first page available if the rest fails to load.
            }
          }(),
      ]);
    } catch (e) {
      if (current()) setState(() {
        error = friendly(e);
        loading = false;
      });
    }
  }

  Future<bool> login() async {
    if (db.auth.currentUser != null) return true;
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const Login()),
    );
    if (mounted && db.auth.currentUser != null) await maybeIntroducePassy();
    return mounted && db.auth.currentUser != null;
  }

  Future<void> favorite(Map<String, dynamic> x) async {
    if (!await login()) return;
    try {
      await _setFavorite(x['id'], !favorites.contains(x['id']));
      await refresh();
    } catch (e) {
      if (mounted) notice(context, friendly(e));
    }
  }

  static const areas = passyAreas;

  Future<void> compose({bool donation = false}) async {
    if (!await login() || !mounted) return;
    final published = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            Compose(area: area, donation: donation),
      ),
    );
    if (!mounted) return;
    unawaited(refresh());
    if (published == true) await offerPassyNotifications(context,
      'Tin đã đăng. Bật thông báo để biết khi có người hỏi mua hoặc gửi lịch hẹn.');
  }

  void go(int i) {
    if (i == 2) {
      unawaited(openInbox());
      return;
    }
    setState(() => page = i);
    if (i == 3) unawaited(refreshStaff());
    refresh();
  }

  void browse(String cat) {
    marketSearchController.clear();
    setState(() {
      page = 0;
      search = '';
      category = cat == 'Cho tặng' ? 'Tất cả' : cat;
      transactionFilter = cat == 'Cho tặng' ? 'Cho tặng' : 'Tất cả';
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = listingAnchor.currentContext;
      if (target != null) {
        Scrollable.ensureVisible(target, duration: const Duration(milliseconds: 250));
      }
    });
  }

  void safetyTips() => showDialog(
    context: context,
    builder: (d) => AlertDialog(
      title: const PassyText('Giao dịch an toàn'),
      content: const PassyText(
        '• Hẹn gặp ở nơi công cộng, đông người.\n'
        '• Kiểm tra kỹ món đồ trước khi trả tiền.\n'
        '• Không chuyển khoản đặt cọc cho người lạ.\n'
        '• Không bấm link thanh toán lạ gửi qua tin nhắn.\n'
        '• Báo cáo ngay tin đăng hoặc tài khoản đáng ngờ.',
        style: TextStyle(height: 1.7),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d), child: const PassyText('Đã hiểu')),
      ],
    ),
  );

  @override
  Widget build(BuildContext c) {
    final wide = MediaQuery.sizeOf(c).width >= 900;
    final Widget content = loading
        ? const Center(child: CircularProgressIndicator())
        : error != null
        ? Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                PassyText(error!),
                TextButton(onPressed: refresh, child: const PassyText('Thử lại')),
              ],
            ),
          )
        : page == 0
        ? feed(wide)
        : page == 1
        ? Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 820),
              child: const CommunitiesPage(),
            ),
          )
        : page == 4
        ? marketplaceMapTab(wide)
        : profile();
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: PreferredSize(
        preferredSize: Size.fromHeight(wide ? 76 : 60),
        child: header(wide),
      ),
      body: content,
      floatingActionButton: !wide && page == 0
          ? FloatingActionButton.extended(
              backgroundColor: brand,
              foregroundColor: Colors.white,
              onPressed: compose,
              icon: const Icon(Icons.add),
              label: const PassyText('Đăng tin'),
            )
          : null,
      bottomNavigationBar: wide
          ? null
          : NavigationBar(
              selectedIndex: const [0, 1, 4, 2, 3].indexOf(page),
              onDestinationSelected: (index) => go(const [0, 1, 4, 2, 3][index]),
              backgroundColor: Colors.white,
              indicatorColor: const Color(0xFFFFE5D5),
              destinations: [
                NavigationDestination(
                  icon: Icon(Icons.home_outlined),
                  selectedIcon: Icon(Icons.home),
                  label: tr('Gần bạn'),
                ),
                NavigationDestination(
                  icon: Icon(Icons.apartment_outlined),
                  selectedIcon: Icon(Icons.apartment),
                  label: tr('Cộng đồng'),
                ),
                NavigationDestination(
                  icon: const Icon(Icons.map_outlined),
                  selectedIcon: const Icon(Icons.map),
                  label: tr('Bản đồ'),
                ),
                NavigationDestination(
                  icon: Badge(isLabelVisible: inboxUpdates.unreadCount > 0, label: Text('${inboxUpdates.unreadCount}'), child: const Icon(Icons.chat_bubble_outline)),
                  selectedIcon: Badge(isLabelVisible: inboxUpdates.unreadCount > 0, label: Text('${inboxUpdates.unreadCount}'), child: const Icon(Icons.chat_bubble)),
                  label: tr('Trò chuyện'),
                ),
                NavigationDestination(
                  icon: staffCountBadge(staff.total, Icon(staff.hasConsole ? Icons.manage_accounts_outlined : Icons.person_outline)),
                  selectedIcon: staffCountBadge(staff.total, Icon(staff.hasConsole ? Icons.manage_accounts : Icons.person)),
                  label: tr('Của tôi'),
                  tooltip: staff.hasConsole ? tr('Tài khoản quản trị') : null,
                ),
              ],
            ),
    );
  }

  Widget logo({double size = 34}) => InkWell(
    borderRadius: BorderRadius.circular(10),
    onTap: kIsWeb ? reloadPassyHome : () => browse('Tất cả'),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Image.asset('assets/brand/passy_mark.png', width: size, height: size),
        const SizedBox(width: 8),
        PassyText(
          'Passy',
          style: TextStyle(
            fontSize: size * 0.62,
            fontWeight: FontWeight.w900,
            color: brand,
            letterSpacing: -0.5,
          ),
        ),
      ],
    ),
  );

  Widget searchBox({bool compact = false}) => TextField(
    controller: marketSearchController,
    onChanged: (v) => setState(() {
      search = v;
      page = 0;
    }),
    decoration: InputDecoration(
      isDense: compact,
      prefixIcon: const Icon(Icons.search),
      hintText: tr(browseCenter == null ? 'Tìm món đồ ở ${displayMarketArea(area)}' : 'Tìm món đồ quanh đây'),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(999),
        borderSide: BorderSide.none,
      ),
    ),
  );

  Widget headerIcon({required String label, required IconData icon,
    required VoidCallback action, bool selected = false, int count = 0, Widget? iconWidget}) => IconButton(
      tooltip: tr(label),
      onPressed: action,
      isSelected: selected,
      style: IconButton.styleFrom(
        foregroundColor: selected ? brand : Colors.black87,
        backgroundColor: selected ? brandSoft : null,
      ),
      icon: Badge(isLabelVisible: count > 0, label: Text('$count'), child: iconWidget ?? Icon(icon)),
    );

  Widget storyShortcut() => TextButton.icon(
    onPressed: showPassyStory,
    style: TextButton.styleFrom(
      backgroundColor: const Color(0xFFF7E5E9),
      foregroundColor: const Color(0xFF482329),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
    ),
    icon: const Icon(Icons.auto_awesome_outlined, size: 17),
    label: const PassyText('Câu chuyện Passy', style: TextStyle(fontWeight: FontWeight.w700)),
  );

  Widget header(bool wide) => Container(
    decoration: const BoxDecoration(
      color: Colors.white,
      border: Border(bottom: BorderSide(color: Color(0xFFEEEEEE))),
    ),
    child: SafeArea(
      bottom: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1200),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: wide ? 24 : 12),
            child: Row(
              children: wide
                  ? [
                      logo(),
                      LanguagePicker(onChanged: () { if (mounted) setState(() {}); }),
                      const SizedBox(width: 12),
                      Expanded(child: searchBox(compact: true)),
                      const SizedBox(width: 12),
                      storyShortcut(),
                      headerIcon(label: 'Trò chuyện', icon: Icons.chat_bubble_outline,
                        action: () => go(2), selected: false, count: inboxUpdates.unreadCount),
                      headerIcon(label: db.auth.currentUser == null ? 'Đăng nhập' : staff.hasConsole ? 'Tài khoản quản trị' : 'Của tôi',
                        icon: staff.hasConsole ? Icons.manage_accounts_outlined : Icons.person_outline,
                        action: () => go(3), selected: page == 3, count: staff.total),
                      const SizedBox(width: 8),
                      FilledButton.icon(onPressed: compose, icon: const Icon(Icons.add, size: 20),
                        label: const PassyText('Đăng tin')),
                    ]
                  : [
                      logo(size: 30),
                      LanguagePicker(onChanged: () { if (mounted) setState(() {}); }),
                      const SizedBox(width: 8),
                      Expanded(child: Align(
                        alignment: Alignment.centerRight,
                        child: FittedBox(fit: BoxFit.scaleDown, child: storyShortcut()),
                      )),
                    ],
            ),
          ),
        ),
      ),
    ),
  );

  List<Map<String, dynamic>> visibleMarketRows({bool acrossAreas = false, List<Map<String, dynamic>>? source}) => refineMarketRows((source ?? listings)
        .where(
          (x) =>
              (acrossAreas || marketIncludesListing(area, x['area'] as String, wholeProvince: wholeProvince)) &&
              (category == 'Tất cả' || x['category'] == category) &&
              (transactionFilter == 'Tất cả' ||
                  (transactionFilter == 'Cho tặng'
                      ? listingIsGift(x)
                      : !listingIsGift(x))) &&
              x['title'].toString().toLowerCase().contains(
                search.toLowerCase(),
              ) &&
              x['status'] != 'hidden',
        )
        .toList());
  Widget feed(bool wide) {
    final shown = visibleMarketRows();
    final pad = wide ? 24.0 : 16.0;
    final width = MediaQuery.sizeOf(context).width;
    final gutter = pad + ((width - 1200) / 2).clamp(0.0, double.infinity);
    final resultsWidth = width - gutter * 2 - (wide ? 320 : 0);
    final results = marketResults(shown, wide, resultsWidth);
    final map = RepaintBoundary(child: nearbyMap(shown, wide: wide));
    return RefreshIndicator(
      onRefresh: refresh,
      child: CustomScrollView(
        controller: feedScroll,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(gutter, wide ? 28 : 12, gutter, 0),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!wide) ...[
                    searchBox(),
                    const SizedBox(height: 8),
                  ],
                  if (search.isEmpty) ...[
                    PassyStoryCarousel(
                      onAction: exploreChapter,
                      onPost: () => compose(),
                    ),
                    SizedBox(height: wide ? 28 : 20),
                    services(wide),
                    SizedBox(height: wide ? 28 : 20),
                  ],
                  if (search.isEmpty && transactionFilter == 'Cho tặng') ...[
                    FilledButton.icon(
                      onPressed: () => compose(donation: true),
                      icon: const Icon(Icons.add),
                      label: const PassyText('Đăng món cho tặng'),
                    ),
                    const SizedBox(height: 20),
                  ],
                  if (!wide) ...[
                    map,
                    const SizedBox(height: 20),
                  ],
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: gutter),
            sliver: wide
                ? SliverCrossAxisGroup(slivers: [
                    results,
                    SliverConstrainedCrossAxis(
                      maxExtent: 320,
                      sliver: PinnedHeaderSliver(
                        child: Padding(
                          padding: const EdgeInsets.only(left: 20),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              map,
                              const SizedBox(height: 12),
                              marketSearchSuggestions(),
                              const SizedBox(height: 16),
                              sidebar(),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ])
                : results,
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(gutter, 32, gutter, 40),
            sliver: SliverToBoxAdapter(child: wide ? null : sidebar()),
          ),
          SliverToBoxAdapter(child: footer(wide)),
          if (!wide) const SliverToBoxAdapter(child: SizedBox(height: 70)),
        ],
      ),
    );
  }

  Future<void> showPassyStory() async {
    if (!mounted) return;
    if (kIsWeb) {
      await launchUrl(Uri.base.resolve('story.html').replace(queryParameters: {'lang': PassyLocale.current.value.languageCode}), webOnlyWindowName: '_self');
      return;
    }
    if (defaultTargetPlatform == TargetPlatform.android) {
      await Navigator.push(context, MaterialPageRoute(builder: (_) => const _PublicStory()));
    } else {
      await showDialog<void>(context: context, builder: (_) => const PassyStoryTour());
    }
  }

  Future<void> maybeIntroducePassy() async {
    if (!mounted || introductionOpen) return;
    introductionOpen = true;
    final user = db.auth.currentUser;
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = user == null ? 'passy.intro.v1.welcome' : 'passy.intro.v2.${user.id}';
      if (!mounted || prefs.getBool(key) == true || db.auth.currentUser?.id != user?.id ||
          !(ModalRoute.of(context)?.isCurrent ?? false)) return;
      if (user != null && user.userMetadata?['passy_profile_v2_ready'] != true) {
        final complete = await Navigator.push<bool>(context, MaterialPageRoute(
          builder: (_) => const AccountSettingsPage(onboarding: true),
        ));
        if (!mounted || db.auth.currentUser?.id != user.id) return;
        await prefs.setBool(key, true);
        if (complete != true) return;
      } else {
        await prefs.setBool(key, true);
      }
      if (!kIsWeb && mounted) {
        await showDialog<void>(context: context, builder: (_) => const PassyStoryTour());
      }
    } finally {
      introductionOpen = false;
      if (mounted && db.auth.currentUser?.id != user?.id) {
        WidgetsBinding.instance.addPostFrameCallback((_) => maybeIntroducePassy());
        WidgetsBinding.instance.scheduleFrame();
      }
    }
  }

  void exploreChapter(int index) {
    switch (index) {
      case 0:
        browse('Tất cả');
      case 1:
        Navigator.pushNamed(context, '/consignment');
      case 2:
        if (kIsWeb) {
          unawaited(launchUrl(
            Uri.base.resolve('${passyBasePath(Uri.base)}quyen-gop/'),
            webOnlyWindowName: '_self',
          ));
        } else {
          Navigator.push(context, MaterialPageRoute(builder: (_) => const _PublicStory(donation: true)));
        }
      case 3:
        go(1);
    }
  }

  Widget services(bool wide) {
    final items = <(String, String, String, int)>[
      ('shop', 'Mua bán đồ cũ', 'Tìm món ngay gần bạn', 0),
      ('parcel', 'Ký gửi tại Passy', 'Passy bán giúp bạn', 1),
      ('gift', 'Quyên góp', 'Gửi hiện vật đến nơi cần', 2),
      ('apartments', 'Cộng đồng', 'Làm quen hàng xóm', 3),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PassyText(
          'Khám phá Passy',
          style: TextStyle(fontSize: wide ? 22 : 19, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 14),
        GridView.count(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisCount: wide ? 4 : 2,
          mainAxisSpacing: wide ? 12 : 8,
          crossAxisSpacing: wide ? 12 : 8,
          mainAxisExtent: wide ? 82 : 72,
          children: items.map((e) {
            final (icon, label, subtitle, chapter) = e;
            return Material(
              color: chapter == 0 ? soft : passyChapters[chapter].color.withValues(alpha: .53),
              borderRadius: BorderRadius.circular(18),
              child: InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: () => exploreChapter(chapter),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: wide ? 14 : 8),
                  child: Row(
                    children: [
                      emoji(icon, wide ? 57 : 44),
                      SizedBox(width: wide ? 10 : 6),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            PassyText(
                              label,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: wide ? 14 : 12,
                                fontWeight: FontWeight.w700,
                                height: 1.25,
                              ),
                            ),
                            const SizedBox(height: 3),
                            PassyText(
                              subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: muted, fontSize: wide ? 12 : 10),
                            ),
                          ],
                        ),
                      ),
                      if (wide) const Icon(Icons.chevron_right, size: 16),
                    ],
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      ],
    );
  }

  Widget listingSection(List<Map<String, dynamic>> shown, bool wide, double width) {
    final cols = wide ? (width / 210).floor().clamp(2, 4) : 2;
    final spacing = wide ? 20.0 : 12.0;
    return SliverMainAxisGroup(slivers: [
      SliverToBoxAdapter(child: KeyedSubtree(
        key: listingAnchor,
        child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: PassyText(
              search.isNotEmpty
                  ? 'Kết quả cho “$search”'
                  : transactionFilter == 'Cho tặng'
                  ? 'Đồ cho tặng quanh bạn'
                  : browseCenter != null ? 'Món đồ trong vòng $browseRadius km'
                  : area == nationwideMarket
                  ? 'Đồ cũ mới đăng toàn quốc'
                  : wholeProvince
                  ? 'Đồ cũ ở ${marketProvince(area)}'
                  : area == hanoiMarket
                  ? 'Đồ cũ mới đăng ở Hà Nội'
                  : 'Đồ cũ mới đăng ở ${displayMarketArea(area)}',
              style: TextStyle(fontSize: wide ? 22 : 19, fontWeight: FontWeight.w800),
            ),
          ),
          PassyText(
            '${shown.length} món',
            style: const TextStyle(color: Colors.black54),
          ),
        ],
      ),
      )),
      PinnedHeaderSliver(child: marketToolbar()),
      const SliverToBoxAdapter(child: SizedBox(height: 12)),
      if (loading && shown.isEmpty)
        const SliverToBoxAdapter(child: Padding(
          padding: EdgeInsets.all(24),
          child: Center(child: CircularProgressIndicator()),
        ))
      else if (shown.isEmpty)
        SliverToBoxAdapter(child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
          decoration: BoxDecoration(
            color: const Color(0xFFF7F7F8),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(
            children: [
              const Icon(Icons.storefront_outlined, size: 56, color: brand),
              const SizedBox(height: 14),
              const PassyText(
                'Chưa có món nào ở đây',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              const PassyText(
                'Hãy là người đầu tiên đăng món đồ bạn không còn dùng.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              FilledButton(onPressed: compose, child: const PassyText('Đăng tin ngay')),
            ],
          ),
        ))
      else if (marketListView)
        SliverList.builder(
          itemCount: shown.length,
          itemBuilder: (_, index) => marketRow(shown[index]),
        )
      else
        SliverGrid.builder(
          itemCount: shown.length,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: cols,
            crossAxisSpacing: spacing,
            mainAxisSpacing: wide ? 28 : 20,
            mainAxisExtent: (width - (cols - 1) * spacing) / cols + 110,
          ),
          itemBuilder: (_, index) => card(shown[index]),
        ),
    ]);
  }

  String ago(dynamic iso) {
    final t = DateTime.tryParse('${iso ?? ''}');
    if (t == null) return '';
    final d = DateTime.now().difference(t.toLocal());
    if (d.inMinutes < 1) return tr('vừa xong');
    if (d.inMinutes < 60) return tr('${d.inMinutes} phút trước');
    if (d.inHours < 24) return tr('${d.inHours} giờ trước');
    if (d.inDays < 30) return tr('${d.inDays} ngày trước');
    return '${t.day}/${t.month}/${t.year}';
  }

  Future<void> openListing(Map<String, dynamic> listing) async {
    await Navigator.push(
      context,
      _listingDetailRoute(listing),
    );
    if (mounted) await refresh();
  }

  Widget marketRow(Map<String, dynamic> listing) {
    final saved = favorites.contains(listing['id']);
    return Column(
      children: [
        InkWell(
          onTap: () => openListing(listing),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ListingImage(path: listing['image_path'] ?? '', size: 116, feedCover: true),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      MarketplaceListingTitle(
                        listing,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        [displayMarketArea('${listing['area'] ?? ''}'), if(listing['distance_km'] != null) '≈ ${listing['distance_km']} km', ago(listing['created_at'])]
                            .where((part) => part != null && part != '')
                            .join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13, color: muted),
                      ),
                      const SizedBox(height: 6),
                      Text(money(listing['price']), style: const TextStyle(fontWeight: FontWeight.w900)),
                      if (listing['status'] != 'available')
                        StatusBadge(listing['status']),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: tr(saved ? 'Bỏ lưu món đồ' : 'Lưu món đồ'),
                  onPressed: () => favorite(listing),
                  icon: Icon(
                    saved ? Icons.favorite : Icons.favorite_border,
                    color: saved ? brand : muted,
                  ),
                ),
              ],
            ),
          ),
        ),
        const Divider(height: 1),
      ],
    );
  }

  Widget card(Map<String, dynamic> x) {
    final saved = favorites.contains(x['id']);
    final status = x['status'] == 'sold'
        ? 'Đã bán'
        : x['status'] == 'reserved'
        ? 'Đang hẹn'
        : null;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => openListing(x),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Opacity(
                  opacity: status == 'Đã bán' ? 0.55 : 1,
                  child: ListingImage(path: x['image_path'] ?? '', size: double.infinity, feedCover: true),
                ),
                if (status != null)
                  Positioned(
                    left: 8,
                    top: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: status == 'Đã bán' ? Colors.black87 : const Color(0xFF2E9E6B),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: PassyText(
                        status,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                Positioned(
                  right: 6,
                  bottom: 6,
                  child: Material(
                    color: Colors.white,
                    shape: const CircleBorder(),
                    elevation: 1,
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => favorite(x),
                      child: Padding(
                        padding: const EdgeInsets.all(7),
                        child: Icon(
                          saved ? Icons.favorite : Icons.favorite_border,
                          size: 18,
                          color: saved ? brand : Colors.black54,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          MarketplaceListingTitle(
            x,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 15, height: 1.35),
          ),
          const SizedBox(height: 4),
          Text(
            money(x['price']),
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 2),
          Text(
            [displayMarketArea('${x['area'] ?? ''}'), if(x['distance_km'] != null) '≈ ${x['distance_km']} km', ago(x['created_at'])].where((s) => '${s ?? ''}'.isNotEmpty).join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 13, color: Colors.black54),
          ),
        ],
      ),
    );
  }

  Widget sideCard(String title, Widget child) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(bottom: 16),
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: const Color(0xFFF7F7F8),
      borderRadius: BorderRadius.circular(18),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PassyText(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        const SizedBox(height: 12),
        child,
      ],
    ),
  );

  Widget marketSearchSuggestions() => sideCard(
    'Gợi ý tìm kiếm',
    Wrap(
      spacing: 6,
      runSpacing: 4,
      children: [
        for (final keyword in const [
          'Bàn học', 'Ghế', 'Quạt', 'Sách', 'Xe đạp', 'Tai nghe', 'Tủ', 'Đèn',
        ])
          ActionChip(
            label: PassyText(keyword),
            onPressed: () {
              marketSearchController.text = keyword;
              setState(() {
                page = 0;
                search = keyword;
                category = 'Tất cả';
              });
              WidgetsBinding.instance.addPostFrameCallback((_) {
                final anchor = listingAnchor.currentContext;
                if (mounted && anchor != null) {
                  Scrollable.ensureVisible(anchor, duration: const Duration(milliseconds: 220));
                }
              });
            },
          ),
      ],
    ),
  );

  Widget sidebar() {
    return Column(
      children: [
        sideCard(
          'Giao dịch an toàn',
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final tip in const [
                'Gặp ở nơi công cộng, đông người',
                'Kiểm tra hàng trước khi trả tiền',
                'Không chuyển khoản đặt cọc',
                'Báo cáo tin đáng ngờ',
              ])
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      const Icon(Icons.check_circle, size: 18, color: Color(0xFF2E9E6B)),
                      const SizedBox(width: 8),
                      Expanded(child: PassyText(tip)),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget footer(bool wide) {
    Widget link(String text, VoidCallback onTap) => InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: PassyText(text, style: const TextStyle(color: Colors.black54)),
      ),
    );
    Widget col(String title, List<Widget> items) => SizedBox(
      width: 200,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PassyText(title, style: const TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          ...items,
        ],
      ),
    );
    void open(String path) => launchUrl(passySiteBase.resolve(path), webOnlyWindowName: '_self');
    return Container(
      color: const Color(0xFFF7F7F8),
      padding: EdgeInsets.symmetric(horizontal: wide ? 24 : 16, vertical: 40),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1200),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 40,
                runSpacing: 28,
                children: [
                  SizedBox(
                    width: 280,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        logo(size: 28),
                        const SizedBox(height: 12),
                        const PassyText(
                          'Chợ đồ cũ của hàng xóm. Mua bán miễn phí, gặp nhau trực tiếp.',
                          style: TextStyle(color: Colors.black54, height: 1.6),
                        ),
                      ],
                    ),
                  ),
                  col('Khám phá', [
                    link('Mua bán đồ cũ', () => browse('Tất cả')),
                    link('Quyên góp', () => exploreChapter(2)),
                    link('Cộng đồng', () => go(1)),
                    link('Về chúng tôi', showPassyStory),
                    link('Trò chuyện', () => go(2)),
                  ]),
                  col('Hỗ trợ', [
                    link('Giao dịch an toàn', safetyTips),
                    link('Điều khoản sử dụng', () => open('/terms.html')),
                    link('Chính sách quyền riêng tư', () => open('/privacy.html')),
                  ]),
                ],
              ),
              const SizedBox(height: 28),
              const Divider(color: Color(0xFFE5E5E5)),
              const SizedBox(height: 12),
              const PassyText(
                '© 2026 Passy · Dự án cộng đồng thử nghiệm tại Việt Nam',
                style: TextStyle(color: Colors.black45, fontSize: 13),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget grid(List<Map<String, dynamic>> items) => LayoutBuilder(
    builder: (_, box) {
      final cols = (box.maxWidth / 210).floor().clamp(2, 4);
      return GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: items.length,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: cols,
          crossAxisSpacing: 16,
          mainAxisSpacing: 24,
          mainAxisExtent: box.maxWidth / cols + 104,
        ),
        itemBuilder: (_, i) => card(items[i]),
      );
    },
  );

  static const inboxFields = '*,listings(title,price,image_path,description,status),'
      'buyer:profiles!buyer_id(name),seller:profiles!seller_id(name)';

  int listingInquiryCount(Object? id) => threads.where((thread) =>
      thread['listing_id'] == id &&
      thread['seller_id'] == db.auth.currentUser?.id &&
      inboxUpdates.latest.containsKey(thread['id'])).length;

  String inboxCounterpart(Map<String, dynamic> thread, String? uid) {
    final profile = thread[thread['buyer_id'] == uid ? 'seller' : 'buyer'] as Map?;
    final name = (profile?['name'] as String?)?.trim();
    return name == null || name.isEmpty ? tr('Hàng xóm') : capitalizeOpening(name);
  }

  bool inboxOpen = false;

  Future<void> openInbox({Map<String, dynamic>? listing}) async {
    if (inboxOpen) return;
    inboxOpen = true;
    String? role;
    var unreadOnly = false;
    try {
      await Navigator.push<void>(context, MaterialPageRoute<void>(
        settings: const RouteSettings(name: '/messages'),
        builder: (routeContext) => StatefulBuilder(
          builder: (_, update) => Scaffold(
            appBar: AppBar(title: PassyText(listing == null ? 'Tin nhắn' : 'Người hỏi mua')),
            body: ValueListenableBuilder<int>(
              valueListenable: inboxRevision,
              builder: (_, _, _) => inbox(
                listing: listing,
                role: role,
                unreadOnly: unreadOnly,
                onRole: (value) => update(() => role = value),
                onUnread: (value) => update(() => unreadOnly = value),
                onLogin: () async {
                  await login();
                  if (routeContext.mounted) await refresh();
                },
                onBrowse: () {
                  Navigator.pop(routeContext);
                  browse('Tất cả');
                },
                onRefresh: refresh,
              ),
            ),
          ),
        ),
      ));
    } finally {
      inboxOpen = false;
    }
  }

  Widget inbox({
    Map<String, dynamic>? listing,
    String? role,
    required bool unreadOnly,
    required ValueChanged<String?> onRole,
    required ValueChanged<bool> onUnread,
    required VoidCallback onLogin,
    required VoidCallback onBrowse,
    required VoidCallback onRefresh,
  }) {
    final uid = db.auth.currentUser?.id;
    final ordered = threads.where((thread) =>
        (listing == null || (thread['listing_id'] == listing['id'] &&
            thread['seller_id'] == uid && inboxUpdates.latest.containsKey(thread['id']))) &&
        (role == null || thread[role] == uid) &&
        (!unreadOnly || inboxUpdates.isUnread(thread['id']))).toList()..sort((a, b) => inboxUpdates.timestamp(b).compareTo(inboxUpdates.timestamp(a)));
    final groups = <Object?, List<Map<String, dynamic>>>{};
    for (final thread in ordered) {
      final key = thread['listing_id'] ?? thread['id'];
      (groups[key] ??= []).add(thread);
    }

    return PageBody(
      maxWidth: 820,
      children: [
        if (listing == null)
          const SectionTitle('Trò chuyện', sub: 'Tin nhắn với người mua và người bán')
        else
          ListTile(
            leading: ListingImage(path: listing['image_path'] ?? '', size: 48),
            title: MarketplaceListingTitle(listing),
            subtitle: StatusBadge((listings.where((row) => row['id'] == listing['id'])
                .firstOrNull ?? listing)['status'] as String?),
          ),
        if (uid != null && listing == null && inboxNotificationsAvailable)
          const InboxNotificationButton(),
        if (uid != null && threads.isNotEmpty)
          Wrap(
            spacing: 8,
            children: [
              if (listing == null)
                for (final (value, label) in <(String?, String)>[
                  (null, 'Tất cả'), ('seller_id', 'Tôi bán'), ('buyer_id', 'Tôi mua'),
                ])
                  ChoiceChip(label: PassyText(label), selected: role == value,
                      onSelected: (_) => onRole(value)),
              FilterChip(label: const PassyText('Chưa đọc'),
                  selected: unreadOnly, onSelected: onUnread),
            ],
          ),
        if (uid == null)
          EmptyState(
            icon: Icons.chat_bubble_outline_rounded,
            title: 'Đăng nhập để trò chuyện',
            text: 'Nhắn tin trực tiếp với hàng xóm để hỏi món đồ và hẹn gặp.',
            action: FilledButton(onPressed: onLogin, child: const PassyText('Đăng nhập')),
          )
        else if (ordered.isEmpty && (listing != null || threads.isNotEmpty))
          ListTile(title: PassyText(listing != null && !unreadOnly
              ? 'Chưa có người hỏi' : 'Không có cuộc trò chuyện phù hợp'))
        else if (threads.isEmpty)
          EmptyState(
            icon: Icons.forum_outlined,
            title: 'Chưa có cuộc trò chuyện nào',
            text: 'Mở món đồ bạn thích và bấm “Nhắn tin hỏi mua” để bắt đầu.',
            action: OutlinedButton(
              onPressed: onBrowse,
              child: const PassyText('Xem đồ quanh bạn'),
            ),
          )
        else
          Container(
            decoration: BoxDecoration(
              border: Border.all(color: line),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              children: [
                if (listing != null)
                  for (final (i, thread) in ordered.indexed) ...[
                    if (i > 0) const Divider(height: 1, indent: 14),
                    inboxThreadRow(thread, uid, onRefresh),
                  ]
                else
                  for (final (i, entry) in groups.entries.indexed) ...[
                    if (i > 0) const Divider(height: 1),
                    inboxListingGroup(entry.key, entry.value, uid, onRefresh),
                  ],
              ],
            ),
          ),
      ],
    );
  }

  Widget inboxListingGroup(
    Object? key,
    List<Map<String, dynamic>> group,
    String? uid,
    VoidCallback onRefresh,
  ) {
    final newest = group.first;
    final item = newest['listings'] as Map<String, dynamic>;
    final selling = newest['seller_id'] == uid;
    final total = listingInquiryCount(newest['listing_id']);
    final unread = group.where((thread) => inboxUpdates.isUnread(thread['id'])).length;
    final countLabel = selling
        ? '${total > 0 ? total : group.length} người hỏi'
        : 'Tôi mua';
    return ExpansionTile(
      key: PageStorageKey(('listing-chat', key)),
      tilePadding: const EdgeInsets.symmetric(horizontal: 14),
      childrenPadding: const EdgeInsets.only(left: 54),
      leading: InkWell(
        onTap: () => openChatListing(context, newest),
        child: ListingImage(path: item['image_path'] ?? '', size: 44),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (unread > 0) const Icon(Icons.circle, size: 9, color: brand),
          const SizedBox(width: 8),
          const Icon(Icons.expand_more, size: 19),
        ],
      ),
      title: MarketplaceListingTitle(item, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: PassyText(
        unread > 0 ? '${tr(countLabel)} · ${tr('$unread cuộc chat chưa đọc')}' : countLabel,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      children: [
        for (final (i, thread) in group.indexed) ...[
          if (i > 0) const Divider(height: 1, indent: 14),
          inboxThreadRow(thread, uid, onRefresh),
        ],
      ],
    );
  }

  Widget inboxThreadRow(
    Map<String, dynamic> t,
    String? uid,
    VoidCallback onRefresh,
  ) => InkWell(
      onTap: () async {
        inboxUpdates.markRead(t['id'] as String);
        await Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => Chat(thread: t, onRead: () => inboxUpdates.markRead(t['id'] as String),
            onMeetingRead: () => inboxUpdates.markMeetingRead(t['id'] as String))),
        );
        onRefresh();
      },
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    inboxCounterpart(t, uid),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                  ),
                  if (t['appointments'] case [final meeting, ...])
                    if (meeting['status'] == 'accepted')
                      const PassyText('Đã chốt lịch hẹn',
                          style: TextStyle(color: brand, fontSize: 12)),
                  const SizedBox(height: 3),
                  Text(
                    inboxUpdates.preview(t) ?? '${t['buyer_id'] == uid ? tr('Bạn hỏi mua') : tr('Có người hỏi mua')} · ${money(t['listings']['price'])}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: muted, fontSize: 13),
                  ),
                ],
              ),
            ),
            if (inboxUpdates.isUnread(t['id'])) const Padding(padding: EdgeInsets.only(right: 6), child: Icon(Icons.circle, color: brand, size: 9)),
            PassyText(timeAgo(inboxUpdates.timestamp(t)), style: const TextStyle(color: muted, fontSize: 12)),
            const SizedBox(width: 4),
            const Icon(Icons.chevron_right, color: Colors.black26),
          ],
        ),
      ),
    );

  Widget profile() => accountHub();
}

void openChatListing(BuildContext context, Map<String, dynamic> thread) {
  final id = thread['listing_id'] as String?;
  if (id == null) return;
  Navigator.push(context, _listingLinkRoute(RouteSettings(name: listingRoute(id))));
}

String capitalizeOpening(String text) {
  // Keep links, handles and other leading tokens intact.
  if (RegExp(r'^\s*(?:\S+://|www\.|[@#]|\S+@\S+\.)', caseSensitive: false)
      .hasMatch(text)) return text;
  var offset = 0;
  for (final rune in text.runes) {
    final letter = String.fromCharCode(rune);
    final upper = letter.toUpperCase();
    if (upper != letter.toLowerCase()) {
      return text.replaceRange(offset, offset + letter.length, upper);
    }
    offset += letter.length;
  }
  return text;
}

Widget passyHandledMark({double height = 20}) => SvgPicture.asset(
  'assets/brand/passy_handled.svg',
  width: height * 1.5,
  height: height,
  semanticsLabel: 'Xử lý bởi Passy',
);

class MarketplaceListingTitle extends StatelessWidget {
  const MarketplaceListingTitle(
    this.listing, {
    this.maxLines,
    this.overflow,
    this.style,
  });

  final Map<String, dynamic> listing;
  final int? maxLines;
  final TextOverflow? overflow;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final title = capitalizeOpening(listing['title'] as String? ?? '');
    if (listing['handled_by_passy'] != true) {
      return Text(title, maxLines: maxLines, overflow: overflow, style: style);
    }
    final titleSize = style?.fontSize ?? DefaultTextStyle.of(context).style.fontSize ?? 16;
    final badgeHeight = titleSize * 1.25;
    return Text.rich(
      TextSpan(children: [
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Padding(
            padding: EdgeInsetsDirectional.only(end: badgeHeight / 4),
            child: Tooltip(
              message: 'Xử lý bởi Passy',
              excludeFromSemantics: true,
              child: passyHandledMark(height: badgeHeight),
            ),
          ),
        ),
        TextSpan(text: title),
      ]),
      maxLines: maxLines,
      overflow: overflow,
      style: style,
    );
  }
}

// The website publishes small feed covers for older listings; the app reads the
// same files from passy.id.vn.
bool get _usesStaticFeedThumbnails => true;

Uri _feedThumbnailUrl(String name) =>
    passySiteBase.resolve('${passyBasePath(passySiteBase)}feed-thumbnails/$name');

Map<String, String> _availableFeedThumbnails = const {};

late final Future<Map<String, String>> _feedThumbnailIndex = () async {
  try {
    final response = await http.get(_feedThumbnailUrl('index.json'))
        .timeout(const Duration(seconds: 2));
    if (response.statusCode != 200) return <String, String>{};
    return _availableFeedThumbnails = Map<String, String>.from(jsonDecode(response.body) as Map);
  } catch (_) {
    return <String, String>{};
  }
}();

class ListingImage extends StatelessWidget {
  final String path;
  final double size;
  final bool feedCover;
  const ListingImage({
    super.key, required this.path, required this.size, this.feedCover = false,
  });

  Widget _placeholder() => Container(
    width: size,
    height: size,
    color: const Color(0xFFF1ECE6),
    child: const Icon(Icons.image_outlined),
  );

  Widget _image(String url, {String? fallback}) => Image.network(
    url,
    width: size,
    height: size,
    fit: BoxFit.cover,
    // Fades in over the placeholder colour instead of popping in.
    frameBuilder: (_, child, frame, synchronous) => synchronous
        ? child
        : ColoredBox(
            color: const Color(0xFFF1ECE6),
            child: AnimatedOpacity(
              opacity: frame == null ? 0 : 1,
              duration: const Duration(milliseconds: 180),
              child: child,
            ),
          ),
    errorBuilder: (_, _, _) => fallback == null ? _placeholder() : _image(fallback),
  );

  Widget _cover() {
    if (path.isEmpty) return _placeholder();
    final bucket = db.storage.from('listing-images');
    final source = bucket.getPublicUrl(path);
    // Lists, avatars and chat headers show 40 to 120 px: the 480 px square
    // cover is plenty there, and about a tenth of the full photo's size.
    final thumbnail = (feedCover || (size.isFinite && size <= 200)) && !path.contains('/avatar-');
    if (!thumbnail) return _image(source);
    if (RegExp(r'-feed-v1\.(jpg|png|webp)$').hasMatch(path)) {
      return _image(bucket.getPublicUrl('$path.feed.jpg'), fallback: source);
    }
    if (!_usesStaticFeedThumbnails) return _image(source);
    return FutureBuilder<Map<String, String>>(
      future: _feedThumbnailIndex,
      builder: (_, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) return _placeholder();
        final name = snapshot.data?[path];
        if (name == null || !RegExp(r'^[a-f0-9]{24}\.jpg$').hasMatch(name)) {
          return _image(source);
        }
        return _image(
          _feedThumbnailUrl(name).toString(),
          fallback: source,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(12),
    child: _cover(),
  );
}

class AccountSettingsPage extends StatefulWidget {
  const AccountSettingsPage({super.key, this.onboarding = false});
  final bool onboarding;

  @override
  State<AccountSettingsPage> createState() => _AccountSettingsPageState();
}

class _AccountSettingsPageState extends State<AccountSettingsPage> {
  final name = TextEditingController();
  final contactPhone = TextEditingController();
  List<SavedPlace> addresses = [];
  String? defaultAddress;
  bool uploadingAvatar = false;
  final form = GlobalKey<FormState>();
  String area = '';
  bool loading = true, saving = false;
  String? error;
  User get user => db.auth.currentUser!;

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    name.dispose();
    contactPhone.dispose();
    super.dispose();
  }

  Future<void> load() async {
    try {
      final profile = await db
          .from('profiles')
          .select('name,area')
          .eq('id', user.id)
          .maybeSingle();
      if (!mounted) return;
      name.text = '${profile?['name'] ?? user.userMetadata?['name'] ?? ''}';
      final proposed = user.userMetadata?['passy_signup_area'];
      final savedArea = widget.onboarding && proposed is String && isListingMarketArea(proposed)
          ? proposed : '${profile?['area'] ?? ''}';
      addresses = savedAccountPlaces(user);
      defaultAddress = defaultAccountPlace(user)?.id;
      contactPhone.text = '${user.userMetadata?['passy_contact_phone'] ?? ''}';
      area = defaultAccountPlace(user)?.location.area ?? (isListingMarketArea(savedArea) ? savedArea : '');
      setState(() => loading = false);
    } catch (e) {
      if (mounted) setState(() { error = friendly(e); loading = false; });
    }
  }

  Future<void> saveProfile() async {
    if (!form.currentState!.validate()) return;
    if (widget.onboarding && defaultAddress == null) {
      setState(() => error = 'Thêm và chọn một địa chỉ mặc định để đăng tin nhanh hơn.');
      return;
    }
    setState(() { saving = true; error = null; });
    try {
      final displayName = name.text.trim();
      await db.from('profiles').update({'name': displayName, 'area': area}).eq('id', user.id);
      await db.auth.updateUser(UserAttributes(data: {
        'name': displayName,
        'passy_contact_phone': contactPhone.text.replaceAll(RegExp(r'[ .()-]'), ''),
        'passy_places': [for (final address in addresses)
          {'id': address.id, 'label': address.label, 'place': encodeAccountPlace(address.location)}],
        'passy_default_place': defaultAddress,
        if (defaultAddress != null && contactPhone.text.trim().isNotEmpty) 'passy_profile_v2_ready': true,
      }));
      if (!mounted) return;
      if (widget.onboarding) {
        Navigator.pop(context, true);
        return;
      }
      notice(context, 'Đã cập nhật hồ sơ của bạn.');
      setState(() => saving = false);
    } catch (e) {
      if (mounted) setState(() { error = friendly(e); saving = false; });
    }
  }

  Future<void> editAddress([SavedPlace? existing]) async {
    final label = await showDialog<String>(context: context, builder: (_) => AddressLabelDialog(initial: existing?.label ?? ''));
    if (!mounted || label == null) return;
    final place = await selectAccountPlace(context, title: 'Chọn vị trí $label',
      currentArea: existing?.location.area ?? area, initial: existing?.location.point);
    if (!mounted || place == null) return;
    setState(() {
      final id = existing?.id ?? DateTime.now().microsecondsSinceEpoch.toString();
      final replacement = (id: id, label: label, location: place);
      final index = addresses.indexWhere((address) => address.id == id);
      if (index == -1) { addresses.add(replacement); } else { addresses[index] = replacement; }
      defaultAddress ??= id;
      if (defaultAddress == id) area = place.area;
    });
  }

  Future<void> changeAvatar() async {
    final account = user.id;
    setState(() => uploadingAvatar = true);
    String? uploaded;
    try {
      final picked = await pickMixedPassyMedia(limit: 1, imagesOnly: true, edge: passyAvatarEdge);
      if (!mounted || db.auth.currentUser?.id != account) return;
      if (picked.files.isEmpty) {
        if (picked.notice != null) notice(context, picked.notice!);
        return;
      }
      final photo = picked.files.first;
      final path = '$account/avatar-${DateTime.now().microsecondsSinceEpoch}.${passyImageExtension(photo.mime)}';
      final previous = avatarPath(user);
      final bucket = db.storage.from('listing-images');
      await bucket.uploadBinary(path, photo.bytes, fileOptions: passyUploadOptions(photo.mime));
      uploaded = path;
      await db.auth.updateUser(UserAttributes(data: {'passy_avatar_path': path}));
      uploaded = null;
      if (previous != null) {
        try { await bucket.remove([previous]); } catch (_) {}
      }
      if (mounted) notice(context, 'Đã đổi ảnh đại diện.');
    } catch (e) {
      if (uploaded != null) {
        try { await db.storage.from('listing-images').remove([uploaded]); } catch (_) {}
      }
      if (mounted) notice(context, friendly(e));
    } finally {
      if (mounted) setState(() => uploadingAvatar = false);
    }
  }

  Future<void> changePassword() async {
    final password = TextEditingController();
    final confirm = TextEditingController();
    final key = GlobalKey<FormState>();
    var busy = false;
    String? message;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, refreshDialog) => AlertDialog(
          title: const PassyText('Đổi mật khẩu'),
          content: Form(
            key: key,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const PassyText('Dùng mật khẩu dài ít nhất 8 ký tự và không dùng lại mật khẩu ở nơi khác.'),
                const SizedBox(height: 16),
                TextFormField(
                  controller: password,
                  obscureText: true,
                  decoration:  InputDecoration(labelText: tr('Mật khẩu mới')),
                  validator: (value) => value == null || value.length < 8 ? tr('Cần ít nhất 8 ký tự') : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: confirm,
                  obscureText: true,
                  decoration:  InputDecoration(labelText: tr('Nhập lại mật khẩu mới')),
                  validator: (value) => value != password.text ? tr('Mật khẩu chưa khớp') : null,
                ),
                if (message != null) Padding(padding: const EdgeInsets.only(top: 12), child: PassyText(message!, style: const TextStyle(color: Colors.red))),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: busy ? null : () => Navigator.pop(dialogContext), child: const PassyText('Hủy')),
            FilledButton(
              onPressed: busy ? null : () async {
                if (!key.currentState!.validate()) return;
                refreshDialog(() => busy = true);
                try {
                  await db.auth.updateUser(UserAttributes(password: password.text));
                  if (dialogContext.mounted) Navigator.pop(dialogContext);
                  if (mounted) notice(this.context, 'Mật khẩu đã được cập nhật.');
                } catch (e) {
                  refreshDialog(() { message = friendly(e); busy = false; });
                }
              },
              child: PassyText(busy ? 'Đang cập nhật…' : 'Cập nhật'),
            ),
          ],
        ),
      ),
    );
    password.dispose();
    confirm.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final providers = (user.appMetadata['providers'] as List?)?.whereType<String>().toList() ?? const <String>[];
    final joined = DateTime.tryParse(user.createdAt)?.toLocal();
    return Scaffold(
      appBar: AppBar(
        title: PassyText(widget.onboarding ? 'Hoàn thiện hồ sơ Passy' : 'Tài khoản của tôi'),
        actions: [if (widget.onboarding) TextButton(onPressed: saving ? null : () => Navigator.pop(context), child: const PassyText('Để sau'))],
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : PageBody(
              maxWidth: 720,
              children: [
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(color: brandSoft, borderRadius: BorderRadius.circular(18)),
                  child: Row(children: [
                    Avatar(name: name.text.isEmpty ? 'Hàng xóm' : name.text, size: 58, path: avatarPath(user)),
                    const SizedBox(width: 14),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      PassyText(name.text.isEmpty ? 'Hàng xóm' : name.text, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 4),
                      PassyText(user.email ?? 'Tài khoản liên kết', style: const TextStyle(color: muted)),
                    ])),
                    Icon(user.emailConfirmedAt != null ? Icons.verified : Icons.info_outline, color: user.emailConfirmedAt != null ? Colors.green : muted),
                  ]),
                ),
                const SizedBox(height: 24),
                Align(alignment: Alignment.centerLeft, child: TextButton.icon(
                  onPressed: uploadingAvatar || saving ? null : changeAvatar,
                  icon: const Icon(Icons.photo_camera_outlined), label: const Text('Đổi ảnh đại diện'))),
                const SectionTitle('Hồ sơ công khai'),
                Form(
                  key: form,
                  child: Column(children: [
                    TextFormField(
                      controller: name,
                      maxLength: 80,
                      decoration:  InputDecoration(labelText: tr('Tên hiển thị'), helperText: tr('Tên này xuất hiện trên hồ sơ và tin đăng của bạn.')),
                      validator: (value) => value == null || value.trim().length < 2 ? tr('Tên cần ít nhất 2 ký tự') : null,
                    ),
                    const SizedBox(height: 12),
                    const SectionTitle('Thông tin liên hệ'),
                    TextFormField(
                      controller: contactPhone, enabled: !saving, keyboardType: TextInputType.phone, maxLength: 20,
                      decoration: const InputDecoration(labelText: 'Số điện thoại liên lạc',
                        helperText: 'Chỉ lưu trong tài khoản. Số này chưa được xác minh qua SMS.'),
                      validator: (value) {
                        final phone = (value ?? '').replaceAll(RegExp(r'[ .()-]'), '');
                        if (phone.isEmpty && !widget.onboarding) return null;
                        return RegExp(r'^(0[35789][0-9]{8}|[+]84[35789][0-9]{8})$').hasMatch(phone)
                            ? null : 'Nhập số di động Việt Nam hợp lệ';
                      },
                    ),
                    const SizedBox(height: 16),
                    const SectionTitle('Địa chỉ của tôi'),
                    for (final place in addresses)
                      ListTile(
                        leading: Icon(place.id == defaultAddress ? Icons.star : Icons.place_outlined),
                        title: Text(place.label),
                        subtitle: Text(place.id == defaultAddress ? '${displayMarketArea(place.location.area)} · Mặc định' : displayMarketArea(place.location.area)),
                        onTap: saving ? null : () => editAddress(place),
                        trailing: PopupMenuButton<String>(
                          enabled: !saving,
                          onSelected: (choice) => setState(() {
                            if (choice == 'default') {
                              defaultAddress = place.id;
                              area = place.location.area;
                            } else {
                              addresses.removeWhere((address) => address.id == place.id);
                              if (defaultAddress == place.id) {
                                defaultAddress = addresses.firstOrNull?.id;
                                area = addresses.firstOrNull?.location.area ?? '';
                              }
                            }
                          }),
                          itemBuilder: (_) => const [
                            PopupMenuItem(value: 'default', child: Text('Đặt địa chỉ mặc định')),
                            PopupMenuItem(value: 'remove', child: Text('Xóa địa chỉ')),
                          ],
                        ),
                      ),
                    TextButton.icon(onPressed: saving ? null : () => editAddress(),
                      icon: const Icon(Icons.add_location_alt_outlined), label: const Text('Thêm địa chỉ')),
                    Align(alignment: Alignment.centerRight, child: FilledButton.icon(onPressed: saving ? null : saveProfile, icon: const Icon(Icons.save_outlined), label: PassyText(saving ? 'Đang lưu…' : 'Lưu hồ sơ'))),
                  ]),
                ),
                if (error != null) Padding(padding: const EdgeInsets.only(top: 12), child: PassyText(error!, style: const TextStyle(color: Colors.red))),
                if (!widget.onboarding) ...[
                const SizedBox(height: 28),
                const SectionTitle('Đăng nhập và bảo mật'),
                Card(
                  child: Column(children: [
                    ListTile(leading: const Icon(Icons.email_outlined), title: const PassyText('Email đăng nhập'), subtitle: PassyText(user.email ?? 'Chưa có email'), trailing: user.emailConfirmedAt != null ? const Chip(label: PassyText('Đã xác nhận')) : const Chip(label: PassyText('Chưa xác nhận'))),
                    const Divider(height: 1),
                    ListTile(leading: const Icon(Icons.login), title: const PassyText('Phương thức đã liên kết'), subtitle: PassyText(providers.isEmpty ? 'Email' : providers.map((p) => p[0].toUpperCase() + p.substring(1)).join(' · '))),
                    const Divider(height: 1),
                    ListTile(leading: const Icon(Icons.password), title: const PassyText('Mật khẩu'), subtitle: const PassyText('Đổi mật khẩu tài khoản email'), trailing: const Icon(Icons.chevron_right), onTap: changePassword),
                  ]),
                ),
                const SizedBox(height: 28),
                const SectionTitle('Thông tin tài khoản'),
                Card(child: Column(children: [
                  ListTile(leading: const Icon(Icons.calendar_month_outlined), title: const PassyText('Ngày tham gia'), subtitle: PassyText(joined == null ? 'Đang cập nhật' : '${joined.day}/${joined.month}/${joined.year}')),
                  const Divider(height: 1),
                  const ListTile(leading: Icon(Icons.shield_outlined), title: PassyText('Dữ liệu cá nhân'), subtitle: PassyText('Email không hiển thị công khai. Yêu cầu xóa dữ liệu theo hướng dẫn trong Chính sách riêng tư.')),
                ])),
                ],
                if (error != null) TextButton.icon(onPressed: load, icon: const Icon(Icons.refresh), label: const PassyText('Tải lại thông tin')),
              ],
            ),
    );
  }
}

class Login extends StatefulWidget {
  final Future<bool> Function(OAuthProvider provider)? socialSignIn;
  final bool showFacebook;
  const Login({super.key, this.socialSignIn, this.showFacebook = false});
  @override
  State<Login> createState() => _Login();
}

class _Login extends State<Login> {
  final email = TextEditingController(),
      password = TextEditingController(),
      name = TextEditingController();
  final form = GlobalKey<FormState>();
  bool signup = false, busy = false;
  bool oauthPending = false;
  StreamSubscription<AuthState>? socialAuthSubscription;
  String? message;
  String? signupArea;
  @override
  void initState() {
    super.initState();
    socialAuthSubscription = db.auth.onAuthStateChange.listen((state) {
      if (oauthPending && state.event == AuthChangeEvent.signedIn && state.session != null) {
        setState(() => oauthPending = false);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && ModalRoute.of(context)?.isCurrent == true) Navigator.pop(context);
        });
      }
    }, onError: (Object error) {
      if (mounted && oauthPending) {
        setState(() { oauthPending = false; busy = false; message = socialAuthErrorMessage(error); });
      }
    });
  }

  Future<void> socialSignIn(OAuthProvider provider) async {
    if (busy || oauthPending) return;
    setState(() { busy = true; oauthPending = true; message = null; });
    try {
      final launched = await (widget.socialSignIn ?? startPassySocialSignIn)(provider);
      if (!mounted) return;
      if (!launched) {
        setState(() { oauthPending = false; message = 'Không mở được trang đăng nhập. Vui lòng thử lại.'; });
      }
    } catch (error) {
      if (mounted) setState(() { oauthPending = false; message = socialAuthErrorMessage(error); });
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget socialButton(OAuthProvider provider) => OutlinedButton.icon(
    key: ValueKey('sign-in-${provider.name}'),
    onPressed: busy || oauthPending ? null : () => socialSignIn(provider),
    icon: provider == OAuthProvider.google
        ? SvgPicture.asset('assets/brand/google_g.svg', width: 20, height: 20)
        : const Icon(Icons.facebook, color: Color(0xFF0866FF), size: 24),
    label: PassyText('Tiếp tục với ${socialProviderName(provider)}'),
  );

  @override
  void dispose() {
    socialAuthSubscription?.cancel();
    email.dispose();
    password.dispose();
    name.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (busy || oauthPending) return;
    if (!form.currentState!.validate()) return;
    setState(() => busy = true);
    try {
      if (signup) {
        final r = await db.auth.signUp(
          email: email.text.trim(),
          password: password.text,
          emailRedirectTo: authRedirectUrl(),
          data: {'name': name.text.trim(), if (signupArea != null) 'passy_signup_area': signupArea},
        );
        if (r.session == null) {
          setState(
            () => message = 'Kiểm tra email để xác nhận tài khoản, sau đó quay lại đăng nhập.',
          );
          return;
        }
      } else {
        await db.auth.signInWithPassword(
          email: email.text.trim(),
          password: password.text,
        );
      }
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) setState(() => message = friendly(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> sendPasswordReset() async {
    final address = email.text.trim();
    if (!address.contains('@') ||
        address.startsWith('@') ||
        address.endsWith('@')) {
      setState(
        () => message =
            'Nhập email đã đăng ký để nhận liên kết đặt lại mật khẩu.',
      );
      return;
    }
    setState(() {
      busy = true;
      message = null;
    });
    try {
      await db.auth.resetPasswordForEmail(
        address,
        redirectTo: authRedirectUrl(),
      );
      if (mounted) {
        setState(
          () => message = 'Nếu email này có tài khoản, hướng dẫn đặt lại mật khẩu sẽ được gửi đến hộp thư.',
        );
      }
    } catch (e) {
      if (mounted) setState(() => message = friendly(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget brandPanel() => Container(
    padding: const EdgeInsets.all(48),
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        colors: [Color(0xFFFF7A3D), Color(0xFFFF5A1F)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
    ),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        emoji('shop', 72),
        const SizedBox(height: 24),
        const PassyText(
          'Đồ cũ của bạn,\nniềm vui của hàng xóm.',
          style: TextStyle(
            color: Colors.white,
            fontSize: 34,
            fontWeight: FontWeight.w900,
            height: 1.25,
          ),
        ),
        const SizedBox(height: 16),
        const PassyText(
          'Đăng tin miễn phí, nhắn tin trực tiếp và hẹn gặp ở chỗ thuận tiện quanh nhà.',
          style: TextStyle(color: Colors.white, fontSize: 16, height: 1.6),
        ),
        const SizedBox(height: 32),
        const _Perk('Miễn phí cho người mua và người bán'),
        const _Perk('Chỉ hiện khu vực, không lộ địa chỉ nhà'),
        const _Perk('Báo cáo và chặn tài khoản đáng ngờ'),
      ],
    ),
  );

  @override
  Widget build(BuildContext c) => Scaffold(
    appBar: AppBar(title: PassyText(signup ? 'Tạo tài khoản' : 'Đăng nhập')),
    body: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (isWide(c)) Expanded(child: brandPanel()),
        Expanded(
          child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Form(
          key: form,
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.all(24),
            children: [
              PassyText(
                signup ? 'Tham gia Passy' : 'Chào hàng xóm!',
                style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 8),
              PassyText(
                signup
                    ? 'Tạo tài khoản miễn phí để đăng tin và nhắn tin.'
                    : 'Đăng nhập để mua bán cùng người gần bạn.',
                style: const TextStyle(color: muted, fontSize: 15),
              ),
              const SizedBox(height: 24),
              socialButton(OAuthProvider.google),
              if (widget.showFacebook) ...[
                const SizedBox(height: 12),
                socialButton(OAuthProvider.facebook),
              ],
              if (oauthPending) ...[
                const SizedBox(height: 12),
                const PassyText('Hoàn tất đăng nhập trong trình duyệt. Nếu đã đóng trang đó, bạn có thể thử lại.',
                  style: TextStyle(color: muted, height: 1.5)),
                TextButton(
                  onPressed: busy ? null : () => setState(() => oauthPending = false),
                  child: const PassyText('Quay lại chọn cách đăng nhập'),
                ),
              ],
              const SizedBox(height: 24),
              const Row(children: [Expanded(child: Divider()), Padding(
                padding: EdgeInsets.symmetric(horizontal: 12),
                child: PassyText('hoặc dùng email', style: TextStyle(color: muted, fontSize: 13)),
              ), Expanded(child: Divider())]),
              const SizedBox(height: 24),
              if (signup) ...[
                OutlinedButton.icon(
                  icon: const Icon(Icons.location_on_outlined),
                  label: Text(signupArea ?? 'Chọn khu vực (không bắt buộc)'),
                  onPressed: busy ? null : () async {
                    final selected = await showLocationPicker(context,
                      currentArea: signupArea ?? await loadPreferredPassyArea() ?? nationwideMarket,
                      forListing: true);
                    if (mounted && selected != null) setState(() => signupArea = selected);
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: name,
                  decoration:  InputDecoration(labelText: tr('Tên hiển thị')),
                  validator: (v) =>
                      v == null || v.trim().isEmpty || v.length > 80
                      ? tr('Nhập tên từ 1–80 ký tự')
                      : null,
                ),
                const SizedBox(height: 16),
              ],
              TextFormField(
                controller: email,
                keyboardType: TextInputType.emailAddress,
                decoration:  InputDecoration(labelText: tr('Email')),
                validator: (v) =>
                    v == null || !v.contains('@') ? tr('Nhập email hợp lệ') : null,
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: password,
                obscureText: true,
                decoration:  InputDecoration(labelText: tr('Mật khẩu')),
                validator: (v) =>
                    v == null || v.length < 8 ? tr('Ít nhất 8 ký tự') : null,
              ),
              if (!signup)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: busy || oauthPending ? null : sendPasswordReset,
                    child: const PassyText('Quên mật khẩu?'),
                  ),
                ),
              if (message != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: PassyText(
                    message!,
                    style: const TextStyle(color: Colors.deepOrange),
                  ),
                ),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: busy || oauthPending ? null : submit,
                child: PassyText(
                  busy
                      ? 'Đang xử lý…'
                      : signup
                      ? 'Tạo tài khoản miễn phí'
                      : 'Đăng nhập',
                ),
              ),
              TextButton(
                onPressed: busy || oauthPending
                    ? null
                    : () => setState(() {
                        signup = !signup;
                        message = null;
                      }),
                child: PassyText(
                  signup
                      ? 'Đã có tài khoản? Đăng nhập'
                      : 'Chưa có tài khoản? Đăng ký',
                ),
              ),
              const SizedBox(height: 8),
              const PassyText(
                'Tên hiển thị và tin đăng của bạn được công khai. Email không hiển thị trên hồ sơ.',
                textAlign: TextAlign.center,
                style: TextStyle(color: muted, fontSize: 13, height: 1.5),
              ),
            ],
          ),
        ),
      ),
          ),
        ),
      ],
    ),
  );
}

class _Perk extends StatelessWidget {
  final String text;
  const _Perk(this.text);
  @override
  Widget build(BuildContext c) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Row(
      children: [
        const Icon(Icons.check_circle_rounded, color: Colors.white, size: 20),
        const SizedBox(width: 10),
        Expanded(
          child: PassyText(text, style: const TextStyle(color: Colors.white, fontSize: 15)),
        ),
      ],
    ),
  );
}

class PasswordRecoveryPage extends StatefulWidget {
  const PasswordRecoveryPage({super.key});
  @override
  State<PasswordRecoveryPage> createState() => _PasswordRecoveryPageState();
}

class _PasswordRecoveryPageState extends State<PasswordRecoveryPage> {
  final password = TextEditingController();
  final confirmation = TextEditingController();
  final form = GlobalKey<FormState>();
  bool busy = false;
  String? message;

  @override
  void dispose() {
    password.dispose();
    confirmation.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (!form.currentState!.validate()) return;
    setState(() => busy = true);
    try {
      await db.auth.updateUser(UserAttributes(password: password.text));
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop();
      messenger.showSnackBar(
        const SnackBar(content: PassyText('Mật khẩu đã được cập nhật.')),
      );
    } catch (e) {
      if (mounted) setState(() => message = friendly(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const PassyText('Đặt lại mật khẩu')),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Form(
          key: form,
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              const PassyText(
                'Tạo mật khẩu mới cho tài khoản của bạn.',
                style: TextStyle(fontSize: 18),
              ),
              const SizedBox(height: 20),
              TextFormField(
                controller: password,
                obscureText: true,
                decoration:  InputDecoration(labelText: tr('Mật khẩu mới')),
                validator: (value) => value == null || value.length < 8
                    ? tr('Mật khẩu cần ít nhất 8 ký tự')
                    : null,
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: confirmation,
                obscureText: true,
                decoration:  InputDecoration(
                  labelText: tr('Nhập lại mật khẩu'),
                ),
                validator: (value) =>
                    value != password.text ? tr('Hai mật khẩu chưa khớp') : null,
              ),
              if (message != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: PassyText(
                    message!,
                    style: const TextStyle(color: Colors.deepOrange),
                  ),
                ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: busy ? null : save,
                child: PassyText(busy ? 'Đang cập nhật…' : 'Lưu mật khẩu mới'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class Compose extends StatefulWidget {
  final String area;
  const Compose({super.key, required this.area, this.donation = false});
  final bool donation;
  @override
  State<Compose> createState() => _Compose();
}

class _Compose extends State<Compose> {
  final title = TextEditingController(),
      price = TextEditingController(),
      description = TextEditingController();
  final form = GlobalKey<FormState>();
  LatLng? pickupPoint;
  String listingArea = '';
  String? pickupSource;
  String category = 'Gia dụng';
  String condition = 'Đã qua sử dụng - tốt';
  String transactionMode = 'Bán';
  final photos = <({Uint8List bytes, String mime, bool captured})>[];
  bool picking = false;
  static const galleryLimit = 10;
  bool enhancedListings = false;
  bool videoEnabled = false;
  PassyMediaFile? video;
  Uint8List? videoCover;
  bool acceptsOffers = false;
  int get photoLimit => enhancedListings ? galleryLimit : 1;
  bool busy = false;
  @override
  void initState() {
    super.initState();
    if (widget.donation) transactionMode = 'Cho tặng';
    final place = defaultAccountPlace(db.auth.currentUser);
    if (place != null) {
      listingArea = place.location.area;
      pickupPoint = place.location.point;
      pickupSource = place.label;
    }
    _checkListingFields();
    checkVideoSupport();
  }

  Future<void> changePickup() async {
    final selection = await pickListingPlace(context,
      currentArea: listingArea.isEmpty ? widget.area : listingArea, initial: pickupPoint);
    final place = selection?.location;
    if (!mounted || place == null) return;
    setState(() { pickupPoint = place.point; listingArea = place.area; pickupSource = selection!.label; });
  }

  Future<void> _checkListingFields() async {
    try {
      await db.from('listings').select('additional_image_paths,accepts_offers').limit(0);
      if (mounted) setState(() => enhancedListings = true);
    } catch (_) {
      // Deploying the web app before the listing migration still allows single-photo posts.
    }
  }

  Future<void> checkVideoSupport() async {
    try {
      await db.from('listings').select('video_path').limit(0);
      if (mounted) setState(() => videoEnabled = true);
    } catch (_) {}
  }

  @override
  void dispose() {
    title.dispose();
    price.dispose();
    description.dispose();
    super.dispose();
  }

  Future<void> pick({bool camera = false}) async {
    if (picking || busy || (photos.length >= photoLimit && (camera || !videoEnabled || video != null))) return;
    setState(() => picking = true);
    try {
      if (camera) {
        final photo = await capturePassyMedia();
        if (photo == null || !mounted) return;
        setState(() => photos.add((bytes: photo.bytes, mime: photo.mime, captured: true)));
        return;
      }
      final picked = await pickMixedPassyMedia(
        limit: photoLimit - photos.length + (videoEnabled && video == null ? 1 : 0),
        imagesOnly: !videoEnabled || video != null,
      );
      if (!mounted) return;
      final clips = picked.files.where((file) => file.mime.startsWith('video/'));
      final selectedVideo = clips.firstOrNull;
      final cover = selectedVideo == null ? null : await listingVideoPoster(selectedVideo.bytes, selectedVideo.mime);
      final prepared = picked.files.where((file) => file.mime.startsWith('image/'))
          .take(photoLimit - photos.length).toList();
      if (!mounted) return;
      setState(() {
        if (selectedVideo != null) {
          video = selectedVideo;
          videoCover = cover;
        }
        photos.addAll(prepared.map((file) =>
          (bytes: file.bytes, mime: file.mime, captured: false)));
      });
      if (selectedVideo != null && cover == null && photos.isEmpty) {
        notice(context, 'Chưa lấy được ảnh bìa từ video này. Hãy chọn video khác hoặc thêm một ảnh.');
      } else if (picked.notice != null) {
        notice(context, picked.notice!);
      } else if (clips.length > 1) {
        notice(context, 'Mỗi tin nhận một video, video thêm sau chưa được dùng.');
      }
    } on FormatException catch (e) {
      if (mounted) notice(context, e.message);
    } catch (e) {
      if (mounted) notice(context, friendly(e));
    } finally {
      if (mounted) setState(() => picking = false);
    }
  }

  Future<void> submit() async {
    if (busy || picking || !form.currentState!.validate()) return;
    if (!isListingMarketArea(listingArea) || pickupPoint == null) {
      notice(context, 'Chọn địa điểm giao dịch để tin hiện trên bản đồ.');
      return;
    }
    if (photos.isEmpty && (video == null || videoCover == null)) {
      notice(context, 'Hãy thêm ảnh hoặc video có thể tạo ảnh bìa.');
      return;
    }
    setState(() => busy = true);
    final paths = <String>[];
    final uploaded = <String>[];
    String? videoPath;
    try {
      final uid = db.auth.currentUser!.id;
      final exactPlace = stageMap && await _readExactPickup(uid);
      final stamp = DateTime.now().microsecondsSinceEpoch;
      final bucket = db.storage.from('listing-images');

      Future<void> uploadPhoto(
        Uint8List photoBytes,
        String photoMime,
        String stem, {
        required bool cover,
      }) async {
        final (:bytes, :mime) = cover
            ? await passyCoverPhoto((bytes: photoBytes, mime: photoMime))
            : (bytes: photoBytes, mime: photoMime);
        final thumbnail = cover ? await passyFeedThumbnail((bytes: bytes, mime: mime)) : null;
        final extension = passyImageExtension(mime);
        var path = '$uid/$stem.$extension';
        if (thumbnail != null) {
          final markedPath = '$uid/$stem-feed-v1.$extension';
          // The name keeps ".feed.jpg" so existing links stay valid; the stored
          // type (WebP or JPEG) is what browsers go by.
          final thumbnailPath = '$markedPath.feed.jpg';
          try {
            await bucket.uploadBinary(thumbnailPath, thumbnail.bytes,
              fileOptions: passyUploadOptions(thumbnail.mime));
            uploaded.add(thumbnailPath);
            path = markedPath;
          } catch (_) {
            // A thumbnail upload failure can still use the full-size cover.
          }
        }
        await bucket.uploadBinary(path, bytes, fileOptions: passyUploadOptions(mime));
        uploaded.add(path);
        paths.add(path);
      }

      for (final (index, photo) in photos.indexed) {
        final origin = photo.captured ? '-passy-capture' : '';
        await uploadPhoto(photo.bytes, photo.mime, '$stamp-$index$origin', cover: index == 0);
      }
      if (photos.isEmpty) {
        // The poster is already encoded once by passy-photo.js.
        final poster = videoCover!;
        await uploadPhoto(poster, _listingImageMime(poster) ?? 'image/jpeg', '$stamp-video-cover', cover: true);
      }
      if (video != null) videoPath = await uploadPassyMedia('listing-videos', video!);
      final insert = db.from('listings').insert({
        'owner_id': uid,
        'title': capitalizeOpening(title.text.trim()),
        'description': [
          'Tình trạng: $condition',
          capitalizeOpening(description.text.trim()),
        ].join('\n\n'),
        'price': transactionMode == 'Cho tặng' ? 0 : parseMarketPrice(price.text)!,
        'category': category,
        'area': listingArea,
        ...publicPin(pickupPoint),
        'image_path': paths.first,
        if (videoPath != null) 'video_path': videoPath,
        if (paths.length > 1) 'additional_image_paths': paths.skip(1).toList(),
        if (acceptsOffers && transactionMode == 'Bán') 'accepts_offers': true,
      });
      if (stageMap) {
        final created = await insert.select('id').single();
        if (mounted) await _saveStagePlace(context, created['id'], pickupPoint!, exactPlace);
      } else {
        await insert;
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (videoPath != null) {
        try { await db.storage.from('listing-videos').remove([videoPath]); } catch (_) {}
      }
      if (uploaded.isNotEmpty) {
        try {
          await db.storage.from('listing-images').remove(uploaded);
        } catch (_) {}
      }
      if (mounted) notice(context, friendly(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget label(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 10, top: 6),
    child: PassyText(text, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
  );

  @override
  Widget build(BuildContext c) => Scaffold(
    appBar: AppBar(title: const PassyText('Đăng món đồ')),
    bottomNavigationBar: SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 632),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: busy || picking ? null : submit,
                child: PassyText(busy ? 'Đang đăng…' : 'Đăng tin miễn phí'),
              ),
            ),
          ),
        ),
      ),
    ),
    body: Form(
      key: form,
      child: PageBody(
        maxWidth: 680,
        children: [
              label(videoEnabled ? 'Ảnh và video món đồ' : 'Ảnh món đồ'),
              if (photos.length < photoLimit)
                TextButton.icon(onPressed: busy || picking ? null : () => pick(camera: true),
                  icon: const Icon(Icons.photo_camera_outlined), label: const Text('Chụp ảnh trong Passy')),
              SizedBox(
                height: 100,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    if (photos.length < photoLimit || (videoEnabled && video == null))
                      OutlinedButton(
                        onPressed: busy || picking ? null : pick,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(Icons.add_a_photo_outlined),
                            const SizedBox(height: 6),
                            Text(videoEnabled && video == null ? 'Ảnh / video' : '${photos.length}/$photoLimit'),
                          ],
                        ),
                      ),
                    if (video != null)
                      Padding(padding: const EdgeInsets.only(left: 8), child: SizedBox(
                        width: 100, height: 100,
                        child: Stack(fit: StackFit.expand, children: [
                          if (videoCover != null)
                            ClipRRect(borderRadius: BorderRadius.circular(12),
                              child: Image.memory(videoCover!, fit: BoxFit.cover))
                          else const ColoredBox(color: Color(0xFFF2F2F2)),
                          const Center(child: Icon(Icons.play_circle_fill, color: Colors.white, shadows: [Shadow(blurRadius: 4)])),
                          if (photos.isEmpty && videoCover != null)
                            const Positioned(left: 4, bottom: 4, child: Chip(label: Text('Ảnh bìa'))),
                          Positioned(top: 0, right: 0, child: IconButton.filled(
                            tooltip: 'Xóa video đã chọn', icon: const Icon(Icons.close, size: 17),
                            onPressed: busy || picking ? null : () => setState(() { video = null; videoCover = null; }),
                          )),
                        ]),
                      )),
                    for (final (index, photo) in photos.indexed)
                      Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: Stack(
                          children: [
                            Tooltip(
                              message: index == 0 ? tr('Ảnh bìa') : tr('Đặt làm ảnh bìa'),
                              child: InkWell(
                                onTap: busy || picking || index == 0
                                    ? null
                                    : () => setState(() {
                                        photos.insert(0, photos.removeAt(index));
                                      }),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(12),
                                  child: Image.memory(
                                    photo.bytes,
                                    width: 100,
                                    height: 100,
                                    fit: BoxFit.cover,
                                  ),
                                ),
                              ),
                            ),
                            if (index == 0)
                              const Positioned(
                                bottom: 6,
                                left: 6,
                                child: Chip(label: PassyText('Ảnh bìa')),
                              ),
                            Positioned(
                              top: 0,
                              right: 0,
                              child: IconButton.filled(
                                icon: const Icon(Icons.close, size: 17),
                                onPressed: busy || picking
                                    ? null
                                    : () => setState(() => photos.removeAt(index)),
                                tooltip: tr('Xóa ảnh'),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              TextFormField(
                controller: title,
                textCapitalization: TextCapitalization.sentences,
                maxLength: 160,
                decoration:  InputDecoration(hintText: tr('Ví dụ: Ghế gỗ còn mới, bàn học gấp gọn')),
                validator: (v) =>
                    (v?.trim().length ?? 0) < 4 ? tr('Nhập ít nhất 4 ký tự') : null,
              ),
              const SizedBox(height: 8),
              label('Hình thức'),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'Bán', label: PassyText('Bán'), icon: Icon(Icons.sell_outlined)),
                  ButtonSegment(value: 'Cho tặng', label: PassyText('Cho tặng'), icon: Icon(Icons.volunteer_activism_outlined)),
                ],
                selected: {transactionMode},
                onSelectionChanged: busy ? null : (selection) => setState(() {
                  transactionMode = selection.first;
                  if (transactionMode == 'Cho tặng') {
                    price.text = '0';
                  } else if (price.text == '0') {
                    price.clear();
                  }
                }),
              ),
              const SizedBox(height: 20),
              label('Danh mục'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: categoryIcons.keys.skip(1)
                    .map(
                      (v) => ChoiceChip(
                        label: PassyText(v),
                        selected: category == v,
                        showCheckmark: false,
                        selectedColor: ink,
                        labelStyle: TextStyle(
                          color: category == v ? Colors.white : ink,
                          fontWeight: FontWeight.w600,
                        ),
                        onSelected: (_) => setState(() => category = v),
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: 24),
              label('Tình trạng món đồ'),
              DropdownButtonFormField<String>(
                initialValue: condition,
                decoration:  InputDecoration(
                  helperText: tr('Chọn đúng tình trạng và ghi rõ khuyết điểm trong mô tả.'),
                ),
                items: const [
                  DropdownMenuItem(value: 'Mới', child: PassyText('Mới')),
                  DropdownMenuItem(value: 'Đã qua sử dụng - như mới', child: PassyText('Đã qua sử dụng - như mới')),
                  DropdownMenuItem(value: 'Đã qua sử dụng - tốt', child: PassyText('Đã qua sử dụng - tốt')),
                  DropdownMenuItem(value: 'Đã qua sử dụng - có khuyết điểm', child: PassyText('Đã qua sử dụng - có khuyết điểm')),
                ],
                onChanged: busy ? null : (value) {
                  if (value != null) setState(() => condition = value);
                },
              ),
              const SizedBox(height: 24),
              if (transactionMode == 'Bán') ...[
                label('Giá bán'),
                TextFormField(
                  controller: price,
                  keyboardType: TextInputType.number,
                  inputFormatters: const [MarketPriceFormatter()],
                  decoration:  InputDecoration(
                    hintText: tr('Nhập giá mong muốn'),
                    suffixText: tr('đ'),
                  ),
                  onChanged: (value) {
                    if (value == '0') {
                      setState(() => transactionMode = 'Cho tặng');
                    }
                  },
                  validator: (v) {
                    final n = parseMarketPrice(v ?? '');
                    return n == null || n <= 0 || n > 100000000000
                        ? tr('Nhập giá hợp lệ hoặc chọn Cho tặng')
                        : null;
                  },
                ),
                if (enhancedListings) CheckboxListTile(
                  value: acceptsOffers,
                  onChanged: busy ? null : (value) {
                    setState(() => acceptsOffers = value ?? false);
                  },
                  controlAffinity: ListTileControlAffinity.leading,
                  contentPadding: EdgeInsets.zero,
                  title: const PassyText('Nhận đề xuất giá'),
                ),
              ] else
                const Padding(
                  padding: EdgeInsets.only(top: 18),
                  child: PassyText('Món này sẽ được đăng miễn phí.', style: TextStyle(color: muted)),
                ),
              const SizedBox(height: 24),
              label('Mô tả'),
              TextFormField(
                controller: description,
                textCapitalization: TextCapitalization.sentences,
                maxLines: 6,
                maxLength: 3800,
                decoration:  InputDecoration(
                  hintText:
                      tr('Thời gian đã dùng và khuyết điểm (nếu có)…'),
                ),
                validator: (v) => (v?.trim().length ?? 0) < 10
                    ? tr('Mô tả ít nhất 10 ký tự')
                    : null,
              ),
              const SizedBox(height: 16),
              label('Địa điểm giao dịch'),
              Card(child: ListTile(
                leading: const Icon(Icons.place_outlined),
                title: Text(pickupSource == null ? 'Chọn địa điểm giao dịch' : '$pickupSource · ${displayMarketArea(listingArea)}'),
                subtitle: stageMap ? null : const Text('Tin tự hiện trên bản đồ với ghim gần đúng.'),
                trailing: const Icon(Icons.chevron_right),
                onTap: busy ? null : changePickup,
              )),
        ],
      ),
    ),
  );
}


const _pickupPrefix = '\n\nĐiểm hẹn gợi ý: ';

String? _suggestedPickup(String description) {
  final start = description.lastIndexOf(_pickupPrefix);
  if (start < 0) return null;
  final pickup = description.substring(start + _pickupPrefix.length).trim();
  return pickup.isEmpty || pickup.contains('\n') ? null : pickup;
}

Future<void> _setFavorite(String listingId, bool saved) async {
  final uid = db.auth.currentUser!.id;
  if (saved) {
    await db.from('favorites').upsert(
      {'user_id': uid, 'listing_id': listingId},
      ignoreDuplicates: true,
    );
  } else {
    await db.from('favorites').delete().eq('user_id', uid).eq('listing_id', listingId);
  }
}

class Detail extends StatefulWidget {
  final Map<String, dynamic> item;
  const Detail({super.key, required this.item});
  @override
  State<Detail> createState() => _Detail();
}

class _Detail extends State<Detail> {
  bool busy = false;
  int photoIndex = 0;
  final mediaPager = PageController();
  bool saved = false;
  bool savingFavorite = false;
  String? verifiedOwner, verifiedModerator, verifiedEditor, verifiedRemover;
  late final StreamSubscription<AuthState> detailAuth;

  Future<void> _checkOwnerAccess() async {
    final uid = db.auth.currentUser?.id;
    if (uid == null) return;
    try {
      final roles = await Future.wait([
        db.rpc('is_passy_owner'),
        db.rpc('is_moderator'),
        db.rpc('has_permission', params: {'permission': 'listings.moderate'}),
        db.rpc('has_permission', params: {'permission': 'listings.delete'}),
      ]);
      if (mounted && db.auth.currentUser?.id == uid) {
        setState(() {
          verifiedOwner = roles[0] == true ? uid : null;
          verifiedModerator = roles[0] == true || roles[1] == true ? uid : null;
          verifiedEditor = roles[2] == true ? uid : null;
          verifiedRemover = roles[3] == true ? uid : null;
        });
      }
    } catch (_) {
      // The regular listing view remains available when the role check fails.
    }
  }

  Future<void> _editAsOwner() async {
    try {
      final row = await db.rpc('owner_listing', params: {'target': widget.item['id']});
      if (!mounted) return;
      if (row == null) {
        notice(context, 'Tin này không còn tồn tại.');
        return;
      }
      final values = await Navigator.push<Map<String, dynamic>>(context,
        MaterialPageRoute(builder: (_) => EditListing(
          item: Map<String, dynamic>.from(row), asOwner: true)));
      if (mounted && values != null) setState(() => widget.item.addAll(values));
    } catch (error) {
      if (mounted) notice(context, friendly(error));
    }
  }


  @override
  void initState() {
    super.initState();
    _loadFavorite();
    _checkOwnerAccess();
    var currentUser = db.auth.currentUser?.id;
    detailAuth = db.auth.onAuthStateChange.listen((_) {
      final nextUser = db.auth.currentUser?.id;
      if (mounted && currentUser != nextUser) {
        currentUser = nextUser;
        setState(() { verifiedOwner = null; verifiedModerator = null; verifiedEditor = null; verifiedRemover = null; });
        if (widget.item['_version'] != null) {
          Navigator.maybePop(context);
        } else {
          _checkOwnerAccess();
        }
      }
    });
  }

  @override
  void dispose() {
    detailAuth.cancel();
    mediaPager.dispose();
    super.dispose();
  }

  Future<void> _loadFavorite() async {
    final uid = db.auth.currentUser?.id;
    if (uid == null || uid == widget.item['owner_id']) return;
    try {
      final row = await db.from('favorites')
          .select('listing_id')
          .eq('user_id', uid)
          .eq('listing_id', widget.item['id'])
          .maybeSingle();
      if (mounted && db.auth.currentUser?.id == uid) {
        setState(() => saved = row != null);
      }
    } catch (e) {
      if (mounted) notice(context, friendly(e));
    }
  }

  Future<void> _toggleFavorite() async {
    if (savingFavorite) return;
    setState(() => savingFavorite = true);
    try {
      if (db.auth.currentUser == null) {
        await Navigator.push(context, MaterialPageRoute(builder: (_) => const Login()));
        if (!mounted || db.auth.currentUser == null) return;
        await _loadFavorite();
        if (!mounted) return;
      }
      await _setFavorite(widget.item['id'], !saved);
      if (mounted) setState(() => saved = !saved);
    } catch (e) {
      if (mounted) notice(context, friendly(e));
    } finally {
      if (mounted) setState(() => savingFavorite = false);
    }
  }

  Widget _favoriteButton() => IconButton(
    tooltip: tr(saved ? 'Bỏ lưu món đồ' : 'Lưu món đồ'),
    onPressed: savingFavorite ? null : _toggleFavorite,
    icon: Icon(
      saved ? Icons.favorite : Icons.favorite_border,
      color: saved ? brand : muted,
    ),
  );

  Future<void> offerPrice() async {
    var offered = '';
    final price = await showDialog<int>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          final amount = int.tryParse(offered);
          final valid = amount != null && amount > 0 && amount < widget.item['price'];
          return AlertDialog(
            title: const PassyText('Đề xuất giá'),
            content: TextField(
              autofocus: true,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              onChanged: (value) => setDialogState(() => offered = value),
              decoration: InputDecoration(
                labelText: tr('Giá bạn muốn mua'),
                suffixText: 'đ',
                helperText: '${tr('Giá đăng')}: ${money(widget.item['price'])}',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const PassyText('Hủy'),
              ),
              FilledButton(
                onPressed: valid ? () => Navigator.pop(context, amount) : null,
                child: const PassyText('Tiếp tục vào chat'),
              ),
            ],
          );
        },
      ),
    );
    if (price != null && mounted) {
      await contact(draft: '${tr('Mình muốn đề xuất giá')}: ${money(price)}');
    }
  }

  Future<void> contact({String draft = ''}) async {
    if (db.auth.currentUser == null) {
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const Login()),
      );
      if (!mounted || db.auth.currentUser == null) return;
    }
    setState(() => busy = true);
    try {
      final uid = db.auth.currentUser!.id;
      var t = await db
          .from('conversations')
          .select('*,listings(title,price,image_path,description)')
          .eq('listing_id', widget.item['id'])
          .eq('buyer_id', uid)
          .maybeSingle();
      t ??= await db
          .from('conversations')
          .insert({
            'listing_id': widget.item['id'],
            'buyer_id': uid,
            'seller_id': widget.item['owner_id'],
          })
          .select('*,listings(title,price,image_path,description)')
          .single();
      if (mounted) {
        await Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => Chat(thread: t!, draft: draft)),
        );
      }
    } catch (e) {
      if (mounted) notice(context, friendly(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> report() async {
    if (db.auth.currentUser == null) {
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const Login()),
      );
      if (db.auth.currentUser == null || !mounted) return;
    }
    final controller = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const PassyText('Báo cáo tin'),
        content: TextField(
          controller: controller,
          maxLength: 2000,
          decoration:  InputDecoration(
            hintText: tr('Nêu lý do (ít nhất 5 ký tự)'),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const PassyText('Hủy'),
          ),
          TextButton(
            onPressed: () {
              if (controller.text.trim().length >= 5) {
                Navigator.pop(c, controller.text.trim());
              }
            },
            child: const PassyText('Gửi báo cáo'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (reason == null) return;
    try {
      await db.from('reports').insert({
        'reporter_id': db.auth.currentUser!.id,
        'listing_id': widget.item['id'],
        'reason': reason,
      });
      if (mounted) notice(context, 'Đã gửi báo cáo.');
    } catch (e) {
      if (mounted) notice(context, friendly(e));
    }
  }

  Future<void> removeListing({required bool asModerator}) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await confirmDeleteListing(context, widget.item,
        asModerator: asModerator,
        asSenior: verifiedOwner == db.auth.currentUser?.id,
      );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> share() async {
    final url = publicListingUrl(passySiteBase, widget.item['id'] as String).toString();
    await Clipboard.setData(ClipboardData(text: url));
    if (mounted) notice(context, 'Đã sao chép liên kết tin đăng.');
  }

  Widget action(Map<String, dynamic> x, bool mine) {
    if (x['moderated'] == true) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0xFFFFEEEE),
          borderRadius: BorderRadius.circular(12),
        ),
        child: const PassyText(
          'Tin đã bị quản trị ẩn. Vui lòng liên hệ quản trị viên.',
          style: TextStyle(color: Color(0xFFC62828)),
        ),
      );
    }
    if (mine) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OutlinedButton.icon(
            onPressed: () => Navigator.push(context, MaterialPageRoute(
              builder: (_) => ListingInquiries(item: x),
            )),
            icon: const Icon(Icons.forum_outlined),
            label: const PassyText('Người hỏi mua'),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () async {
              await Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => EditListing(item: x)),
              );
              if (mounted) setState(() {});
            },
            icon: const Icon(Icons.edit_outlined),
            label: const PassyText('Chỉnh sửa tin'),
          ),
        ],
      );
    }
    return FilledButton.icon(
      onPressed: busy || x['status'] != 'available' ? null : contact,
      icon: const Icon(Icons.chat_bubble_rounded, size: 20),
      label: Text(
        x['status'] == 'sold'
            ? tr('Món này đã bán')
            : x['status'] == 'reserved'
            ? tr('Đang hẹn với người khác')
            : busy
            ? tr('Đang mở…')
            : tr('Nhắn tin hỏi mua'),
      ),
    );
  }

  Widget galleryArrow(String label, IconData icon, VoidCallback action) => Padding(
    padding: const EdgeInsets.all(4),
    child: IconButton(
      tooltip: label,
      onPressed: action,
      icon: Icon(icon),
      style: IconButton.styleFrom(
        foregroundColor: Colors.white,
        backgroundColor: Colors.black.withValues(alpha: .24),
        hoverColor: Colors.black.withValues(alpha: .35),
      ),
    ),
  );

  @override
  Widget build(BuildContext c) {
    final x = widget.item;
    final uid = db.auth.currentUser?.id;
    final mine = uid != null && uid == x['owner_id'];
    final readOnly = listingReadOnly(x);
    final canModerate = uid != null && verifiedRemover == uid;
    final wide = isWide(c);
    final seller = x['profiles']?['name'] ?? 'Thành viên';
    final description = x['description'] as String? ?? '';
    final pickup = _suggestedPickup(description);
    final canOffer = !mine && x['moderated'] != true &&
        x['accepts_offers'] == true && x['status'] == 'available' &&
        (x['price'] as num? ?? 0) > 0;
    final cover = x['image_path'] as String? ?? '';
    final video = x['video_path'] as String?;
    final gallery = [
      if (video != null) (path: video, isVideo: true),
      if (video == null || !cover.endsWith('-video-cover.jpg')) (path: cover, isVideo: false),
      for (final path in ((x['additional_image_paths'] as List?) ?? const []).whereType<String>())
        (path: path, isVideo: false),
    ];
    void moveMedia(int delta) {
      final next = photoIndex + delta;
      if (next >= 0 && next < gallery.length && mediaPager.hasClients) {
        mediaPager.animateToPage(next, duration: const Duration(milliseconds: 220), curve: Curves.easeOut);
      }
    }
    final current = gallery[photoIndex.clamp(0, gallery.length - 1).toInt()];
    final photo = ClipRRect(
      borderRadius: BorderRadius.circular(wide ? 20 : 0),
      child: AspectRatio(
        aspectRatio: 1,
        child: Stack(fit: StackFit.expand, children: [
          ScrollConfiguration(
            behavior: ScrollConfiguration.of(c).copyWith(dragDevices: {
              ...ScrollConfiguration.of(c).dragDevices,
              PointerDeviceKind.mouse,
            }),
            child: PageView.builder(
              controller: mediaPager,
              itemCount: gallery.length,
              onPageChanged: (index) => setState(() => photoIndex = index),
              itemBuilder: (_, index) {
                final slide = gallery[index];
                if (!slide.isVideo) return ListingImage(path: slide.path, size: double.infinity);
                if (index != photoIndex) return ListingImage(path: cover, size: double.infinity);
                return ColoredBox(color: const Color(0xFF181818),
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: wide && gallery.length > 1 ? 48 : 0),
                    child: ListingVideo(
                      key: ValueKey(slide.path),
                      url: db.storage.from('listing-videos').getPublicUrl(slide.path),
                      poster: cover.isEmpty ? '' : db.storage.from('listing-images').getPublicUrl(cover),
                      onSwipe: moveMedia,
                    ),
                  ),
                );
              },
            ),
          ),
          if (gallery.length > 1)
            Positioned(
              right: 10,
              bottom: current.isVideo ? null : 10,
              top: current.isVideo ? 10 : null,
              child: IgnorePointer(child: DecoratedBox(
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: .9),
                  borderRadius: BorderRadius.circular(20)),
                child: Padding(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  child: Text('${photoIndex + 1}/${gallery.length}', style: const TextStyle(fontSize: 12))),
              )),
            ),
          if (!current.isVideo && RegExp(r'-passy-capture(-feed-v1)?\.').hasMatch(current.path))
            Positioned(left: 10, bottom: 10, child: Tooltip(
              message: 'Ảnh chụp bằng Passy',
              child: DecoratedBox(
              decoration: BoxDecoration(color: Colors.black.withValues(alpha: .38),
                borderRadius: BorderRadius.circular(10)),
              child: const Padding(padding: EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.camera_alt_outlined, size: 12, color: Colors.white),
                  SizedBox(width: 4),
                  Text('Passy', style: TextStyle(fontSize: 10, color: Colors.white)),
                ])),
            ))),
          if (wide && photoIndex > 0)
            Align(alignment: Alignment.centerLeft, child: galleryArrow(
              'Ảnh hoặc video trước', Icons.chevron_left, () => moveMedia(-1))),
          if (wide && photoIndex < gallery.length - 1)
            Align(alignment: Alignment.centerRight, child: galleryArrow(
              'Ảnh hoặc video tiếp theo', Icons.chevron_right, () => moveMedia(1))),
        ]),
      ),
    );
    final sellerCard = InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => MemberPage(id: x['owner_id'], name: seller),
        ),
      ),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          border: Border.all(color: line),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            Avatar(name: seller, size: 46),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  PassyText(seller, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                  const SizedBox(height: 2),
                  PassyText(
                    '${displayMarketArea(x['area'] as String)} · chưa xác minh khu vực',
                    style: const TextStyle(color: muted, fontSize: 13),
                  ),
                ],
              ),
            ),
            const PassyText('Xem hồ sơ', style: TextStyle(color: brand, fontWeight: FontWeight.w700)),
            const Icon(Icons.chevron_right, color: brand),
          ],
        ),
      ),
    );
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [StatusBadge(x['status']), const Spacer()]),
        const SizedBox(height: 10),
        MarketplaceListingTitle(
          x,
          style: TextStyle(fontSize: wide ? 28 : 22, fontWeight: FontWeight.w800, height: 1.3),
        ),
        const SizedBox(height: 6),
        Text(
          [tr(listingProductCategory(x)), displayMarketArea('${x['area'] ?? ''}'), timeAgo(x['created_at'])]
              .where((s) => '${s ?? ''}'.isNotEmpty)
              .join(' · '),
          style: const TextStyle(color: muted),
        ),
        if (wide || mine || x['moderated'] == true) ...[
          const SizedBox(height: 14),
          Text(
            money(x['price']),
            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: ink),
          ),
        ],
        const SizedBox(height: 16),
        sellerCard,
        const SizedBox(height: 20),
        const Divider(),
        const SizedBox(height: 20),
        Text(
          localizedListingDescription(
            pickup == null ? description : description.substring(0, description.lastIndexOf(_pickupPrefix)),
          ),
          style: const TextStyle(fontSize: 16, height: 1.7, color: ink),
        ),
        if (pickup != null)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.place_outlined, color: brand),
            title: const PassyText('Điểm hẹn gợi ý'),
            subtitle: Text(pickup),
          ),
        const SizedBox(height: 24),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: soft, borderRadius: BorderRadius.circular(14)),
          child: const Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.verified_user_rounded, color: Color(0xFF2E9E6B), size: 20),
              SizedBox(width: 10),
              Expanded(
                child: PassyText(
                  'Gặp ở nơi công cộng, kiểm tra hàng trước khi trả tiền. '
                  'Không chuyển khoản đặt cọc cho người lạ.',
                  style: TextStyle(color: muted, height: 1.5),
                ),
              ),
            ],
          ),
        ),
        if (wide) ...[
          const SizedBox(height: 24),
          if (!readOnly) action(x, mine),
          if (canOffer)
            TextButton(onPressed: busy ? null : offerPrice, child: const PassyText('Đề xuất giá')),
        ],
      ],
    );
    return Scaffold(
      appBar: AppBar(
        leading: ModalRoute.of(context)?.isFirst == true
            ? IconButton(
                tooltip: tr('Về trang chủ'),
                icon: const Icon(Icons.arrow_back),
                onPressed: () => Navigator.pushReplacementNamed(context, '/'),
              )
            : null,
        title: const PassyText('Chi tiết món đồ'),
        actions: [
          if (verifiedEditor != null && verifiedEditor == db.auth.currentUser?.id)
            IconButton(tooltip: 'Sửa tin (quản trị)', onPressed: _editAsOwner,
              icon: const Icon(Icons.admin_panel_settings_outlined)),
          if (!readOnly)
            IconButton(tooltip: tr('Sao chép liên kết'), onPressed: share, icon: const Icon(Icons.ios_share)),
          if (!readOnly && (mine || canModerate))
            IconButton(
              tooltip: 'Xóa bài',
              onPressed: busy ? null : () => removeListing(asModerator: !mine),
              icon: const Icon(Icons.delete_outline),
            ),
          if (!readOnly && wide && !mine) _favoriteButton(),
          if (!readOnly && !mine)
            IconButton(tooltip: tr('Báo cáo tin'), onPressed: report, icon: const Icon(Icons.flag_outlined)),
          const SizedBox(width: 8),
        ],
      ),
      body: wide
          ? PageBody(
              maxWidth: 1120,
              padding: const EdgeInsets.fromLTRB(24, 32, 24, 48),
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 11, child: photo),
                    const SizedBox(width: 40),
                    Expanded(flex: 10, child: info),
                  ],
                ),
              ],
            )
          : ListView(
              children: [
                photo,
                Padding(padding: const EdgeInsets.fromLTRB(16, 16, 16, 32), child: info),
              ],
            ),
      bottomNavigationBar: wide || readOnly
          ? null
          : SafeArea(
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  border: Border(top: BorderSide(color: line)),
                ),
                child: mine || x['moderated'] == true
                    ? action(x, mine)
                    : Row(
                        children: [
                          _favoriteButton(),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  money(x['price']),
                                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
                                ),
                                if (canOffer)
                                  TextButton(
                                    onPressed: busy ? null : offerPrice,
                                    style: TextButton.styleFrom(padding: EdgeInsets.zero, alignment: Alignment.centerLeft),
                                    child: const PassyText('Đề xuất giá'),
                                  ),
                              ],
                            ),
                          ),
                          action(x, mine),
                        ],
                      ),
              ),
            ),
    );
  }
}

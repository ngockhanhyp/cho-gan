part of 'passy_consignment.dart';

const consignmentHandoffs = {
  'self_ship': 'Tự gửi hàng',
  'passy_pickup': 'Passy đến lấy',
  'dropoff': 'Mang đến điểm tiếp nhận',
};

const consignmentCommissionCap = 450000;

int consignmentCommission(int price) {
  if (price < 60000) return 18000;
  if (price <= 130000) return 28000;
  final fee = (price / 4).round();
  return fee > consignmentCommissionCap ? consignmentCommissionCap : fee;
}

class ConsignmentLandingPage extends StatefulWidget {
  const ConsignmentLandingPage({super.key});

  @override
  State<ConsignmentLandingPage> createState() => _ConsignmentLandingPageState();
}

class _ConsignmentLandingPageState extends State<ConsignmentLandingPage> {
  bool busy = false;
  bool preparing = false;
  bool useBasicForm = false;
  Timer? preparationTimer;
  bool get protectingSubmission => busy || preparing;
  String placeToken = newPlaceSearchToken();

  Future<Map<String, dynamic>> _message(Map<String, dynamic> message, void Function(int, int) reportProgress) async {
    try {
      switch (message['type']) {
        case 'contact':
          return await _contact(login: message['login'] == true);
        case 'address-search':
          if (db.auth.currentUser == null) throw const AuthException('Cần đăng nhập.');
          final query = (message['query'] as String? ?? '').trim();
          if (query.length < 2 || query.length > 250) return {'matches': []};
          try {
            final results = await findPlaceSuggestions(query, token: placeToken);
            if (results.isNotEmpty) return {
              'matches': [for (final place in results) {'id': place.id, 'label': place.label}],
            };
          } catch (error, stack) {
            reportPassyError(error, stack, 'consignment_intake:47');
            // Saved places and manual entry remain available if the provider fails.
          }
          return {'matches': [
            for (final area in searchMarketAreaLabels(query).take(5))
              {'label': displayMarketArea(area)},
          ]};
        case 'address-details':
          if (db.auth.currentUser == null) throw const AuthException('Cần đăng nhập.');
          final id = message['placeId'] as String? ?? '';
          if (!RegExp(r'^[A-Za-z0-9_-]{1,250}$').hasMatch(id)) return {};
          final point = await resolvePlaceSuggestion(id, token: placeToken);
          placeToken = newPlaceSearchToken();
          return {'lat': point.lat, 'lng': point.lng};
        case 'history':
          if (protectingSubmission) throw const AuthException('Yêu cầu đang được gửi.');
          if (db.auth.currentUser == null) {
            await Navigator.push(context, MaterialPageRoute(builder: (_) => const Login()));
          }
          if (mounted && db.auth.currentUser != null) {
            await Navigator.push(context, MaterialPageRoute(
              builder: (_) => const ConsignmentPage(historyOnly: true),
            ));
          }
          return {};
        case 'prepare-submit':
          if (db.auth.currentUser == null) throw const AuthException('Hãy đăng nhập trước khi gửi yêu cầu.');
          if (protectingSubmission) throw const AuthException('Passy đang tiếp nhận đơn này.');
          if (mounted) {
            setState(() => preparing = true);
            preparationTimer = Timer(const Duration(minutes: 1), _releasePreparation);
          }
          return {};
        case 'release-submit':
          _releasePreparation();
          return {};
        case 'submit':
          if (busy) throw const AuthException('Passy đang tiếp nhận đơn này.');
          if (!mounted) throw const AuthException('Trang ký gửi đã đóng.');
          preparationTimer?.cancel();
          preparationTimer = null;
          setState(() { preparing = false; busy = true; });
          try {
            return {'batch': await _submit(message, reportProgress)};
          } finally {
            if (mounted) setState(() => busy = false);
          }
        default:
          return {'error': 'Thao tác ký gửi không hợp lệ.'};
      }
    } on FormatException catch (e) {
      return {'error': e.message};
    } catch (e) {
      return {'error': friendly(e)};
    }
  }

  void _releasePreparation() {
    preparationTimer?.cancel();
    preparationTimer = null;
    if (mounted && preparing) setState(() => preparing = false);
  }

  @override
  void dispose() {
    preparationTimer?.cancel();
    super.dispose();
  }

  Future<Map<String, dynamic>> _contact({required bool login}) async {
    if (login && db.auth.currentUser == null) {
      await Navigator.push(context, MaterialPageRoute(builder: (_) => const Login()));
    }
    final user = db.auth.currentUser;
    if (user == null || !mounted) return {'signedIn': false};
    final profile = await db.from('profiles').select('name').eq('id', user.id).maybeSingle();
    final points = await db.from('consignment_warehouses')
        .select('id,name,address').eq('active', true).order('name');
    await loadAccountContact();
    final places = savedAccountPlaces(user);
    final defaultId = defaultAccountPlace(user)?.id;
    final details = user.userMetadata ?? {};
    if (!mounted || db.auth.currentUser?.id != user.id) return {'signedIn': false};
    return {
      'signedIn': true,
      'name': profile?['name'] ?? details['name'] ?? details['full_name'] ?? '',
      'phone': accountContactPhone(user).isNotEmpty ? accountContactPhone(user) : (user.phone ?? ''),
      'email': user.email ?? '',
      'warehouses': points,
      'savedPlaces': [
        for (final place in places)
          {
            'name': place.label,
            'label': displayMarketArea(place.location.area),
            'lat': place.location.point.latitude,
            'lng': place.location.point.longitude,
            'default': place.id == defaultId,
          },
      ],
    };
  }

  Future<String> _submit(Map<String, dynamic> message, void Function(int, int) reportProgress) async {
    final user = db.auth.currentUser;
    if (user == null) throw const AuthException('Hãy đăng nhập trước khi gửi yêu cầu.');
    final uid = user.id;
    final batch = message['batch'];
    final items = message['items'];
    if (batch is! String ||
        !RegExp(r'^[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}$').hasMatch(batch) ||
        items is! List || items.isEmpty || items.length > 20) {
      throw const FormatException('Mỗi đơn nhận từ 1 đến 20 món.');
    }

    Future<bool> exists() async => (await db.from('consignment_requests')
        .select('id').eq('owner_id', uid).eq('batch_id', batch).limit(1)).isNotEmpty;
    if (await exists()) return batch;
    final warehouse = message['warehouse'];
    final method = message['method'];
    final name = (message['name'] as String? ?? '').trim();
    final phone = (message['phone'] as String? ?? '').replaceAll(RegExp(r'[ .()-]'), '');
    final email = (message['email'] as String? ?? '').trim();
    final address = (message['address'] as String? ?? '').trim();
    if (name.isEmpty || name.length > 160 ||
        !RegExp(r'^\+?[0-9]{8,15}$').hasMatch(phone) ||
        email.length > 254 || !consignmentHandoffs.containsKey(method) ||
        (method == 'passy_pickup' ? address.length < 5 || address.length > 500 : warehouse == null)) {
      throw const FormatException('Kiểm tra thông tin liên hệ và địa chỉ bàn giao.');
    }

    final payload = <Map<String, dynamic>>[];
    final photos = <List<PassyMediaFile>>[];
    var size = 0;
    for (final item in items) {
      if (item is! Map<String, dynamic>) throw const FormatException('Thông tin món không hợp lệ.');
      final title = (item['title'] as String? ?? '').trim();
      final description = (item['description'] as String? ?? '').trim();
      final price = item['price'];
      final files = item['photos'];
      if (title.length < 3 || title.length > 160 ||
          description.length < 10 || description.length > 3000 ||
          price is! int || price < 1 || price > 999999999999 ||
          files is! List || files.length > 5) {
        throw const FormatException('Kiểm tra tên, tình trạng, giá bán và ảnh của từng món.');
      }
      final selected = <PassyMediaFile>[];
      for (final raw in files) {
        if (raw is! String) throw const FormatException('Ảnh không hợp lệ.');
        final bytes = base64Decode(raw);
        final mime = listingImageMime(bytes);
        size += bytes.length;
        if (mime == null || bytes.length > 5 * 1024 * 1024 || size > 30 * 1024 * 1024) {
          // The form already shrinks every photo (web/passy-photo.js), so only a
          // damaged file or a scripted request ends up here.
          throw const FormatException('Có ảnh chưa đọc được. Hãy xóa ảnh đó và chọn lại.');
        }
        selected.add((bytes: bytes, mime: mime));
      }
      photos.add(selected);
      payload.add({'title': title, 'description': description, 'price': price});
    }

    final store = db.storage.from('consignment-media');
    final uploaded = <String>[];
    final totalPhotos = photos.fold<int>(0, (total, item) => total + item.length);
    reportProgress(0, totalPhotos);
    var rpcStarted = false;
    void checkAccount() {
      if (db.auth.currentUser?.id != uid) throw const AuthException('Tài khoản đăng nhập đã thay đổi.');
    }
    try {
      for (final (index, selected) in photos.indexed) {
        final paths = <String>[];
        for (final (photoIndex, photo) in selected.indexed) {
          checkAccount();
          final suffix = photo.mime.split('/').last;
          final nonce = DateTime.now().microsecondsSinceEpoch;
          final path = '$uid/$batch-${index + 1}-${photoIndex + 1}-$nonce.$suffix';
          await store.uploadBinary(path, photo.bytes, fileOptions: passyUploadOptions(photo.mime));
          paths.add(path);
          uploaded.add(path);
          reportProgress(uploaded.length, totalPhotos);
        }
        payload[index]['media_paths'] = paths;
      }
      checkAccount();
      rpcStarted = true;
      await db.rpc('submit_consignment_batch', params: {
        'submission_id': batch, 'items': payload, 'name': name, 'phone': phone,
        'email': email, 'method': method, 'destination_id': warehouse,
        'address': address, 'latitude': message['lat'], 'longitude': message['lng'],
      });
      return batch;
    } catch (error) {
      var disposable = !rpcStarted || error is PostgrestException;
      if (rpcStarted && db.auth.currentUser?.id == uid) {
        try {
          if (await exists()) return batch;
        } catch (failure, trace) { reportPassyError(failure, trace, 'consignment_intake:245');
          disposable = false;
        }
      }
      if (disposable && uploaded.isNotEmpty && db.auth.currentUser?.id == uid) {
        try { await store.remove(uploaded); } catch (error, stack) {
          reportPassyError(error, stack, 'consignment_intake:249');}
      }
      rethrow;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!kIsWeb && (defaultTargetPlatform != TargetPlatform.android || useBasicForm)) return const ConsignmentPage();
    return PopScope(
      canPop: !protectingSubmission,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && protectingSubmission) {
          notice(context, 'Đang gửi yêu cầu ký gửi. Hãy đợi Passy xác nhận trước khi rời trang.');
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Ký gửi tại Passy'),
          bottom: protectingSubmission
              ? const PreferredSize(preferredSize: Size.fromHeight(3), child: LinearProgressIndicator(minHeight: 3))
              : null,
          actions: [
            TextButton.icon(
              icon: const Icon(Icons.inventory_2_outlined),
              label: const Text('Đơn của tôi'),
              onPressed: protectingSubmission ? null : () => _message({'type': 'history'}, (_, _) {}),
            ),
          ],
        ),
        body: SafeArea(child: consignmentFrame(_message, protectingSubmission: protectingSubmission,
          onUnavailable: () { if (mounted && !protectingSubmission) setState(() => useBasicForm = true); },
        )),
      ),
    );
  }
}

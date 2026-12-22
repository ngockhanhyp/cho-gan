part of 'passy_admin.dart';

/// Một câu hỏi "con số này gồm những gì": chỉ số, khoảng ngày và bộ lọc giống hệt trang báo cáo.
class ReportDrill {
  const ReportDrill(this.metric, this.title, this.from, this.to, {
    this.includeTeam = false, this.category, this.province, this.minPrice, this.maxPrice, this.subtitle});
  final String metric, title, from, to;
  final bool includeTeam;
  final String? category, province, subtitle;
  final int? minPrice, maxPrice;

  Map<String, dynamic> get params => {
    'p_metric': metric, 'p_from': from, 'p_to': to, 'p_include_team': includeTeam,
    if (category != null) 'p_category': category,
    if (province != null) 'p_province': province,
    if (minPrice != null) 'p_min_price': minPrice,
    if (maxPrice != null) 'p_max_price': maxPrice,
  };
}

/// Mở hồ sơ thành viên trong khu quản trị (hồ sơ cần các quyền của Trung tâm quản trị).
void openReportMember(BuildContext context, String id, String name) {
  Navigator.push(context, MaterialPageRoute(builder: (_) => Scaffold(
    appBar: AppBar(title: Text(name)),
    body: OwnerConsole(embedded: true, initialSection: 'Thành viên', initialQuery: id,
      openMember: (id: id, name: name)),
  )));
}

void openReportListing(BuildContext context, String id) =>
    Navigator.push(context, MaterialPageRoute(builder: (_) => ListingLink(id: id)));

class AdminReportDetailPage extends StatefulWidget {
  const AdminReportDetailPage({super.key, required this.drill});
  final ReportDrill drill;
  @override
  State<AdminReportDetailPage> createState() => _AdminReportDetailPageState();
}

class _AdminReportDetailPageState extends State<AdminReportDetailPage> {
  late Future<Map<String, dynamic>> data = load();
  String filter = '';

  Future<Map<String, dynamic>> load() async =>
      Map<String, dynamic>.from(await db.rpc('admin_report_detail', params: widget.drill.params) as Map);

  static String date(Object? iso) {
    final d = DateTime.tryParse('${iso ?? ''}')?.toUtc().add(const Duration(hours: 7));
    if (d == null) return '';
    String two(int v) => v.toString().padLeft(2, '0');
    return '${d.day}/${d.month}/${d.year} ${two(d.hour)}:${two(d.minute)}';
  }

  static const _status = {'available': 'Đang bán', 'reserved': 'Đang hẹn', 'sold': 'Đã bán', 'hidden': 'Đã ẩn',
    'proposed': 'Đề xuất', 'accepted': 'Đã nhận lời', 'completed': 'Hoàn tất', 'cancelled': 'Đã hủy', 'declined': 'Từ chối'};

  String searchable(Map r) => [for (final k in ['title', 'name', 'listing_title', 'buyer_name', 'seller_name',
    'reviewer_name', 'reviewee_name', 'owner_name', 'email', 'category', 'province', 'area', 'reason'])
    '${r[k] ?? ''}'].join(' ').toLowerCase();

  /// Một dòng có nhiều đối tượng (tin, người mua, người bán): hỏi muốn mở cái nào.
  void choose(List<(String, IconData, VoidCallback)> options) {
    if (options.length == 1) { options.first.$3(); return; }
    showModalBottomSheet<void>(context: context, showDragHandle: true, builder: (sheet) => SafeArea(child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [for (final o in options) ListTile(
        leading: Icon(o.$2), title: Text(o.$1),
        onTap: () { Navigator.pop(sheet); o.$3(); })],
    )));
  }

  Widget tile(String kind, Map r) {
    final canMembers = true; // hồ sơ tự kiểm quyền khi mở
    VoidCallback listing(Object? id) => () => openReportListing(context, '$id');
    VoidCallback member(Object? id, Object? name) => () => openReportMember(context, '$id', '${name ?? 'Thành viên'}');
    switch (kind) {
      case 'member':
        return ListTile(
          leading: Avatar(name: '${r['name'] ?? '?'}', size: 40),
          title: Text('${r['name'] ?? 'Chưa đặt tên'}'),
          subtitle: Text([
            if ('${r['email'] ?? ''}'.isNotEmpty) '${r['email']}',
            if ('${r['area'] ?? ''}'.isNotEmpty) '${r['area']}',
            'Tham gia ${date(r['created_at']).split(' ').first}',
          ].join(' · ')),
          trailing: r['n'] == null ? null : Text(countText(r['n']), style: const TextStyle(fontWeight: FontWeight.w800)),
          onTap: canMembers ? member(r['id'], r['name']) : null,
        );
      case 'listing':
        return ListTile(
          leading: ClipRRect(borderRadius: BorderRadius.circular(8),
            child: ListingImage(path: '${r['image_path'] ?? ''}', size: 48)),
          title: Text('${r['title']}', maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text([
            money(r['price']), '${r['category']}', '${r['province']}',
            _status['${r['status']}'] ?? '${r['status']}',
            '${countText(r['asks'])} lượt hỏi',
            if (r['owner_name'] != null) 'Người bán: ${r['owner_name']}',
            date(r['created_at']),
          ].join(' · '), maxLines: 2, overflow: TextOverflow.ellipsis),
          trailing: r['n'] == null ? null : Text(countText(r['n']), style: const TextStyle(fontWeight: FontWeight.w800)),
          onTap: () => choose([
            ('Xem tin đăng', Icons.inventory_2_outlined, listing(r['id'])),
            if (r['owner_id'] != null) ('Xem người bán: ${r['owner_name'] ?? ''}', Icons.person_outline, member(r['owner_id'], r['owner_name'])),
          ]),
        );
      case 'conversation':
        return ListTile(
          leading: const CircleAvatar(backgroundColor: brandSoft, child: Icon(Icons.forum_outlined, color: brand)),
          title: Text('${r['listing_title']}', maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text('${r['buyer_name'] ?? '?'} hỏi ${r['seller_name'] ?? '?'} · ${money(r['price'])} · bắt đầu ${date(r['created_at'])}'),
          trailing: Text('${countText(r['n'])} tin nhắn', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
          onTap: () => choose([
            ('Xem tin đăng', Icons.inventory_2_outlined, listing(r['listing_id'])),
            ('Xem người hỏi mua: ${r['buyer_name'] ?? ''}', Icons.person_outline, member(r['buyer_id'], r['buyer_name'])),
            ('Xem người bán: ${r['seller_name'] ?? ''}', Icons.storefront_outlined, member(r['seller_id'], r['seller_name'])),
          ]),
        );
      case 'appointment':
        return ListTile(
          leading: const CircleAvatar(backgroundColor: Color(0xFFE8F5EE), child: Icon(Icons.handshake_outlined, color: Color(0xFF2E9E6B))),
          title: Text('${r['listing_title']}', maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text('${r['buyer_name'] ?? '?'} · ${r['seller_name'] ?? '?'} · ${_status['${r['status']}'] ?? r['status']} · ${date(r['at'])}'),
          trailing: Text(money(r['price']), style: const TextStyle(fontWeight: FontWeight.w700)),
          onTap: () => choose([
            ('Xem tin đăng', Icons.inventory_2_outlined, listing(r['listing_id'])),
            ('Xem người mua: ${r['buyer_name'] ?? ''}', Icons.person_outline, member(r['buyer_id'], r['buyer_name'])),
            ('Xem người bán: ${r['seller_name'] ?? ''}', Icons.storefront_outlined, member(r['seller_id'], r['seller_name'])),
          ]),
        );
      case 'review':
        return ListTile(
          leading: CircleAvatar(backgroundColor: const Color(0xFFFFF6DB),
            child: Text('${r['rating']}★', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Color(0xFFB07D00)))),
          title: Text('${r['reviewer_name'] ?? '?'} đánh giá ${r['reviewee_name'] ?? '?'}'),
          subtitle: Text([if ('${r['body'] ?? ''}'.isNotEmpty) '${r['body']}', date(r['created_at'])].join(' · '),
            maxLines: 2, overflow: TextOverflow.ellipsis),
          onTap: () => choose([
            ('Xem người được đánh giá: ${r['reviewee_name'] ?? ''}', Icons.person_outline, member(r['reviewee_id'], r['reviewee_name'])),
            ('Xem người đánh giá: ${r['reviewer_name'] ?? ''}', Icons.rate_review_outlined, member(r['reviewer_id'], r['reviewer_name'])),
          ]),
        );
      default:
        return ListTile(
          leading: Icon(r['resolved'] == true ? Icons.check_circle_outline : Icons.flag_outlined,
            color: r['resolved'] == true ? const Color(0xFF2E9E6B) : const Color(0xFFD64545)),
          title: Text('${r['listing_title'] ?? 'Tin đã xóa'}', maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text('${r['reason'] ?? ''} · ${r['resolved'] == true ? 'Đã xử lý' : 'Chưa xử lý'} · ${date(r['created_at'])}',
            maxLines: 2, overflow: TextOverflow.ellipsis),
          onTap: r['listing_id'] == null ? null : listing(r['listing_id']),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.drill;
    return Scaffold(
      backgroundColor: soft,
      appBar: AppBar(title: Text(d.title)),
      body: FutureBuilder<Map<String, dynamic>>(
        future: data,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          if (snap.hasError) {
            return Center(child: TextButton(onPressed: () => setState(() => data = load()),
              child: Text('${friendly(snap.error!)} · Thử lại')));
          }
          final r = snap.data!;
          final kind = '${r['kind']}';
          final all = [for (final x in (r['rows'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
          final rows = filter.isEmpty ? all : all.where((x) => searchable(x).contains(filter)).toList();
          return Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 900), child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text([
                'Từ ${shortDay(d.from)} đến ${shortDay(d.to)}',
                if (d.subtitle != null) d.subtitle!,
                d.includeTeam ? 'gồm tin của đội' : 'không gồm tài khoản nội bộ',
              ].join(' · '), style: const TextStyle(color: muted, fontSize: 12)),
              const SizedBox(height: 4),
              Text('${countText(all.length)}${all.length >= 500 ? '+' : ''} mục', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: ink)),
              if (all.length >= 500) const Text('Chỉ hiện 500 mục đầu. Hãy chọn khoảng ngày ngắn hơn để xem hết.',
                style: TextStyle(color: muted, fontSize: 12)),
              const SizedBox(height: 10),
              if (all.length > 8) TextField(
                decoration: const InputDecoration(hintText: 'Lọc trong danh sách', prefixIcon: Icon(Icons.search), isDense: true),
                onChanged: (v) => setState(() => filter = v.trim().toLowerCase()),
              ),
              const SizedBox(height: 8),
              Container(
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: line)),
                child: rows.isEmpty
                  ? const Padding(padding: EdgeInsets.all(20), child: Text('Không có mục nào.', style: TextStyle(color: muted)))
                  : Column(children: [
                      for (var i = 0; i < rows.length; i++) ...[
                        if (i > 0) const Divider(height: 1, color: line),
                        tile(kind, rows[i]),
                      ],
                    ]),
              ),
              if (kind == 'conversation') const Padding(padding: EdgeInsets.only(top: 10),
                child: Text('Nội dung tin nhắn không hiện ở đây. Muốn đọc, mở mục Hội thoại (cần quyền đọc và được ghi nhật ký).',
                  style: TextStyle(color: muted, fontSize: 12))),
            ],
          )));
        },
      ),
    );
  }
}

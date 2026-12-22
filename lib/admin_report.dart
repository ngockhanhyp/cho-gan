part of 'passy_admin.dart';

/// Báo cáo quản trị: số liệu tăng trưởng để đội Passy họp và quyết định hướng đi.
/// Số liệu tính ở máy chủ (admin_growth_report), đã loại tài khoản nội bộ, tin thử và tin đã ẩn.
class AdminReportPage extends StatefulWidget {
  const AdminReportPage({super.key});
  @override
  State<AdminReportPage> createState() => _AdminReportPageState();
}

const _reportBlue = Color(0xFF3B6FD8);
const _reportGreen = Color(0xFF2E9E6B);
const _reportPurple = Color(0xFF8A5CD6);
const _reportAmber = Color(0xFFE0A100);
const _reportRed = Color(0xFFD64545);

class _DailyMetric {
  const _DailyMetric(this.key, this.label, this.color);
  final String key, label;
  final Color color;
}

/// Mỗi biểu đồ theo ngày mở danh sách chi tiết nào.
const _drillOfDaily = {
  'listings': 'new_listings', 'accounts': 'new_accounts', 'conversations': 'conversations',
  'messages': 'messages', 'active_users': 'active_users', 'deals': 'deals',
};

/// Khoảng giá khớp với phân bố giá ở máy chủ (theo thứ tự cột).
const _priceRanges = <int, (int?, int?)>{
  1: (0, 0), 2: (1, 99999), 3: (100000, 299999), 4: (300000, 999999), 5: (1000000, 4999999), 6: (5000000, null),
};

const _dailyMetrics = [
  _DailyMetric('listings', 'Tin mới', brand),
  _DailyMetric('accounts', 'Tài khoản mới', _reportBlue),
  _DailyMetric('conversations', 'Cuộc chat', _reportPurple),
  _DailyMetric('messages', 'Tin nhắn', _reportAmber),
  _DailyMetric('active_users', 'Người hoạt động', _reportGreen),
  _DailyMetric('deals', 'Giao dịch', _reportRed),
];

class _AdminReportPageState extends State<AdminReportPage> {
  int days = 30;
  /// Khoảng ngày tự chọn (theo lịch Việt Nam); null là đang dùng kỳ 7/30/90 ngày.
  DateTimeRange? range;
  bool includeTeam = false;
  String dailyKey = 'listings';
  Map<String, dynamic>? data;
  String? error;
  bool loading = true;

  @override
  void initState() { super.initState(); load(); }

  Future<void> load() async {
    setState(() { loading = true; error = null; });
    try {
      final r = await db.rpc('admin_growth_report', params: {
        'p_days': days, 'p_include_team': includeTeam,
        if (range != null) ...{'p_from': isoDay(range!.start), 'p_to': isoDay(range!.end)},
      });
      if (mounted) setState(() { data = Map<String, dynamic>.from(r as Map); loading = false; });
    } catch (failure, trace) {
      reportPassyError(failure, trace, 'admin_report:load');
      if (mounted) setState(() { error = friendly(failure); loading = false; });
    }
  }

  Map<String, dynamic> m(String key, [Map<String, dynamic>? from]) {
    final v = (from ?? data ?? const {})[key];
    return v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
  }

  List<Map<String, dynamic>> l(String key) {
    final v = (data ?? const {})[key];
    return v is List ? [for (final x in v) if (x is Map) Map<String, dynamic>.from(x)] : const [];
  }

  // ------------------------------------------------------------------ khung chung
  Widget panel({required String title, String? subtitle, Widget? trailing, required Widget child}) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: line)),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: ink)),
          if (subtitle != null) Padding(padding: const EdgeInsets.only(top: 2),
            child: Text(subtitle, style: const TextStyle(fontSize: 12, color: muted))),
        ])),
        if (trailing != null) trailing,
      ]),
      const SizedBox(height: 14),
      child,
    ]),
  );

  Widget columns(List<Widget> children, {double min = 340}) => LayoutBuilder(builder: (context, c) {
    final cols = (c.maxWidth / min).floor().clamp(1, math.max(1, children.length)).toInt();
    final w = (c.maxWidth - (cols - 1) * 12) / cols;
    return Wrap(spacing: 12, runSpacing: 12, children: [for (final x in children) SizedBox(width: w, child: x)]);
  });

  Widget deltaChip(Object? cur, Object? prev, {bool lowerIsBetter = false}) {
    final change = pctChange(cur, prev);
    final up = (change ?? 0) > 0;
    final good = change == null ? null : (lowerIsBetter ? !up : up);
    final color = change == null || change.abs() < 1 ? muted : (good! ? _reportGreen : _reportRed);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(color: color.withValues(alpha: .1), borderRadius: BorderRadius.circular(8)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (change != null && change.abs() >= 1) Icon(up ? Icons.arrow_upward : Icons.arrow_downward, size: 12, color: color),
        Text(pctText(change), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: color)),
      ]),
    );
  }

  Widget kpi(String label, String value, Object? cur, Object? prev, List<num> spark, Color color, {String? note, VoidCallback? onTap}) => Material(
    color: Colors.white, borderRadius: BorderRadius.circular(16),
    child: InkWell(borderRadius: BorderRadius.circular(16), onTap: onTap, child: Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: line)),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(child: Text(label, style: const TextStyle(fontSize: 13, color: muted, fontWeight: FontWeight.w600))),
        deltaChip(cur, prev),
        if (onTap != null) const Icon(Icons.chevron_right, size: 18, color: muted),
      ]),
      const SizedBox(height: 6),
      Text(value, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: ink)),
      Text(note ?? 'Kỳ trước: ${countText(prev)}', style: const TextStyle(fontSize: 12, color: muted)),
      const SizedBox(height: 10),
      SizedBox(height: 36, width: double.infinity, child: CustomPaint(painter: _SparkPainter(spark, color))),
    ]),
  )));

  Widget metric(String label, String value, {String? hint, Object? cur, Object? prev, bool lowerIsBetter = false, VoidCallback? onTap}) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(8),
    child: Padding(
    padding: const EdgeInsets.symmetric(vertical: 7),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: const TextStyle(fontSize: 13, color: ink)),
        if (hint != null) Text(hint, style: const TextStyle(fontSize: 11, color: muted)),
      ])),
      const SizedBox(width: 8),
      Text(value, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: ink)),
      if (prev != null) ...[const SizedBox(width: 6), deltaChip(cur, prev, lowerIsBetter: lowerIsBetter)],
      if (onTap != null) const Icon(Icons.chevron_right, size: 18, color: muted) else const SizedBox(width: 18),
    ]),
  ));

  Widget group(String title, IconData icon, Color color, List<Widget> rows) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: line)),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Container(width: 30, height: 30, decoration: BoxDecoration(color: color.withValues(alpha: .12), borderRadius: BorderRadius.circular(8)),
          child: Icon(icon, size: 18, color: color)),
        const SizedBox(width: 10),
        Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: ink)),
      ]),
      const SizedBox(height: 6),
      for (var i = 0; i < rows.length; i++) ...[
        if (i > 0) const Divider(height: 1, color: line),
        rows[i],
      ],
    ]),
  );

  Widget barRow(String label, num value, num max, Color color, {String? trailing, VoidCallback? onTap}) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(6),
    child: Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(children: [
      SizedBox(width: 120, child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: ink))),
      Expanded(child: LayoutBuilder(builder: (context, c) => Stack(children: [
        Container(height: 18, decoration: BoxDecoration(color: soft, borderRadius: BorderRadius.circular(5))),
        Container(height: 18, width: max == 0 ? 0 : c.maxWidth * (value / max).clamp(0, 1).toDouble(),
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(5))),
      ]))),
      SizedBox(width: 92, child: Text(trailing ?? countText(value), textAlign: TextAlign.right,
        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: ink))),
      if (onTap != null) const Icon(Icons.chevron_right, size: 16, color: muted),
    ]),
  ));

  Widget legend(List<(String, Color)> items) => Wrap(spacing: 14, runSpacing: 6, children: [
    for (final i in items) Row(mainAxisSize: MainAxisSize.min, children: [
      Container(width: 10, height: 10, decoration: BoxDecoration(color: i.$2, borderRadius: BorderRadius.circular(3))),
      const SizedBox(width: 6),
      Text(i.$1, style: const TextStyle(fontSize: 12, color: muted)),
    ]),
  ]);

  // ------------------------------------------------------------------ xem chi tiết
  String get fromDay => '${data?['from'] ?? ''}';
  String get toDay => '${data?['to'] ?? ''}';
  static String shiftDay(String iso, int days) {
    final d = DateTime.parse(iso);
    return isoDay(DateTime(d.year, d.month, d.day + days));
  }

  void drill(String metric, String title, {String? from, String? to, String? category, String? province,
      int? minPrice, int? maxPrice, String? subtitle}) {
    if (data == null) return;
    Navigator.push(context, MaterialPageRoute(builder: (_) => AdminReportDetailPage(drill: ReportDrill(
      metric, title, from ?? fromDay, to ?? toDay, includeTeam: includeTeam, category: category, province: province,
      minPrice: minPrice, maxPrice: maxPrice, subtitle: subtitle))));
  }

  /// Biểu đồ tương tác: rê chuột (hoặc nhấn giữ) để xem số, chạm để mở chi tiết.
  Widget tapChart({required double height, required CustomPainter Function(int? highlight) painter, required int count,
      required bool bars, required String Function(int index) tooltip, void Function(int index)? onTap}) =>
    _InteractiveChart(height: height, painter: painter, count: count, bars: bars, tooltip: tooltip, onTap: onTap);

  void chooseMetric(String title, List<(String, String)> metrics, {required String from, required String to}) {
    showModalBottomSheet<void>(context: context, showDragHandle: true, builder: (sheet) => SafeArea(child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15))),
        for (final m in metrics) ListTile(
          title: Text(m.$2), trailing: const Icon(Icons.chevron_right),
          onTap: () { Navigator.pop(sheet); drill(m.$1, '${m.$2} · $title', from: from, to: to); }),
      ],
    )));
  }

  // ------------------------------------------------------------------ các khối
  Widget toolbar() => Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
    SegmentedButton<int>(
      segments: const [
        ButtonSegment(value: 7, label: Text('7 ngày')),
        ButtonSegment(value: 30, label: Text('30 ngày')),
        ButtonSegment(value: 90, label: Text('90 ngày')),
      ],
      selected: range == null ? {days} : <int>{},
      emptySelectionAllowed: true,
      showSelectedIcon: false,
      onSelectionChanged: (s) { if (s.isEmpty) return; days = s.first; range = null; load(); },
    ),
    OutlinedButton.icon(
      onPressed: pickRange,
      style: range == null ? null : OutlinedButton.styleFrom(backgroundColor: brandSoft, foregroundColor: brand,
        side: const BorderSide(color: brand)),
      icon: const Icon(Icons.date_range_outlined, size: 18),
      label: Text(range == null ? 'Chọn ngày' : '${dayText(range!.start)} – ${dayText(range!.end)}'),
    ),
    PopupMenuButton<String>(
      tooltip: 'Kỳ chọn nhanh',
      onSelected: (key) {
        final (start, end) = quickRange(key, vietnamToday());
        range = DateTimeRange(start: start, end: end);
        load();
      },
      itemBuilder: (_) => [for (final e in quickRanges.entries) PopupMenuItem(value: e.key, child: Text(e.value))],
      child: const Padding(
        padding: EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text('Kỳ nhanh', style: TextStyle(color: brand, fontWeight: FontWeight.w600)),
          Icon(Icons.arrow_drop_down, color: brand),
        ]),
      ),
    ),
    FilterChip(
      label: const Text('Gồm tin của đội'),
      selected: includeTeam,
      onSelected: (v) { includeTeam = v; load(); },
      backgroundColor: Colors.white,
      side: const BorderSide(color: line),
    ),
    OutlinedButton.icon(
      onPressed: manageExclusions,
      icon: const Icon(Icons.manage_accounts_outlined, size: 18),
      label: const Text('Tài khoản nội bộ, tin thử'),
    ),
  ]);

  /// "14/12 – 20/12/2026 · so với 7/12 – 13/12".
  String periodText2() {
    final r = data!;
    final prevTo = shiftDay('${r['from']}', -1);
    final year = DateTime.tryParse('${r['to']}')?.year;
    return '${shortDay(r['from'])} – ${shortDay(r['to'])}${year == null ? '' : '/$year'}'
        ' · so với ${shortDay(r['previous_from'])} – ${shortDay(prevTo)}';
  }

  Widget sectionTitle(String title, String? subtitle) => Padding(
    padding: const EdgeInsets.only(top: 22, bottom: 10),
    child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
      Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: ink, letterSpacing: -.2)),
      if (subtitle != null) ...[
        const SizedBox(width: 12),
        Expanded(child: Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 12, color: muted))),
      ],
    ]),
  );

  Widget kpis() {
    final cur = m('current'), prev = m('previous');
    final daily = l('daily');
    List<num> s(String k) => [for (final d in daily) reportNum(d[k])];
    return columns(min: 240, [
      kpi('Giao dịch hoàn tất', countText(cur['deals']), cur['deals'], prev['deals'], s('deals'), _reportRed,
        note: 'Giá trị ${moneyShort(cur['gmv'])} · kỳ trước ${countText(prev['deals'])}',
        onTap: () => drill('deals', 'Giao dịch hoàn tất')),
      kpi('Tin đăng mới', countText(cur['new_listings']), cur['new_listings'], prev['new_listings'], s('listings'), brand,
        note: '${countText(cur['new_sellers'])} người bán · kỳ trước ${countText(prev['new_listings'])}',
        onTap: () => drill('new_listings', 'Tin đăng mới')),
      kpi('Tài khoản mới', countText(cur['new_accounts']), cur['new_accounts'], prev['new_accounts'], s('accounts'), _reportBlue,
        onTap: () => drill('new_accounts', 'Tài khoản mới')),
      kpi('Người mua hỏi', countText(cur['buyers']), cur['buyers'], prev['buyers'], s('conversations'), _reportPurple,
        note: '${countText(cur['conversations'])} cuộc chat · kỳ trước ${countText(prev['buyers'])} người',
        onTap: () => drill('buyers', 'Người mua hỏi')),
    ]);
  }

  Widget insights() {
    final items = reportInsights(data!);
    return panel(
      title: 'Điểm cần bàn',
      subtitle: 'Tự chọn từ những chỉ số lệch nhiều nhất so với kỳ trước',
      child: items.isEmpty
        ? const Text('Không có chỉ số nào lệch đáng kể.', style: TextStyle(color: muted))
        : Column(children: [
            for (final i in items) Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(switch (i.tone) { InsightTone.good => Icons.trending_up, InsightTone.warn => Icons.error_outline, InsightTone.info => Icons.lightbulb_outline },
                  size: 20, color: switch (i.tone) { InsightTone.good => _reportGreen, InsightTone.warn => _reportRed, InsightTone.info => _reportBlue }),
                const SizedBox(width: 10),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(i.title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: ink)),
                  Text(i.detail, style: const TextStyle(fontSize: 12, color: muted)),
                ])),
              ]),
            ),
          ]),
    );
  }

  Widget dailyChart() {
    final daily = l('daily');
    final metricDef = _dailyMetrics.firstWhere((x) => x.key == dailyKey);
    final values = [for (final d in daily) reportNum(d[dailyKey])];
    final total = values.fold<num>(0, (a, b) => a + b);
    return panel(
      title: 'Biến động theo ngày',
      subtitle: '${metricDef.label}: tổng ${countText(total)} trong ${daily.length} ngày',
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final x in _dailyMetrics) ChoiceChip(
            label: Text(x.label),
            selected: x.key == dailyKey,
            onSelected: (_) => setState(() => dailyKey = x.key),
            selectedColor: x.color.withValues(alpha: .15),
            backgroundColor: Colors.white,
            side: const BorderSide(color: line),
          ),
        ]),
        const SizedBox(height: 14),
        tapChart(height: 200, count: daily.length, bars: true,
          painter: (h) => _BarChartPainter(values, [for (final d in daily) shortDay(d['day'])], metricDef.color, highlight: h),
          tooltip: (i) => '${shortDay(daily[i]['day'])}\n${metricDef.label}: ${countText(values[i])}',
          onTap: (i) {
            final day = '${daily[i]['day']}';
            drill(_drillOfDaily[dailyKey]!, '${metricDef.label} ngày ${shortDay(day)}', from: day, to: day);
          }),
      ]),
    );
  }

  Widget cumulativeChart() {
    final daily = l('daily');
    return panel(
      title: 'Tăng trưởng lũy kế',
      subtitle: 'Tổng tài khoản và tổng tin đang tính vào báo cáo, cuối mỗi ngày',
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        legend([('Tài khoản', _reportBlue), ('Tin đăng', brand)]),
        const SizedBox(height: 10),
        tapChart(height: 200, count: daily.length, bars: false,
          painter: (h) => _LineChartPainter(
            [
              ([for (final d in daily) reportNum(d['accounts_total'])], _reportBlue),
              ([for (final d in daily) reportNum(d['listings_total'])], brand),
            ],
            [for (final d in daily) shortDay(d['day'])],
            highlight: h,
          ),
          tooltip: (i) => '${shortDay(daily[i]['day'])}\nTài khoản: ${countText(daily[i]['accounts_total'])}'
              '\nTin đăng: ${countText(daily[i]['listings_total'])}',
          onTap: (i) {
            final day = '${daily[i]['day']}';
            chooseMetric('Ngày ${shortDay(day)}', const [('new_accounts', 'Tài khoản mới'), ('new_listings', 'Tin đăng mới')],
              from: day, to: day);
          }),
      ]),
    );
  }

  Widget weeklyChart() {
    final weeks = l('weekly');
    return panel(
      title: '12 tuần gần nhất',
      subtitle: 'Mỗi điểm là một tuần (thứ Hai đến Chủ nhật)',
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        legend([('Tin mới', brand), ('Cuộc chat', _reportPurple), ('Người hoạt động', _reportGreen), ('Tài khoản mới', _reportBlue), ('Giao dịch', _reportRed)]),
        const SizedBox(height: 10),
        tapChart(height: 220, count: weeks.length, bars: false,
          tooltip: (i) {
            final w = weeks[i];
            return 'Tuần ${shortDay(w['wk'])}\nTin mới: ${countText(w['listings'])}\nCuộc chat: ${countText(w['conversations'])}'
                '\nNgười hoạt động: ${countText(w['active_users'])}\nTài khoản mới: ${countText(w['accounts'])}\nGiao dịch: ${countText(w['deals'])}';
          },
          painter: (h) => _LineChartPainter(
            [
              ([for (final w in weeks) reportNum(w['listings'])], brand),
              ([for (final w in weeks) reportNum(w['conversations'])], _reportPurple),
              ([for (final w in weeks) reportNum(w['active_users'])], _reportGreen),
              ([for (final w in weeks) reportNum(w['accounts'])], _reportBlue),
              ([for (final w in weeks) reportNum(w['deals'])], _reportRed),
            ],
            [for (final w in weeks) shortDay(w['wk'])],
            highlight: h,
          ),
          onTap: (i) {
            final from = '${weeks[i]['wk']}';
            final to = shiftDay(from, 6);
            chooseMetric('Tuần ${shortDay(from)} – ${shortDay(to)}', const [
              ('new_listings', 'Tin mới'), ('conversations', 'Cuộc chat'), ('active_users', 'Người hoạt động'),
              ('new_accounts', 'Tài khoản mới'), ('deals', 'Giao dịch'),
            ], from: from, to: to);
          }),
      ]),
    );
  }

  Widget funnel() {
    final f = m('funnel');
    final steps = [
      ('Tin đăng mới', f['listed'], 'funnel_listed'),
      ('Có người hỏi', f['asked'], 'funnel_asked'),
      ('Người mua nhắn tin', f['messaged'], 'funnel_messaged'),
      ('Có lịch hẹn', f['appointment'], 'funnel_appointment'),
      ('Bán được', f['sold'], 'funnel_sold'),
      ('Có đánh giá', f['reviewed'], 'funnel_reviewed'),
    ];
    final top = reportNum(f['listed']);
    const colors = [brand, Color(0xFFFF8A4C), _reportPurple, _reportBlue, _reportGreen, _reportAmber];
    return panel(
      title: 'Phễu tin đăng',
      subtitle: 'Tin đăng trong kỳ đi được tới bước nào',
      child: Column(children: [
        for (var i = 0; i < steps.length; i++)
          barRow(steps[i].$1, reportNum(steps[i].$2), top, colors[i],
            trailing: '${countText(steps[i].$2)} · ${ratioText(steps[i].$2, top)}',
            onTap: () => drill(steps[i].$3, 'Phễu: ${steps[i].$1}', subtitle: 'tin đăng trong kỳ')),
      ]),
    );
  }

  Widget metricGroups() {
    final cur = m('current'), prev = m('previous'), t = m('totals'), q = m('quality'), st = m('stickiness');
    String consign(Map<String, dynamic> x) => x.isEmpty ? '0' : countText(x.values.fold<num>(0, (a, b) => a + reportNum(b)));
    final channels = l('signup_channels');
    return columns(min: 320, [
      group('Tăng trưởng người dùng', Icons.groups_outlined, _reportBlue, [
        metric('Tài khoản (lũy kế)', countText(t['accounts'])),
        metric('Người hoạt động trong kỳ', countText(cur['active_users']), hint: 'Có đăng tin, chat, hẹn, đánh giá hoặc viết bài',
          cur: cur['active_users'], prev: prev['active_users'], onTap: () => drill('active_users', 'Người hoạt động')),
        metric('Hoạt động 7 ngày (WAU)', countText(st['wau']),
          onTap: () => drill('active_users', 'Hoạt động 7 ngày', from: shiftDay(toDay, -6))),
        metric('Hoạt động 30 ngày (MAU)', countText(st['mau']),
          onTap: () => drill('active_users', 'Hoạt động 30 ngày', from: shiftDay(toDay, -29))),
        metric('Hoạt động mỗi ngày (DAU trung bình)', '${st['dau_avg'] ?? 0}'),
        metric('Độ gắn bó DAU/MAU', ratioText(st['dau_avg'], st['mau']), hint: 'Facebook dùng chỉ số này; trên 20% là tốt'),
        metric('Đăng nhập trong 7 ngày', countText(t['signed_in_7d']), hint: '${countText(t['signed_in_30d'])} người trong 30 ngày'),
      ]),
      group('Nguồn cung (người bán)', Icons.inventory_2_outlined, brand, [
        metric('Tin đang bán', countText(t['active_listings']), hint: '${countText(t['reserved_listings'])} đang hẹn · ${countText(t['sold_listings'])} đã bán',
          onTap: () => drill('active_listings', 'Tin đang bán', subtitle: 'tất cả thời gian')),
        metric('Người bán có tin mới', countText(cur['new_sellers']), cur: cur['new_sellers'], prev: prev['new_sellers'],
          onTap: () => drill('new_sellers', 'Người bán có tin mới')),
        metric('Người bán lần đầu', countText(cur['first_time_sellers']), cur: cur['first_time_sellers'], prev: prev['first_time_sellers'],
          onTap: () => drill('first_time_sellers', 'Người bán lần đầu')),
        metric('Người bán quay lại', ratioText(t['repeat_sellers'], t['sellers']), hint: '${countText(t['repeat_sellers'])}/${countText(t['sellers'])} người bán đã đăng từ 2 tin',
          onTap: () => drill('repeat_sellers', 'Người bán quay lại', subtitle: 'tất cả thời gian')),
        metric('Giá trị tin mới', moneyShort(cur['new_listing_value']), cur: cur['new_listing_value'], prev: prev['new_listing_value'],
          onTap: () => drill('new_listings', 'Tin đăng mới')),
        metric('Giá trung vị tin mới', moneyShort(q['price_median'])),
        metric('Ảnh trung bình mỗi tin', '${q['photos_avg'] ?? 0}', hint: '${ratioText(q['three_photos'], q['listings'])} tin có từ 3 ảnh'),
        metric('Tin có điểm hẹn trên bản đồ', ratioText(q['pickup_point'], q['listings'])),
        metric('Tin nhận trả giá', ratioText(q['offers'], q['listings'])),
        metric('Tin có video', ratioText(q['video'], q['listings'])),
      ]),
      group('Nhu cầu (người mua)', Icons.shopping_bag_outlined, _reportPurple, [
        metric('Cuộc chat mới', countText(cur['conversations']), cur: cur['conversations'], prev: prev['conversations'],
          onTap: () => drill('conversations', 'Cuộc chat mới')),
        metric('Tin nhắn', countText(cur['messages']), cur: cur['messages'], prev: prev['messages'],
          onTap: () => drill('messages', 'Tin nhắn theo cuộc chat')),
        metric('Tin được hỏi trong kỳ', countText(cur['listings_asked']), cur: cur['listings_asked'], prev: prev['listings_asked'],
          onTap: () => drill('listings_asked', 'Tin được hỏi')),
        metric('Thời gian tới lượt hỏi đầu tiên', hoursText(cur['first_ask_hours_median']), hint: 'Trung vị, với tin đăng trong kỳ (Karrot theo dõi chỉ số này)',
          cur: cur['first_ask_hours_median'], prev: prev['first_ask_hours_median'], lowerIsBetter: true),
        metric('Lượt lưu tin', countText(t['favorites']), hint: '${countText(t['listings_favorited'])} tin được lưu (chưa có ngày lưu)',
          onTap: () => drill('listings_favorited', 'Tin được lưu', subtitle: 'tất cả thời gian')),
        metric('Tin quá 7 ngày chưa ai hỏi', countText(t['stale_listings']), hint: '${ratioText(t['stale_listings'], t['active_listings'])} tin đang bán',
          onTap: () => drill('stale', 'Tin quá 7 ngày chưa ai hỏi', subtitle: 'tính đến hôm nay')),
      ]),
      group('Kết nối và giao dịch', Icons.handshake_outlined, _reportGreen, [
        metric('Lịch hẹn mới', countText(cur['appointments']), cur: cur['appointments'], prev: prev['appointments'],
          onTap: () => drill('appointments', 'Lịch hẹn mới')),
        metric('Giá trị giao dịch (GMV)', moneyShort(cur['gmv']), cur: cur['gmv'], prev: prev['gmv'],
          onTap: () => drill('deals', 'Giao dịch hoàn tất')),
        metric('Tỷ lệ người bán trả lời', cur['reply_rate'] == null ? '—' : '${cur['reply_rate']}%', cur: cur['reply_rate'], prev: prev['reply_rate'],
          onTap: () => drill('conversations', 'Cuộc chat mới')),
        metric('Thời gian trả lời', hoursText(cur['reply_hours_median']), hint: 'Trung vị từ tin nhắn đầu tới lúc người bán trả lời',
          cur: cur['reply_hours_median'], prev: prev['reply_hours_median'], lowerIsBetter: true),
        metric('Đánh giá mới', countText(cur['reviews']), hint: cur['rating'] == null ? null : 'Trung bình ${cur['rating']} sao',
          cur: cur['reviews'], prev: prev['reviews'], onTap: () => drill('reviews', 'Đánh giá mới')),
      ]),
      group('An toàn và tin cậy', Icons.shield_outlined, _reportRed, [
        metric('Báo cáo vi phạm mới', countText(cur['reports']), cur: cur['reports'], prev: prev['reports'], lowerIsBetter: true,
          onTap: () => drill('reports', 'Báo cáo vi phạm')),
        metric('Báo cáo chưa xử lý', countText(t['reports_open'])),
        metric('Tin tự ẩn do bị báo cáo', countText(t['auto_hidden'])),
        metric('Tài khoản đang bị khóa', countText(t['suspended'])),
        metric('Lượt chặn giữa người dùng', countText(t['blocks'])),
      ]),
      group('Kênh, cộng đồng và dịch vụ', Icons.campaign_outlined, _reportAmber, [
        for (final c in channels) metric('Đăng ký bằng ${c['name'] == 'email' ? 'email' : c['name']}', countText(c['accounts'])),
        metric('Bật thông báo đẩy', ratioText(t['push_users'], t['accounts']), hint: '${countText(t['push_users'])} người'),
        metric('Nhóm cộng đồng', countText(t['communities'])),
        metric('Bài cộng đồng mới', countText(cur['community_posts']), cur: cur['community_posts'], prev: prev['community_posts']),
        metric('Đơn ký gửi (tất cả)', consign(m('consignments', t))),
        metric('Yêu cầu quyên góp (tất cả)', consign(m('donations', t))),
      ]),
    ]);
  }

  Widget regions() {
    final rows = l('provinces');
    final max = rows.fold<num>(0, (a, b) => math.max(a, reportNum(b['listings'])));
    return panel(
      title: 'Khu vực',
      subtitle: 'Tỉnh, thành có nhiều tin nhất · tỷ lệ tin được hỏi',
      child: rows.isEmpty ? const Text('Chưa có dữ liệu.', style: TextStyle(color: muted)) : Column(children: [
        for (final r in rows) barRow('${r['name']}', reportNum(r['listings']), max, _reportBlue,
          trailing: '${countText(r['listings'])} · ${ratioText(r['asked'], r['listings'])}',
          onTap: () => drill('catalog', 'Tin ở ${r['name']}', province: '${r['name']}', subtitle: 'tất cả tin đang tính')),
      ]),
    );
  }

  Widget categories() {
    final rows = l('categories');
    return panel(
      title: 'Danh mục',
      subtitle: 'Tin đang tính, tin mới trong kỳ, tỷ lệ được hỏi, đã bán và giá trung vị',
      child: rows.isEmpty ? const Text('Chưa có dữ liệu.', style: TextStyle(color: muted)) : SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          showCheckboxColumn: false,
          headingRowHeight: 36, dataRowMinHeight: 34, dataRowMaxHeight: 40, columnSpacing: 22, horizontalMargin: 0,
          headingTextStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: muted),
          dataTextStyle: const TextStyle(fontSize: 13, color: ink),
          columns: const [
            DataColumn(label: Text('Danh mục')), DataColumn(label: Text('Tin'), numeric: true),
            DataColumn(label: Text('Mới'), numeric: true), DataColumn(label: Text('Được hỏi'), numeric: true),
            DataColumn(label: Text('Đã bán'), numeric: true), DataColumn(label: Text('Giá trung vị'), numeric: true),
          ],
          rows: [for (final c in rows) DataRow(
            onSelectChanged: (_) => drill('catalog', 'Danh mục ${c['name']}', category: '${c['name']}', subtitle: 'tất cả tin đang tính'),
            cells: [
            DataCell(Text('${c['name']}')), DataCell(Text(countText(c['listings']))), DataCell(Text(countText(c['new_listings']))),
            DataCell(Text(ratioText(c['asked'], c['listings']))), DataCell(Text(countText(c['sold']))),
            DataCell(Text(c['price_median'] == null ? '—' : moneyShort(c['price_median']))),
          ])],
        ),
      ),
    );
  }

  Widget prices() {
    final rows = l('prices');
    final max = rows.fold<num>(0, (a, b) => math.max(a, reportNum(b['listings'])));
    return panel(
      title: 'Phân bố giá',
      subtitle: 'Số tin theo khoảng giá',
      child: Column(children: [for (final r in rows) barRow('${r['label']}', reportNum(r['listings']), max, _reportAmber,
        onTap: () {
          final range = _priceRanges[reportNum(r['ord']).toInt()];
          drill('catalog', 'Giá ${r['label']}', minPrice: range?.$1, maxPrice: range?.$2, subtitle: 'tất cả tin đang tính');
        })]),
    );
  }

  Widget hours() {
    final rows = l('hours');
    return panel(
      title: 'Giờ hoạt động',
      subtitle: 'Số hành động theo giờ trong kỳ, giờ Việt Nam. Hợp để chọn giờ đăng bài, gửi thông báo',
      child: tapChart(height: 160, count: rows.length, bars: true,
        painter: (h) => _BarChartPainter([for (final r in rows) reportNum(r['actions'])], [for (final r in rows) '${r['hour']}h'],
          _reportGreen, highlight: h),
        tooltip: (i) => '${rows[i]['hour']}:00–${rows[i]['hour']}:59\n${countText(rows[i]['actions'])} hành động'),
    );
  }

  Widget cohorts() {
    final rows = l('cohorts');
    final maxLen = rows.fold<int>(0, (a, b) => math.max(a, (b['kept'] as List? ?? const []).length));
    Color shade(num v) => Color.lerp(const Color(0xFFF1F5FD), _reportBlue, (v / 100).clamp(0, 1).toDouble())!;
    return panel(
      title: 'Giữ chân người dùng',
      subtitle: 'Nhóm theo tuần đăng ký: % người còn hoạt động ở tuần 0, 1, 2… sau đó',
      child: rows.isEmpty ? const Text('Chưa có người đăng ký trong 8 tuần qua.', style: TextStyle(color: muted)) : SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const SizedBox(width: 110, child: Text('Tuần đăng ký', style: TextStyle(fontSize: 11, color: muted, fontWeight: FontWeight.w700))),
            for (var i = 0; i < maxLen; i++) SizedBox(width: 46, child: Text('T$i', textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 11, color: muted, fontWeight: FontWeight.w700))),
          ]),
          const SizedBox(height: 4),
          for (final c in rows) Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(children: [
              InkWell(
                onTap: () => drill('new_accounts', 'Đăng ký tuần ${shortDay(c['week'])}', from: '${c['week']}', to: shiftDay('${c['week']}', 6)),
                child: SizedBox(width: 110, child: Text('${shortDay(c['week'])} · ${countText(c['size'])} người ›',
                  style: const TextStyle(fontSize: 12, color: _reportBlue, fontWeight: FontWeight.w600)))),
              for (final v in (c['kept'] as List? ?? const [])) Container(
                width: 44, height: 28, margin: const EdgeInsets.only(right: 2),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: shade(reportNum(v)), borderRadius: BorderRadius.circular(5)),
                child: Text('${reportNum(v).round()}%', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700,
                  color: reportNum(v) > 55 ? Colors.white : ink)),
              ),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget listingList(String title, String subtitle, List<Map<String, dynamic>> rows, String Function(Map<String, dynamic>) right,
      {required void Function(Map<String, dynamic> row) onRow, VoidCallback? onAll}) => panel(
    title: title, subtitle: subtitle,
    trailing: onAll == null ? null : TextButton(onPressed: onAll, child: const Text('Xem tất cả')),
    child: rows.isEmpty ? const Text('Không có tin nào.', style: TextStyle(color: muted)) : Column(children: [
      for (final r in rows) InkWell(onTap: () => onRow(r), child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${r['title'] ?? r['name'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: ink)),
            if (r['category'] != null || r['price'] != null) Text(
              [if (r['category'] != null) '${r['category']}', if (r['price'] != null) money(r['price'])].join(' · '),
              style: const TextStyle(fontSize: 11, color: muted)),
          ])),
          const SizedBox(width: 10),
          Text(right(r), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: ink)),
          const Icon(Icons.chevron_right, size: 16, color: muted),
        ]),
      )),
    ]),
  );

  Widget notMeasured() => panel(
    title: 'Chưa đo được',
    subtitle: 'Cần thêm vào app để báo cáo đủ như các sàn lớn',
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: const [
      _Gap('Lượt xem tin', 'Đếm mỗi lần mở trang tin, để tính tỷ lệ xem → hỏi như Shopee, Karrot.'),
      _Gap('Lượt tìm kiếm và tìm không ra', 'Ghi từ khóa và số kết quả, để biết người mua cần gì mà sàn chưa có.'),
      _Gap('Nguồn đăng ký', 'Ghi người dùng đến từ đâu (Facebook, Zalo, bạn giới thiệu, tìm Google).'),
      _Gap('Ngày bán và ngày lưu tin', 'Hiện chỉ biết tin đã bán và lượt lưu tổng, chưa biết vào ngày nào.'),
      _Gap('Doanh thu của Passy', 'Phí ký gửi và dịch vụ trả phí khi có, để tính doanh thu như báo cáo tài chính.'),
    ]),
  );

  Widget footnote() {
    final x = m('excluded');
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 24),
      child: Text(
        'Đã loại khỏi báo cáo: ${countText(x['internal_accounts'])} tài khoản nội bộ'
        '${includeTeam ? '' : ' cùng ${countText(x['team_listings'])} tin của họ'}, '
        '${countText(x['test_listings'])} tin thử, ${countText(x['hidden_listings'])} tin đã ẩn hoặc bị gỡ. '
        'Ngày tính theo giờ Việt Nam. Cập nhật lúc ${_time(data?['generated_at'])}.',
        style: const TextStyle(fontSize: 12, color: muted)),
    );
  }

  String _time(Object? iso) {
    final d = DateTime.tryParse('${iso ?? ''}')?.toUtc().add(const Duration(hours: 7));
    if (d == null) return '';
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(d.hour)}:${two(d.minute)} ${d.day}/${d.month}/${d.year}';
  }

  static String dayText(DateTime d) => '${d.day}/${d.month}/${d.year}';

  Future<void> pickRange() async {
    final today = vietnamToday();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2025, 1, 1),
      lastDate: today,
      currentDate: today,
      initialDateRange: range ?? DateTimeRange(start: DateTime(today.year, today.month, today.day - days + 1), end: today),
      helpText: 'Chọn khoảng ngày xem báo cáo',
      saveText: 'Xem báo cáo',
      fieldStartLabelText: 'Từ ngày',
      fieldEndLabelText: 'Đến ngày',
    );
    if (picked == null || !mounted) return;
    if (picked.end.difference(picked.start).inDays > 365) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Chọn tối đa 366 ngày mỗi lần.')));
      return;
    }
    range = DateTimeRange(start: DateUtils.dateOnly(picked.start), end: DateUtils.dateOnly(picked.end));
    load();
  }

  Future<void> manageExclusions() async {
    final changed = await showDialog<bool>(context: context, builder: (_) => const _ReportExclusionsDialog());
    if (changed == true) load();
  }

  @override
  Widget build(BuildContext context) {
    if (loading && data == null) return const Center(child: CircularProgressIndicator());
    if (error != null && data == null) {
      return Center(child: TextButton(onPressed: load, child: Text('$error · Thử lại')));
    }
    final top = l('top_listings'), stale = l('stale'), sellers = l('top_sellers');
    return RefreshIndicator(
      onRefresh: load,
      child: ListView(padding: EdgeInsets.symmetric(
          horizontal: math.max(16, (MediaQuery.sizeOf(context).width - 264 - 1280) / 2), vertical: 20), children: [
        toolbar(),
        if (loading) const Padding(padding: EdgeInsets.only(top: 10), child: LinearProgressIndicator(minHeight: 2)),
        if (error != null) Padding(padding: const EdgeInsets.only(top: 10),
          child: Text('Chưa tải lại được: $error', style: const TextStyle(color: _reportRed))),
        sectionTitle('Tổng quan', periodText2()),
        kpis(),
        const SizedBox(height: 12),
        columns(min: 420, [insights(), funnel()]),
        sectionTitle('Xu hướng', 'Rê chuột hoặc nhấn giữ để xem số, bấm để mở chi tiết'),
        columns(min: 420, [dailyChart(), cumulativeChart()]),
        const SizedBox(height: 12),
        weeklyChart(),
        sectionTitle('Chỉ số chi tiết', 'Bấm vào dòng có dấu › để xem danh sách'),
        metricGroups(),
        sectionTitle('Phân tích', 'Khu vực, danh mục, giá, giờ hoạt động và giữ chân người dùng'),
        columns(min: 420, [regions(), categories()]),
        const SizedBox(height: 12),
        columns(min: 420, [prices(), hours()]),
        const SizedBox(height: 12),
        cohorts(),
        sectionTitle('Danh sách cần chú ý', null),
        columns(min: 320, [
          listingList('Tin được hỏi nhiều', 'Trong kỳ', top, (r) => '${countText(r['asks'])} lượt hỏi',
            onRow: (r) => openReportListing(context, '${r['id']}'),
            onAll: () => drill('listings_asked', 'Tin được hỏi')),
          listingList('Quá 7 ngày chưa ai hỏi', 'Tin cũ nhất trước', stale, (r) => '${countText(r['age_days'])} ngày',
            onRow: (r) => openReportListing(context, '${r['id']}'),
            onAll: () => drill('stale', 'Tin quá 7 ngày chưa ai hỏi', subtitle: 'tính đến hôm nay')),
          listingList('Người bán tích cực', 'Nhiều tin mới nhất trong kỳ', sellers, (r) => '${countText(r['listings'])} tin · ${countText(r['sold'])} bán',
            onRow: (r) => openReportMember(context, '${r['id']}', '${r['name'] ?? 'Thành viên'}'),
            onAll: () => drill('new_sellers', 'Người bán có tin mới')),
        ]),
        const SizedBox(height: 12),
        notMeasured(),
        const SizedBox(height: 12),
        footnote(),
      ]),
    );
  }
}

class _Gap extends StatelessWidget {
  const _Gap(this.title, this.detail);
  final String title, detail;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Padding(padding: EdgeInsets.only(top: 2), child: Icon(Icons.add_chart, size: 16, color: muted)),
      const SizedBox(width: 8),
      Expanded(child: Text.rich(TextSpan(children: [
        TextSpan(text: '$title: ', style: const TextStyle(fontWeight: FontWeight.w700, color: ink)),
        TextSpan(text: detail, style: const TextStyle(color: muted)),
      ]), style: const TextStyle(fontSize: 13))),
    ]),
  );
}

/// Đánh dấu tài khoản nội bộ và tin thử để loại khỏi báo cáo.
class _ReportExclusionsDialog extends StatefulWidget {
  const _ReportExclusionsDialog();
  @override
  State<_ReportExclusionsDialog> createState() => _ReportExclusionsDialogState();
}

class _ReportExclusionsDialogState extends State<_ReportExclusionsDialog> {
  Map<String, dynamic>? data;
  String? error;
  bool changed = false;
  final busy = <String>{};

  @override
  void initState() { super.initState(); load(); }

  Future<void> load() async {
    try {
      final r = await db.rpc('admin_report_exclusions');
      if (mounted) setState(() => data = Map<String, dynamic>.from(r as Map));
    } catch (failure, trace) {
      reportPassyError(failure, trace, 'admin_report:exclusions');
      if (mounted) setState(() => error = friendly(failure));
    }
  }

  Future<void> toggle(String kind, String id, bool exclude) async {
    setState(() => busy.add(id));
    try {
      await db.rpc('admin_set_report_exclusion', params: {
        'p_kind': kind, 'p_target': id, 'p_excluded': exclude, 'p_reason': exclude ? 'Đánh dấu từ trang báo cáo' : ''});
      changed = true;
      await load();
    } catch (failure, trace) {
      reportPassyError(failure, trace, 'admin_report:toggle');
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendly(failure))));
    } finally {
      if (mounted) setState(() => busy.remove(id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final accounts = [for (final x in (data?['accounts'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
    return AlertDialog(
      title: const Text('Tài khoản nội bộ'),
      content: SizedBox(width: 520, height: 480, child: data == null
        ? Center(child: error == null ? const CircularProgressIndicator() : Text(error!))
        : ListView(children: [
            const Text('Tài khoản nội bộ không được tính vào báo cáo. Nhân sự có quyền quản trị tự động được tính là nội bộ. '
              'Bật công tắc cho tài khoản của đội hoặc tài khoản dùng để thử. Tin có tiêu đề bắt đầu bằng "test", "demo", "tin thử" cũng tự bị loại.',
              style: TextStyle(fontSize: 12, color: muted)),
            const SizedBox(height: 8),
            for (final a in accounts) SwitchListTile(
              dense: true, contentPadding: EdgeInsets.zero,
              value: a['internal'] == true,
              title: Text('${a['name'] ?? 'Chưa đặt tên'}'),
              subtitle: Text('${countText(a['listings'])} tin${a['why'] == null ? '' : ' · ${a['why']}'}'),
              onChanged: busy.contains(a['id']) || (a['internal'] == true && a['manual'] != true)
                ? null
                : (v) => toggle('account', '${a['id']}', v),
            ),
          ])),
      actions: [TextButton(onPressed: () => Navigator.pop(context, changed), child: const Text('Xong'))],
    );
  }
}

// ------------------------------------------------------------------ biểu đồ tự vẽ
class _SparkPainter extends CustomPainter {
  _SparkPainter(this.values, this.color);
  final List<num> values;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;
    final max = values.fold<num>(0, (a, b) => math.max(a, b)).toDouble();
    final dx = size.width / (values.length - 1);
    double y(num v) => size.height - (max == 0 ? 0 : v / max * (size.height - 2)) - 1;
    final path = ui.Path()..moveTo(0, y(values.first));
    for (var i = 1; i < values.length; i++) { path.lineTo(dx * i, y(values[i])); }
    final fill = ui.Path.from(path)..lineTo(size.width, size.height)..lineTo(0, size.height)..close();
    canvas.drawPath(fill, Paint()..color = color.withValues(alpha: .12));
    canvas.drawPath(path, Paint()..color = color..style = PaintingStyle.stroke..strokeWidth = 2..strokeJoin = StrokeJoin.round);
  }
  @override
  bool shouldRepaint(covariant _SparkPainter old) => !listEquals(old.values, values) || old.color != color;
}

double _niceMax(double v) {
  if (v <= 0) return 1;
  final mag = math.pow(10, (math.log(v) / math.ln10).floor()).toDouble();
  for (final m in [1, 2, 2.5, 5, 10]) {
    if (v <= m * mag) return m * mag;
  }
  return 10 * mag;
}

void _drawText(Canvas canvas, String text, Offset at, {double size = 10, Color color = muted, TextAlign align = TextAlign.left, double width = 40}) {
  final tp = TextPainter(text: TextSpan(text: text, style: TextStyle(fontSize: size, color: color)),
    textDirection: TextDirection.ltr, textAlign: align)..layout(minWidth: width, maxWidth: width);
  tp.paint(canvas, at);
}

/// Trục chung: lưới ngang 4 vạch và nhãn trục.
Rect _axes(Canvas canvas, Size size, double max, List<String> labels, {bool centered = true}) {
  const left = 36.0, bottom = 20.0;
  final plot = Rect.fromLTRB(left, 6, size.width - 4, size.height - bottom);
  final grid = Paint()..color = line..strokeWidth = 1;
  for (var i = 0; i <= 4; i++) {
    final y = plot.bottom - plot.height * i / 4;
    canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), grid);
    _drawText(canvas, countText(max * i / 4), Offset(0, y - 6), align: TextAlign.right, width: left - 6);
  }
  if (labels.isNotEmpty) {
    final step = (labels.length / math.max(1, (plot.width / 46).floor())).ceil().clamp(1, labels.length).toInt();
    final slot = plot.width / (centered ? labels.length : math.max(1, labels.length - 1));
    for (var i = 0; i < labels.length; i += step) {
      final x = plot.left + (centered ? slot * (i + .5) : slot * i);
      _drawText(canvas, labels[i], Offset(x - 22, plot.bottom + 5), align: TextAlign.center, width: 44);
    }
  }
  return plot;
}

class _BarChartPainter extends CustomPainter {
  _BarChartPainter(this.values, this.labels, this.color, {this.highlight});
  final List<num> values;
  final List<String> labels;
  final Color color;
  final int? highlight;
  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    final max = _niceMax(values.fold<num>(0, (a, b) => math.max(a, b)).toDouble());
    final plot = _axes(canvas, size, max, labels);
    final slot = plot.width / values.length;
    final w = math.max(1.0, math.min(28.0, slot * .7));
    final paint = Paint()..color = color;
    final dim = Paint()..color = color.withValues(alpha: .35);
    for (var i = 0; i < values.length; i++) {
      final h = plot.height * values[i] / max;
      final x = plot.left + slot * i + (slot - w) / 2;
      if (i == highlight) {
        canvas.drawRect(Rect.fromLTWH(plot.left + slot * i, plot.top, slot, plot.height), Paint()..color = soft);
      }
      canvas.drawRRect(RRect.fromRectAndCorners(Rect.fromLTWH(x, plot.bottom - h, w, h),
        topLeft: const Radius.circular(3), topRight: const Radius.circular(3)),
        highlight == null || highlight == i ? paint : dim);
    }
  }
  @override
  bool shouldRepaint(covariant _BarChartPainter old) =>
      !listEquals(old.values, values) || old.color != color || old.highlight != highlight;
}

class _LineChartPainter extends CustomPainter {
  _LineChartPainter(this.series, this.labels, {this.highlight});
  final List<(List<num>, Color)> series;
  final List<String> labels;
  final int? highlight;
  @override
  void paint(Canvas canvas, Size size) {
    final all = [for (final s in series) ...s.$1];
    if (all.isEmpty) return;
    final max = _niceMax(all.fold<num>(0, (a, b) => math.max(a, b)).toDouble());
    final plot = _axes(canvas, size, max, labels, centered: false);
    final n = series.fold<int>(0, (a, s) => math.max(a, s.$1.length));
    if (highlight != null && n > 0) {
      final hx = plot.left + (n == 1 ? 0.0 : plot.width / (n - 1)) * highlight!;
      canvas.drawLine(Offset(hx, plot.top), Offset(hx, plot.bottom), Paint()..color = muted.withValues(alpha: .5)..strokeWidth = 1);
    }
    for (final s in series) {
      final v = s.$1;
      if (v.isEmpty) continue;
      final dx = v.length == 1 ? 0.0 : plot.width / (v.length - 1);
      Offset p(int i) => Offset(plot.left + dx * i, plot.bottom - plot.height * v[i] / max);
      final path = ui.Path()..moveTo(p(0).dx, p(0).dy);
      for (var i = 1; i < v.length; i++) { path.lineTo(p(i).dx, p(i).dy); }
      canvas.drawPath(path, Paint()..color = s.$2..style = PaintingStyle.stroke..strokeWidth = 2.2..strokeJoin = StrokeJoin.round);
      for (var i = 0; i < v.length; i++) {
        if (i == highlight) {
          canvas.drawCircle(p(i), 5, Paint()..color = Colors.white);
          canvas.drawCircle(p(i), 4, Paint()..color = s.$2);
        } else if (v.length <= 16) {
          canvas.drawCircle(p(i), 3, Paint()..color = s.$2);
        }
      }
    }
  }
  @override
  bool shouldRepaint(covariant _LineChartPainter old) => true;
}

/// Khung biểu đồ: rê chuột hoặc nhấn giữ hiện ô số liệu, chạm để mở chi tiết.
class _InteractiveChart extends StatefulWidget {
  const _InteractiveChart({required this.height, required this.painter, required this.count,
    required this.bars, required this.tooltip, this.onTap});
  final double height;
  final CustomPainter Function(int? highlight) painter;
  final int count;
  final bool bars;
  final String Function(int index) tooltip;
  final void Function(int index)? onTap;
  @override
  State<_InteractiveChart> createState() => _InteractiveChartState();
}

class _InteractiveChartState extends State<_InteractiveChart> {
  int? hover;
  static const _left = 36.0;

  int? indexAt(double dx, double width) {
    final plotWidth = width - _left - 4;
    if (widget.count == 0 || plotWidth <= 0) return null;
    final x = dx - _left;
    final i = widget.bars
        ? (x / (plotWidth / widget.count)).floor()
        : (widget.count == 1 ? 0 : (x / (plotWidth / (widget.count - 1))).round());
    return i >= 0 && i < widget.count ? i : null;
  }

  double centerOf(int i, double width) {
    final plotWidth = width - _left - 4;
    return widget.bars
        ? _left + plotWidth / widget.count * (i + .5)
        : _left + (widget.count == 1 ? 0 : plotWidth / (widget.count - 1) * i);
  }

  void set(int? i) { if (i != hover) setState(() => hover = i); }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
    final w = c.maxWidth;
    const tipWidth = 168.0;
    final h = hover;
    return MouseRegion(
      cursor: widget.onTap == null ? MouseCursor.defer : SystemMouseCursors.click,
      onHover: (e) => set(indexAt(e.localPosition.dx, w)),
      onExit: (_) => set(null),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: widget.onTap == null ? null : (d) {
          final i = indexAt(d.localPosition.dx, w);
          if (i != null) widget.onTap!(i);
        },
        onLongPressStart: (d) => set(indexAt(d.localPosition.dx, w)),
        onLongPressMoveUpdate: (d) => set(indexAt(d.localPosition.dx, w)),
        onLongPressEnd: (_) => set(null),
        child: SizedBox(height: widget.height, width: double.infinity, child: Stack(clipBehavior: Clip.none, children: [
          Positioned.fill(child: CustomPaint(painter: widget.painter(h))),
          if (h != null) Positioned(
            top: 0,
            left: (centerOf(h, w) + 10 + tipWidth > w ? centerOf(h, w) - 10 - tipWidth : centerOf(h, w) + 10)
                .clamp(0.0, math.max(0.0, w - tipWidth)),
            child: IgnorePointer(child: Container(
              width: tipWidth,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFF1F2733), borderRadius: BorderRadius.circular(8),
                boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 8, offset: Offset(0, 2))],
              ),
              child: Text(widget.tooltip(h), style: const TextStyle(color: Colors.white, fontSize: 12, height: 1.4)),
            )),
          ),
        ])),
      ),
    );
  });
}

part of 'cloud_app.dart';

class TradePreview extends StatefulWidget {
  const TradePreview({super.key});

  @override
  State<TradePreview> createState() => _TradePreview();
}

class _TradePreview extends State<TradePreview> {
  bool seller = true, sellerDone = false, buyerDone = false;
  bool notifications = false, reminded = false, booked = true;
  String? outcome, proposedTime;
  String meetingTime = '18:30';
  final reviews = <bool, int>{};
  int hours = -1;

  bool get verified => sellerDone && buyerDone;
  bool get pending => booked && !sellerDone && outcome == null && proposedTime == null;
  bool get overdue => pending && hours >= 24;

  void advance(int value) {
    setState(() => hours = value);
    if (notifications && pending && !reminded && value >= 0) {
      reminded = true;
      notice(context, 'Đã qua giờ hẹn. Bạn đã giao dịch chưa?');
      unawaited(showInboxNotification('Đã qua giờ hẹn. Mở Passy để cập nhật kết quả.'));
    }
  }

  void restart() => setState(() {
    sellerDone = buyerDone = reminded = false;
    booked = true;
    outcome = proposedTime = null;
    meetingTime = '18:30';
    reviews.clear();
    hours = -1;
  });

  @override
  Widget build(BuildContext context) {
    final status = sellerDone ? 'Đã bán' : booked ? 'Đang hẹn' : 'Đang bán';
    return Scaffold(
      appBar: AppBar(title: const Text('Thử luồng giao dịch')),
      body: PageBody(
        maxWidth: 720,
        children: [
          const SectionTitle('Ghế gỗ · 350.000 đ',
              sub: 'Dữ liệu mẫu · Đổi vai để thử cả hai phía'),
          Wrap(spacing: 8, children: [
            ChoiceChip(label: const Text('Người bán'), selected: seller,
                onSelected: (_) => setState(() => seller = true)),
            ChoiceChip(label: const Text('Người mua'), selected: !seller,
                onSelected: (_) => setState(() => seller = false)),
            TextButton(onPressed: restart, child: const Text('Làm lại')),
          ]),
          SwitchListTile(
            title: const Text('Nhắc sau giờ hẹn'),
            value: notifications,
            onChanged: (value) async {
              if (value && inboxNotificationsAvailable) {
                await requestInboxNotifications();
              }
              if (mounted) setState(() => notifications = value);
            },
          ),
          Wrap(spacing: 8, children: [
            OutlinedButton(onPressed: () => advance(0), child: const Text('Qua giờ hẹn')),
            OutlinedButton(onPressed: () => advance(24), child: const Text('Sau 24 giờ')),
          ]),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const SectionTitle('Trò chuyện với Mai'),
                Text(status, style: const TextStyle(fontWeight: FontWeight.w800)),
                const SizedBox(height: 8),
                Text(verified ? 'Giao dịch đã xác minh'
                    : sellerDone ? 'Đã giao món · chờ người mua xác nhận'
                    : buyerDone ? 'Người mua đã nhận món · chờ người bán chốt'
                    : outcome ?? (hours < 0 ? 'Đã hẹn $meetingTime · Sảnh chung cư'
                    : 'Đã qua giờ hẹn. Hai bên có giao dịch không?')),
                if (proposedTime != null) ...[
                  Text('Lịch mới lúc $proposedTime · Chờ xác nhận'),
                  if (!seller)
                    FilledButton(onPressed: () => setState(() {
                      meetingTime = proposedTime!;
                      proposedTime = outcome = null;
                      booked = true;
                      hours = -1;
                      reminded = false;
                    }), child: const Text('Đồng ý lịch mới')),
                ],
                if (outcome == null && proposedTime == null && booked && hours >= 0)
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    if (seller && !sellerDone)
                      FilledButton(onPressed: () => setState(() => sellerDone = true),
                          child: const Text('Đã bán cho Mai')),
                    if (!seller && !buyerDone)
                      FilledButton(onPressed: () => setState(() => buyerDone = true),
                          child: const Text('Đã nhận món')),
                    if (!sellerDone && !buyerDone) ...[
                      OutlinedButton(onPressed: () => setState(() {
                        booked = false;
                        outcome = 'Hai bên không giao dịch';
                      }), child: const Text('Không giao dịch')),
                      if (seller) TextButton(onPressed: _reschedule, child: const Text('Đổi lịch')),
                      TextButton(onPressed: _reportNoShow, child: const Text('Báo không đến')),
                    ],
                    if (verified)
                      if (reviews[seller] case final score?)
                        Text('Bạn đã đánh giá $score/5')
                      else
                        TextButton(onPressed: _review, child: const Text('Đánh giá giao dịch')),
                  ]),
              ]),
            ),
          ),
          const SizedBox(height: 12),
          ListTile(
            title: const Text('Tin của tôi · Ghế gỗ'),
            subtitle: Text(overdue ? '$status · Cần cập nhật' : status),
            trailing: overdue ? const Icon(Icons.schedule, color: brand) : null,
          ),
          ListTile(
            title: const Text('Người hỏi khác'),
            subtitle: Text(sellerDone ? 'Món đã bán' : booked
                ? 'Món đang hẹn với người khác' : 'Món đang bán'),
          ),
        ],
      ),
    );
  }

  Future<void> _reschedule() async {
    final time = await showTimePicker(context: context,
        initialTime: const TimeOfDay(hour: 18, minute: 30));
    if (time == null || !mounted) return;
    setState(() {
      hours = -1;
      reminded = false;
      proposedTime = time.format(context);
    });
  }

  Future<void> _review() async {
    final role = seller;
    final score = await showDialog<int>(context: context, builder: (dialog) =>
      SimpleDialog(
        title: const Text('Đánh giá giao dịch'),
        children: [
          for (var stars = 5; stars >= 1; stars--)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialog, stars),
              child: Text('$stars / 5 sao'),
            ),
        ],
      ));
    if (mounted && score != null) setState(() => reviews[role] = score);
  }

  Future<void> _reportNoShow() async {
    final confirmed = await showDialog<bool>(context: context, builder: (dialog) =>
      AlertDialog(
        title: const Text('Báo đối phương không đến?'),
        content: const Text('Bản thử sẽ lưu kết quả trong phiên này.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('Quay lại')),
          FilledButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('Gửi báo cáo')),
        ],
      ));
    if (confirmed == true && mounted) setState(() {
      booked = false;
      outcome = 'Đã ghi nhận báo cáo không đến';
    });
  }
}

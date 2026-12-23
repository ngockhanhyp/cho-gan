part of 'cloud_app.dart';

const _exactKey = 'passy_stage_exact_pickup';

/// During the trial every listing keeps one fixed, exact pickup point, as the
/// owner asked. Only a seller who turns exact points off gets an approximate
/// point 150 to 250 m away.
bool exactPickupPreference(Map<String, dynamic>? metadata) =>
    metadata?[_exactKey] != false;

// Re-read before publication so an opt-out on another device is respected.
Future<bool> readExactPickup(String uid) async {
  final user = (await db.auth.getUser()).user;
  if (user == null || user.id != uid || db.auth.currentUser?.id != uid) {
    throw StateError('Account changed');
  }
  return exactPickupPreference(user.userMetadata);
}

class AccountPrivacyPage extends StatefulWidget {
  const AccountPrivacyPage({
    super.key,
    required this.load,
    required this.save,
    required this.clearCenters,
    required this.removeSellerPin,
    required this.deleteAccount,
    required this.manageListings,
  });
  final Future<bool> Function()? load;
  final Future<void> Function(bool) save;
  final Future<void> Function() clearCenters, removeSellerPin;
  final VoidCallback deleteAccount, manageListings;
  @override
  State<AccountPrivacyPage> createState() => _AccountPrivacyPageState();
}

class _AccountPrivacyPageState extends State<AccountPrivacyPage> {
  bool? exact;
  bool busy = false, failed = false;

  @override
  void initState() {
    super.initState();
    if (widget.load != null) reload();
  }

  Future<void> reload() async {
    setState(() => failed = false);
    try {
      final value = await widget.load!();
      if (mounted) setState(() => exact = value);
    } catch (failure, trace) { reportPassyError(failure, trace, 'account_privacy:52');
      if (mounted) setState(() => failed = true);
    }
  }

  Future<void> run(Future<void> Function() action, String message) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await action();
      if (mounted) notice(context, message);
    } catch (failure, trace) { reportPassyError(failure, trace, 'account_privacy:63');
      if (mounted) notice(context, 'Chưa cập nhật được. Vui lòng thử lại.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget section(String title, List<Widget> children) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(6, 20, 6, 8),
        child: PassyText(
          title,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
      ),
      Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            for (final (i, child) in children.indexed) ...[
              if (i != 0) const Divider(height: 1, indent: 56),
              child,
            ],
          ],
        ),
      ),
    ],
  );

  Widget item(
    IconData icon,
    String title,
    String detail,
    VoidCallback onTap, {
    bool danger = false,
  }) => ListTile(
    leading: Icon(icon, color: danger ? Colors.red.shade800 : null),
    title: PassyText(
      title,
      style: TextStyle(
        color: danger ? Colors.red.shade800 : null,
        fontWeight: FontWeight.w600,
      ),
    ),
    subtitle: PassyText(detail),
    trailing: const Icon(Icons.chevron_right, size: 20),
    onTap: busy ? null : onTap,
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const PassyText('Quyền riêng tư và dữ liệu')),
    body: SafeArea(
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
            children: [
              section('Hiển thị trên bản đồ', [
                if (widget.load != null) ...[
                  if (failed)
                    TextButton(
                      onPressed: reload,
                      child: const PassyText('Chưa tải được cài đặt · Thử lại'),
                    )
                  else if (exact == null)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: LinearProgressIndicator(),
                    )
                  else
                    SwitchListTile(
                      title: const PassyText(
                        'Hiển thị vị trí chính xác',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: PassyText(
                        exact!
                            ? 'Mọi người thấy đúng điểm giao dịch bạn chọn, kể cả khi đó là nhà riêng.'
                            : 'Mọi người thấy một ghim cách điểm giao dịch khoảng 200 m.',
                      ),
                      value: exact!,
                      onChanged: busy
                          ? null
                          : (value) => run(() async {
                              await widget.save(value);
                              if (mounted) setState(() => exact = value);
                            }, 'Đã lưu cài đặt vị trí.'),
                    ),
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 12, 16, 14),
                    child: PassyText(
                      'Áp dụng cho tin mới và khi chọn lại địa điểm. Tin cũ giữ nguyên. Điểm ký gửi công khai luôn hiện chính xác.',
                      style: TextStyle(fontSize: 13, height: 1.4),
                    ),
                  ),
                ],
                item(
                  Icons.article_outlined,
                  'Tin của tôi',
                  'Sửa địa điểm hoặc ẩn tin đã đăng.',
                  widget.manageListings,
                ),
              ]),
              section('Dữ liệu vị trí', [
                item(
                  Icons.history,
                  'Xóa điểm tìm kiếm trên thiết bị',
                  'Giữ lại địa chỉ Nhà và Nơi làm việc trong tài khoản.',
                  () => run(
                    widget.clearCenters,
                    'Đã xóa các tâm tìm kiếm trên thiết bị.',
                  ),
                ),
                item(
                  Icons.location_off_outlined,
                  'Gỡ ghim người bán cũ',
                  'Chỉ gỡ ghim trên bản đồ cũ. Các tin đăng vẫn giữ nguyên.',
                  () => run(
                    widget.removeSellerPin,
                    'Đã gỡ vị trí người bán trên bản đồ cũ.',
                  ),
                ),
              ]),
              section('Tài khoản và dữ liệu', [
                item(
                  Icons.policy_outlined,
                  'Chính sách quyền riêng tư',
                  'Email đăng nhập được giữ riêng tư. Tìm hiểu cách Passy sử dụng dữ liệu.',
                  () => launchUrl(
                    Uri.parse(
                      isStagingBuild
                          ? (kIsWeb ? Uri.base.resolve('${passyBasePath(Uri.base)}privacy.html').toString() : 'https://passy-staging.pages.dev/privacy.html')
                          : 'https://passy.id.vn/privacy.html',
                    ),
                  ),
                ),
                item(
                  Icons.delete_outline,
                  'Xóa tài khoản',
                  'Xem những dữ liệu sẽ bị xóa trước khi xác nhận.',
                  widget.deleteAccount,
                  danger: true,
                ),
              ]),
            ],
          ),
        ),
      ),
    ),
  );
}

part of 'cloud_app.dart';

class StaffSummary {
  const StaffSummary({
    this.owner = false,
    this.reports = false,
    this.consignments = false,
    this.passyBadge = false,
    this.pendingReports = 0,
    this.pendingConsignments = 0,
  });

  final bool owner, reports, consignments, passyBadge;
  final int pendingReports, pendingConsignments;

  bool get isStaff => owner || reports || consignments || passyBadge;
  int get total => pendingReports + pendingConsignments;

  static Future<StaffSummary> load() async {
    final result = await db.rpc('passy_staff_summary') as Map;
    return StaffSummary(
      owner: result['owner'] == true,
      reports: result['reports'] == true,
      consignments: result['consignments'] == true,
      passyBadge: result['passy_badge'] == true,
      pendingReports: (result['pending_reports'] as num?)?.toInt() ?? 0,
      pendingConsignments: (result['pending_consignments'] as num?)?.toInt() ?? 0,
    );
  }
}

Widget staffCountBadge(int count, Widget child) =>
    Badge(isLabelVisible: count > 0, label: Text('$count'), child: child);

Future<void> editMemberPermissions(BuildContext context, Map row) async {
  final id = row['row_id'] as String;
  const labels = {
    'reports': 'Xử lý báo cáo',
    'consignments': 'Phê duyệt và xử lý ký gửi',
    'passy_badge': 'Cho phép đăng tin với nhãn Passy',
  };
  try {
    final response = await db.rpc('owner_member_permissions', params: {'member_id': id}) as List;
    if (!context.mounted) return;
    final selected = response.cast<String>().toSet();
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialog) => StatefulBuilder(builder: (context, update) {
        final operational = selected.contains('reports') || selected.contains('consignments');
        return AlertDialog(
          title: Text('Ủy quyền · ${row['label']}'),
          content: SingleChildScrollView(child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final entry in labels.entries)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(entry.value),
                  value: selected.contains(entry.key) || (entry.key == 'passy_badge' && operational),
                  onChanged: entry.key == 'passy_badge' && operational ? null : (value) {
                    update(() {
                      if (value == true) {
                        selected.add(entry.key);
                      } else {
                        selected.remove(entry.key);
                      }
                    });
                  },
                ),
              const Text('Quyền báo cáo hoặc ký gửi tự kèm nhãn Passy. Bỏ chọn tất cả để thu hồi quyền.'),
            ],
          )),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('Hủy')),
            FilledButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('Lưu quyền')),
          ],
        );
      }),
    );
    if (saved != true || !context.mounted) return;
    await db.rpc('owner_member_permissions', params: {'member_id': id, 'requested': selected.toList()});
    if (context.mounted) notice(context, 'Đã lưu quyền cho ${row['label']}.');
  } catch (e) {
    if (context.mounted) notice(context, friendly(e));
  }
}

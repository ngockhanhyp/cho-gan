part of 'passy_admin.dart';

class OwnerConsole extends StatefulWidget {
  const OwnerConsole({super.key, this.embedded = false, this.initialSection, this.initialQuery, this.openMember});
  /// Hiển thị trong khung Quản trị: chỉ vẽ nội dung của một mục.
  final bool embedded;
  final String? initialSection;
  /// Từ khóa tìm sẵn khi mở (ví dụ mã thành viên từ trang báo cáo).
  final String? initialQuery;
  /// Mở thẳng hồ sơ thành viên này khi trang vừa tải (dùng khi bấm từ trang báo cáo).
  final ({String id, String name})? openMember;
  @override
  State<OwnerConsole> createState() => _OwnerConsoleState();
}

class _OwnerConsoleState extends State<OwnerConsole> {
  String section = 'Tin đăng', query = '', reason = '';
  String memberSort = 'newest';
  String? thread;
  int page = 0;
  late Future<List<dynamic>> rows;
  Set<String> perms = {};
  static const sectionPermissions = {
    'Tin đăng': 'listings.moderate', 'Thành viên': 'members.view',
    'Hội thoại': 'messages.read', 'Nhật ký': 'audit.view',
  };
  bool can(String permission) => perms.contains(permission);
  List<String> get allowedSections =>
      [for (final e in sectionPermissions.entries) if (can(e.value)) e.key];
  String? get uid => db.auth.currentUser?.id;

  Future<void> loadPermissions() async {
    if (uid == null) { perms = {}; return; }
    perms = List<String>.from(await db.rpc('my_permissions') as List).toSet();
    final allowed = allowedSections;
    if (!widget.embedded && allowed.isNotEmpty && !allowed.contains(section)) section = allowed.first;
  }
  late final StreamSubscription<AuthState> auth;

  Future<List<dynamic>> fetch() async {
    if (uid == null || !(allowedSections.contains(section) || (section == 'Tin nhắn' && can('messages.read')))) return [];
    if (section == 'Thành viên') {
      try {
        final members = [for (final x in await db.rpc('staff_member_list', params: {
          'search_term': query, 'sort_key': memberSort, 'page_no': page}) as List) Map<String, dynamic>.from(x as Map)];
        people = {for (final x in members) '${x['row_id']}': {'avatar': x['avatar'], 'suspended': x['suspended']}};
        return members;
      } catch (failure, trace) {
        // Bản chưa có hàm mới: quay về danh sách cũ.
        reportPassyError(failure, trace, 'owner_console:member_list');
      }
    }
    final list = List.from(await db.rpc('owner_console', params: {
      'section': section, 'page_no': page, 'target': thread,
      'reason': reason, 'search_term': query,
    }));
    if (section == 'Tin đăng' && list.isNotEmpty) {
      try {
        final found = await db.from('listings').select('id,image_path')
            .inFilter('id', [for (final x in list) x['row_id']]);
        thumbs = {for (final x in found) '${x['id']}': '${x['image_path'] ?? ''}'};
      } catch (failure, trace) { reportPassyError(failure, trace, 'owner_console:46');
        thumbs = {};
      }
    }
    if (section == 'Thành viên' && list.isNotEmpty) {
      try {
        people = Map<String, dynamic>.from(await db.rpc('staff_member_avatars',
            params: {'ids': [for (final x in list) x['row_id']]}) as Map);
      } catch (failure, trace) { reportPassyError(failure, trace, 'owner_console:54');
        people = {};
      }
    }
    if (section == 'Hội thoại' && list.isNotEmpty) {
      try {
        convs = Map<String, dynamic>.from(await db.rpc('staff_conversation_overview',
            params: {'ids': [for (final x in list) x['row_id']]}) as Map);
      } catch (failure, trace) { reportPassyError(failure, trace, 'owner_console:62');
        convs = {};
      }
    }
    return list;
  }

  Map<String, String> thumbs = {};
  Map<String, dynamic> people = {}, convs = {};

  static const memberSorts = {
    'newest': 'Mới tham gia', 'oldest': 'Tham gia lâu nhất', 'name_asc': 'Tên A–Z', 'name_desc': 'Tên Z–A',
    'email': 'Email A–Z', 'listings': 'Nhiều tin nhất', 'active': 'Hoạt động gần đây', 'signin': 'Đăng nhập gần đây',
  };

  static String memberDate(Object? iso) {
    final d = DateTime.tryParse('${iso ?? ''}')?.toUtc().add(const Duration(hours: 7));
    return d == null ? '' : '${d.day}/${d.month}/${d.year}';
  }

  Widget memberSubtitle(Map row) {
    final facts = [
      'Tham gia ${memberDate(row['created_at'])}',
      '${row['listings'] ?? 0} tin',
      if (row['last_active'] != null) 'Hoạt động ${memberDate(row['last_active'])}',
      if (row['is_staff'] == true) 'Nhân sự',
      if (row['suspended'] == true) 'Đang bị khóa',
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if ('${row['email'] ?? ''}'.isNotEmpty) SelectableText('${row['email']}',
        style: const TextStyle(color: ink, fontWeight: FontWeight.w500)),
      if ('${row['detail'] ?? ''}'.isNotEmpty) Text('${row['detail']}'),
      Text(facts.join(' · '), style: const TextStyle(fontSize: 12, color: muted)),
    ]);
  }

  void refresh() => setState(() => rows = fetch());
  void select(String value) {
    section = value;
    page = 0;
    query = '';
    if (value != 'Tin nhắn') { thread = null; reason = ''; }
    refresh();
  }

  @override
  void initState() {
    super.initState();
    section = widget.initialSection ?? section;
    query = widget.initialQuery ?? query;
    rows = loadPermissions().then((_) {
      if (mounted) setState(() {});
      final target = widget.openMember;
      if (target != null && can('members.view')) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          Navigator.push(context, MaterialPageRoute(builder: (_) => _MemberDetailPage(
            owner: this, memberId: target.id, name: target.name)));
        });
      }
      return fetch();
    });
    var previous = uid;
    auth = db.auth.onAuthStateChange.listen((_) {
      if (mounted && previous != uid) {
        previous = uid;
        page = 0; query = ''; thread = null; reason = '';
        setState(() => rows = loadPermissions().then((_) {
          if (mounted) setState(() {});
          return fetch();
        }));
      }
    });
  }

  @override
  void dispose() { auth.cancel(); super.dispose(); }

  Future<void> perform(String id, String action) async {
    var input = '';
    final result = await showDialog<String>(context: context, builder: (c) => AlertDialog(
      title: Text('Lý do · $action'),
      content: TextField(maxLength: 300, autofocus: true, onChanged: (v) => input = v.trim()),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Hủy')),
        FilledButton(onPressed: () {
          if (input.length >= 5) Navigator.pop(c, input);
        }, child: const Text('Xác nhận và ghi nhật ký')),
      ],
    ));
    if (!mounted || result == null) return;
    if (action != 'Đọc hội thoại') {
      try {
        await db.rpc('owner_console', params: {'section': action, 'target': id, 'reason': result});
        if (mounted) refresh();
      } catch (e) {
        if (mounted) notice(context, friendly(e));
      }
      return;
    }
    thread = id;
    reason = result;
    select('Tin nhắn');
  }

  Future<void> setSuspension(Map row, bool suspend) async {
    var input = '';
    final reasonText = await showDialog<String>(context: context, builder: (c) => AlertDialog(
      title: Text('${suspend ? 'Khóa' : 'Mở khóa'} tài khoản · ${row['label']}'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        if (suspend) const Text('Thành viên bị đăng xuất, không đăng nhập lại được và mất mọi quyền nhân sự. Có thể mở khóa sau.'),
        TextField(maxLength: 300, autofocus: true,
          decoration: const InputDecoration(labelText: 'Lý do (ít nhất 5 ký tự)'),
          onChanged: (v) => input = v.trim()),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Hủy')),
        FilledButton(onPressed: () { if (input.length >= 5) Navigator.pop(c, input); },
          child: Text(suspend ? 'Khóa tài khoản' : 'Mở khóa')),
      ],
    ));
    if (reasonText == null || !mounted) return;
    try {
      await db.rpc('staff_set_suspension', params: {'member': row['row_id'], 'suspend': suspend, 'reason': reasonText});
      if (mounted) notice(context, suspend ? 'Đã khóa tài khoản.' : 'Đã mở khóa tài khoản.');
    } catch (e) {
      if (mounted) notice(context, friendly(e));
    }
  }

  Future<void> deleteAccount(Map row) async {
    var input = '', confirm = '';
    final reasonText = await showDialog<String>(context: context, builder: (c) => StatefulBuilder(builder: (c, set) => AlertDialog(
      title: Text('Xóa tài khoản · ${row['label']}'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        const Text('Không thể hoàn tác. Tài khoản chưa có dữ liệu sẽ bị xóa hẳn. Tài khoản đã có tin đăng hoặc tin nhắn sẽ bị ẩn danh hóa: '
            'đổi tên thành "Tài khoản đã xóa", ẩn mọi tin, khóa vĩnh viễn. Không thể xóa người đang giữ quyền nhân sự.'),
        TextField(maxLength: 300, autofocus: true,
          decoration: const InputDecoration(labelText: 'Lý do (ít nhất 5 ký tự)'),
          onChanged: (v) => set(() => input = v.trim())),
        TextField(decoration: const InputDecoration(labelText: 'Gõ XÓA để xác nhận'),
          onChanged: (v) => set(() => confirm = v.trim().toUpperCase())),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Hủy')),
        FilledButton(
          onPressed: input.length >= 5 && confirm == 'XÓA' ? () => Navigator.pop(c, input) : null,
          child: const Text('Xóa tài khoản')),
      ],
    )));
    if (reasonText == null || !mounted) return;
    try {
      final result = await db.rpc('staff_delete_account', params: {'member': row['row_id'], 'reason': reasonText}) as Map;
      if (mounted) {
        notice(context, result['mode'] == 'deleted' ? 'Đã xóa tài khoản.' : 'Tài khoản có dữ liệu nên đã được ẩn danh hóa và khóa vĩnh viễn.');
        refresh();
      }
    } catch (e) {
      if (mounted) notice(context, friendly(e));
    }
  }

  Future<void> manage(Map row, String op) async {
    final id = row['row_id'];
    try {
      final item = op == 'delete_message' ? <String,dynamic>{} :
          Map<String,dynamic>.from(await db.rpc('owner_content_action', params: {'op':'inspect','target':id}));
      if (!mounted) return;
      var title = item['title'] as String? ?? '';
      var description = item['description'] as String? ?? '';
      var price = item['price']?.toString() ?? '';
      var justification = '';
      String? photo;
      final photos = List<String>.from(item['photos'] ?? []);
      final edit = op == 'edit';
      final removePhoto = op == 'remove_photo';
      final action = {'edit':'Sửa nội dung','remove_photo':'Gỡ ảnh khỏi tin','delete_listing':'Xóa tin đăng','delete_message':'Xóa tin nhắn'}[op]!;
      final form = GlobalKey<FormState>();
      final confirmed = await showDialog<bool>(context: context, builder: (dialog) =>
        StatefulBuilder(builder: (dialog, change) => AlertDialog(
          title: Text(action),
          content: SizedBox(width: 500, child: SingleChildScrollView(child: Form(key: form, child: Column(
            mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(row['label']), SelectableText(id),
              if (op == 'delete_message') Text(row['detail'] ?? ''),
              if (edit) ...[
                TextFormField(initialValue:title, decoration:const InputDecoration(labelText:'Tiêu đề'), maxLength:160,
                  onChanged:(v)=>title=v, validator:(v)=>(v?.trim().length ?? 0)<4?'Nhập ít nhất 4 ký tự':null),
                TextFormField(initialValue:description, decoration:const InputDecoration(labelText:'Nội dung'), maxLines:5,maxLength:4000,
                  onChanged:(v)=>description=v, validator:(v)=>(v?.trim().length ?? 0)<10?'Nhập ít nhất 10 ký tự':null),
                TextFormField(initialValue:price, decoration:const InputDecoration(labelText:'Giá (đ)'),keyboardType:TextInputType.number,
                  onChanged:(v)=>price=v,validator:(v)=>(int.tryParse(v ?? '') ?? -1)<0?'Giá không hợp lệ':null),
              ],
              if (removePhoto) ...[
                if (photos.isEmpty) const Text('Tin này chưa có ảnh.'),
                Wrap(spacing:8,runSpacing:8,children:[
                  for(final path in photos) ChoiceChip(selected:photo==path,
                    label: ListingImage(path:path,size:72), onSelected:(_)=>change(()=>photo=path)),
                ]),
              ],
              if (op.startsWith('delete_')) const Text('Thao tác xóa có hiệu lực ngay khi xác nhận.'),
              TextFormField(decoration:const InputDecoration(labelText:'Lý do xử lý'),maxLength:300,
                onChanged:(v)=>justification=v.trim(),validator:(_)=>justification.length<5?'Nhập ít nhất 5 ký tự':null),
            ],
          )))),
          actions:[
            TextButton(onPressed:()=>Navigator.pop(dialog,false),child:const Text('Hủy')),
            FilledButton(onPressed:removePhoto && photo==null?null:(){
              if(form.currentState!.validate()) Navigator.pop(dialog,true);
            },child:Text(action)),
          ],
        )));
      if (confirmed != true || !mounted) return;
      await db.rpc('owner_content_action', params:{
        'op':op,'target':id,'reason':justification,'payload':{
          'version':item['version'], 'thread':thread, 'photo':photo,
          if(edit) ...{'title':title,'description':description,'price':price},
        },
      });
      if(mounted) { refresh(); notice(context,'Đã ghi nhận thao tác'); }
    } catch(e) { if(mounted) notice(context,friendly(e)); }
  }

  @override
  Widget build(BuildContext context) => widget.embedded ? buildBody(context) : Scaffold(
    appBar: AppBar(title: const Text('Quản trị Passy'), actions: [
      if (uid != null && can('staff.manage')) TextButton.icon(
        icon: const Icon(Icons.badge_outlined),
        label: const Text('Nhân sự'),
        onPressed: () => Navigator.push(context,
          MaterialPageRoute(builder: (_) => const StaffRolesPage())),
      ),
      if (uid != null && can('data.export')) TextButton.icon(
        icon: const Icon(Icons.storage_outlined),
        label: const Text('Dữ liệu'),
        onPressed: () => Navigator.push(context,
          MaterialPageRoute(builder: (_) => const OwnerDataPage())),
      ),
    ]),
    body: buildBody(context),
  );

  Widget buildBody(BuildContext context) =>
    uid == null ? Center(child: FilledButton(
      onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const Login())),
      child: const Text('Đăng nhập quản trị'),
    )) : FutureBuilder<List<dynamic>>(
      future: rows,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
        if (snapshot.hasError) return Center(child: TextButton(
          onPressed: refresh, child: Text('${friendly(snapshot.error!)} · Thử lại'),
        ));
        final entries = snapshot.data ?? [];
        final desktop = MediaQuery.sizeOf(context).width >= 900;
        const allSections = {'Tin đăng':Icons.storefront_outlined,'Thành viên':Icons.people_outline,
          'Hội thoại':Icons.forum_outlined,'Nhật ký':Icons.history};
        final sections = {for (final e in allSections.entries) if (allowedSections.contains(e.key)) e.key: e.value};
        if (sections.isEmpty && !widget.embedded) return const Center(child: Padding(
          padding: EdgeInsets.all(24),
          child: Text('Tài khoản chưa được cấp quyền trong khu quản trị. Liên hệ Chủ sàn để được cấp vai trò.'),
        ));
        final content = Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 960),
          child: ListView(padding: const EdgeInsets.all(16), children: [
            if (!desktop && !widget.embedded) Wrap(spacing: 8, runSpacing: 6, children: [
              if (can('reports.handle')) ActionChip(
                avatar: const Icon(Icons.flag_outlined),
                label: const Text('Báo cáo'),
                onPressed: () => Navigator.push(context,
                  MaterialPageRoute(builder: (_) => const ModerationPage())),
              ),
              for (final name in sections.keys)
                ChoiceChip(label: Text(name), selected: section == name,
                  onSelected: (_) => select(name)),

            ]),
            const SizedBox(height: 18),
            if (widget.embedded && thread != null)
              Align(alignment: Alignment.centerLeft, child: TextButton.icon(
                onPressed: () => select('Hội thoại'),
                icon: const Icon(Icons.arrow_back), label: const Text('Danh sách hội thoại'))),
            Text(thread == null ? section : 'Nội dung hội thoại', style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 12),
            if (thread == null) TextFormField(
              key: ValueKey(section), initialValue: query,
              decoration: InputDecoration(
                labelText: section == 'Thành viên' ? 'Tìm theo tên, email hoặc khu vực' : 'Tìm kiếm',
                suffixIcon: const Icon(Icons.search)),
              textInputAction: TextInputAction.search,
              onFieldSubmitted: (v) { query = v.trim(); page = 0; refresh(); },
            ),
            if (thread == null && section == 'Thành viên') Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                const Text('Sắp xếp:', style: TextStyle(color: muted)),
                for (final s in memberSorts.entries) ChoiceChip(
                  label: Text(s.value), selected: memberSort == s.key,
                  onSelected: (_) { memberSort = s.key; page = 0; refresh(); }),
              ]),
            ),
            if (thread != null) const ListTile(title: Text('Tin nhắn · mới nhất trước')),
            for (final row in entries) ListTile(
              leading: section == 'Tin đăng' ? ClipRRect(borderRadius: BorderRadius.circular(8),
                child: ListingImage(path: thumbs['${row['row_id']}'] ?? '', size: 56))
                : section == 'Thành viên' ? Avatar(name: '${row['label']}', size: 48,
                    path: (people['${row['row_id']}'] as Map?)?['avatar'] as String?)
                : section == 'Hội thoại' && convs['${row['row_id']}'] != null ? ClipRRect(borderRadius: BorderRadius.circular(8),
                    child: ListingImage(path: '${((convs['${row['row_id']}'] as Map)['listing'] as Map)['image_path'] ?? ''}', size: 56))
                : null,
              title: Text('${row['label'] ?? 'Chưa đặt tên'}'),
              subtitle: section == 'Thành viên' && row.containsKey('email')
                  ? memberSubtitle(row)
                  : section == 'Thành viên' && (people['${row['row_id']}'] as Map?)?['suspended'] == true
                  ? Text('${row['detail'] ?? ''} · Đang bị khóa')
                  : section == 'Hội thoại' && convs['${row['row_id']}'] != null
                    ? Text('${row['detail'] ?? ''} · ${(convs['${row['row_id']}'] as Map)['message_count']} tin nhắn')
                    : SelectableText(row['detail'] ?? ''),
              trailing: section == 'Tin đăng' ? PopupMenuButton<String>(
                onSelected: (action) {
                  if (['Ẩn tin','Gỡ ẩn'].contains(action)) {
                    perform(row['row_id'], action);
                  } else {
                    manage(row, action);
                  }
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(value:'edit',child: Text('Sửa nội dung và giá')),
                  const PopupMenuItem(value:'remove_photo',child: Text('Gỡ ảnh khỏi tin')),
                  if (can('listings.delete')) const PopupMenuItem(value:'delete_listing',child: Text('Xóa tin đăng')),
                  for (final name in ['Ẩn tin', 'Gỡ ẩn'])
                    PopupMenuItem(value: name, child: Text(name)),
                ],
              ) : section == 'Thành viên' && row['row_id'] != uid && (can('staff.manage') || can('members.suspend') || can('members.delete'))
                ? PopupMenuButton<String>(
                    tooltip: 'Thao tác thành viên',
                    onSelected: (action) {
                      if (action == 'roles') {
                        editMemberRoles(context, row['row_id'] as String, row['label'] as String);
                      } else if (action == 'delete') {
                        deleteAccount(row);
                      } else {
                        setSuspension(row, action == 'suspend');
                      }
                    },
                    itemBuilder: (_) => [
                      if (can('staff.manage')) const PopupMenuItem(value: 'roles', child: Text('Phân quyền')),
                      if (can('members.suspend')) ...const [
                        PopupMenuItem(value: 'suspend', child: Text('Khóa tài khoản')),
                        PopupMenuItem(value: 'unsuspend', child: Text('Mở khóa tài khoản')),
                      ],
                      if (can('members.delete')) const PopupMenuItem(value: 'delete', child: Text('Xóa tài khoản…')),
                    ],
                  )
                : section == 'Tin nhắn' ? (can('messages.delete') ? IconButton(tooltip:'Xóa tin nhắn',icon:const Icon(Icons.delete_outline),
                onPressed:()=>manage(row,'delete_message')) : null) : section == 'Hội thoại' ? const Icon(Icons.chevron_right) : null,
              onTap: section == 'Hội thoại' ? () async {
                  final info = convs['${row['row_id']}'] as Map?;
                  if (info == null) { perform(row['row_id'], 'Đọc hội thoại'); return; }
                  final read = await Navigator.push<bool>(context, MaterialPageRoute(
                    builder: (_) => _ConversationDetailPage(owner: this, id: row['row_id'], info: info)));
                  if (read == true && mounted) perform(row['row_id'], 'Đọc hội thoại');
                }
                : section == 'Thành viên' && can('members.view') ? () async {
                  await Navigator.push(context, MaterialPageRoute(builder: (_) => _MemberDetailPage(
                    owner: this, memberId: row['row_id'], name: row['label'])));
                  if (mounted) refresh();
                }
                : section == 'Tin đăng' ? () async {
                  await Navigator.push(context, MaterialPageRoute(builder: (_) => ListingLink(id: row['row_id'])));
                  if (mounted) refresh();
                } : null),
            if (entries.isEmpty) const ListTile(title: Text('Chưa có dữ liệu phù hợp')),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              IconButton(onPressed: page == 0 ? null : () { page--; refresh(); }, icon: const Icon(Icons.chevron_left)),
              Text('Trang ${page+1}'),
              IconButton(onPressed: entries.length < 50 ? null : () { page++; refresh(); }, icon: const Icon(Icons.chevron_right)),
              IconButton(tooltip: 'Tải lại', onPressed: refresh, icon: const Icon(Icons.refresh)),
            ]),
          ]),
        ));
        if (!desktop || widget.embedded) return content;
        return Row(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          SizedBox(width:226, child: Material(color:Theme.of(context).colorScheme.surfaceContainerLow,
            child:ListView(padding:const EdgeInsets.symmetric(vertical:16,horizontal:8),children:[
              for(final entry in sections.entries)
                ListTile(selected:section==entry.key || (entry.key=='Hội thoại' && thread!=null),
                  leading:Icon(entry.value),title:Text(entry.key),onTap:()=>select(entry.key)),
              if (can('reports.handle')) ...[
                const Divider(),
                ListTile(leading:const Icon(Icons.flag_outlined),title:const Text('Báo cáo'),
                  onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>const ModerationPage()))),
              ],
            ]))),
          const VerticalDivider(width:1),
          Expanded(child:content),
        ]);
      },
    );
}

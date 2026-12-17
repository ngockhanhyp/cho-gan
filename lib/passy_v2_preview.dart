import 'package:flutter/material.dart';

/// Standalone UI prototype. Run with:
/// flutter run -d chrome -t lib/passy_v2_preview.dart
/// Uses sample listings only; no Supabase calls or production writes.
void main() => runApp(const PassyV2Preview());

const _orange = Color(0xFFFF6F32);
const _ink = Color(0xFF17202D);
const _surface = Color(0xFFF7F8FA);

class PassyV2Preview extends StatelessWidget {
  const PassyV2Preview({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Passy V2 · UI preview',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(seedColor: _orange),
          scaffoldBackgroundColor: _surface,
          appBarTheme: const AppBarTheme(backgroundColor: Colors.white),
          inputDecorationTheme: InputDecorationTheme(
            filled: true,
            fillColor: Colors.white,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
          ),
        ),
        home: const _Shell(),
      );
}

class _Listing {
  const _Listing(this.name, this.price, this.category, this.area, this.icon);
  final String name;
  final int price;
  final String category;
  final String area;
  final IconData icon;
}

const _listings = <_Listing>[
  _Listing('Bàn học gỗ nhỏ', 350000, 'Nội thất', 'Đông Anh', Icons.desk_outlined),
  _Listing('Xe đạp thành phố', 1200000, 'Xe cộ', 'Sóc Sơn', Icons.pedal_bike_outlined),
  _Listing('Đèn bàn đọc sách', 90000, 'Gia dụng', 'Mê Linh', Icons.light_outlined),
  _Listing('Sách học tiếng Anh', 75000, 'Sách', 'Đông Anh', Icons.menu_book_outlined),
  _Listing('Ghế văn phòng', 480000, 'Nội thất', 'Tây Hồ', Icons.chair_outlined),
  _Listing('Nồi cơm điện', 250000, 'Gia dụng', 'Long Biên', Icons.kitchen_outlined),
];

class _Shell extends StatefulWidget {
  const _Shell();
  @override
  State<_Shell> createState() => _ShellState();
}

class _ShellState extends State<_Shell> {
  int page = 0;
  String query = '';
  String category = 'Tất cả';
  bool approximate = true;
  final search = TextEditingController();
  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 760;
    final pages = <Widget>[
      _home(wide),
      _placeholder(Icons.map_outlined, 'Bản đồ', 'Bản xem trước: chưa kết nối dữ liệu vị trí.'),
      _post(),
      _placeholder(Icons.chat_bubble_outline, 'Tin nhắn', 'Bản xem trước: chưa kết nối hội thoại.'),
      _placeholder(Icons.person_outline, 'Tài khoản', 'Quản lý tin đăng và cài đặt riêng tư tại đây.'),
    ];
    return Scaffold(
      appBar: AppBar(
        title: const Text('passy', style: TextStyle(color: _orange, fontSize: 27, fontWeight: FontWeight.w900)),
        actions: [
          if (wide) TextButton.icon(onPressed: () => setState(() => page = 2), icon: const Icon(Icons.add_circle_outline), label: const Text('Đăng tin')),
          const SizedBox(width: 16),
        ],
      ),
      body: Row(children: [
        if (wide)
          NavigationRail(
            selectedIndex: page,
            onDestinationSelected: (value) => setState(() => page = value),
            labelType: NavigationRailLabelType.all,
            destinations: const [
              NavigationRailDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: Text('Khám phá')),
              NavigationRailDestination(icon: Icon(Icons.map_outlined), label: Text('Bản đồ')),
              NavigationRailDestination(icon: Icon(Icons.add_circle_outline), label: Text('Đăng tin')),
              NavigationRailDestination(icon: Icon(Icons.chat_bubble_outline), label: Text('Chat')),
              NavigationRailDestination(icon: Icon(Icons.person_outline), label: Text('Tài khoản')),
            ],
          ),
        Expanded(child: pages[page]),
      ]),
      bottomNavigationBar: wide ? null : NavigationBar(
        selectedIndex: page,
        onDestinationSelected: (value) => setState(() => page = value),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), label: 'Khám phá'),
          NavigationDestination(icon: Icon(Icons.map_outlined), label: 'Bản đồ'),
          NavigationDestination(icon: Icon(Icons.add_circle_outline), label: 'Đăng tin'),
          NavigationDestination(icon: Icon(Icons.chat_bubble_outline), label: 'Chat'),
          NavigationDestination(icon: Icon(Icons.person_outline), label: 'Tài khoản'),
        ],
      ),
    );
  }

  Widget _home(bool wide) {
    final filtered = _listings.where((item) =>
      (category == 'Tất cả' || item.category == category) &&
      (query.isEmpty || '${item.name} ${item.area} ${item.category}'.toLowerCase().contains(query.toLowerCase()))).toList();
    return Center(child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 1100),
      child: ListView(padding: const EdgeInsets.all(20), children: [
        Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(color: const Color(0xFFFFE7D9), borderRadius: BorderRadius.circular(24)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Đồ hay quanh bạn', style: TextStyle(fontSize: 29, fontWeight: FontWeight.w800, color: _ink)),
            const SizedBox(height: 6),
            const Text('Tìm đồ cũ phù hợp, giao dịch gần nhà.'),
            const SizedBox(height: 18),
            TextField(controller: search, onChanged: (value) => setState(() => query = value),
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Tìm món đồ, khu vực, danh mục...', border: OutlineInputBorder())),
          ]),
        ),
        const SizedBox(height: 20),
        const Text('Danh mục', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: ['Tất cả', 'Nội thất', 'Xe cộ', 'Gia dụng', 'Sách'].map((item) =>
          ChoiceChip(label: Text(item), selected: category == item, onSelected: (_) => setState(() => category = item))).toList()),
        const SizedBox(height: 22),
        Row(children: [const Expanded(child: Text('Tin đăng gần bạn', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold))), Text('${filtered.length} tin mẫu')]),
        const SizedBox(height: 12),
        if (filtered.isEmpty) const Padding(padding: EdgeInsets.all(32), child: Center(child: Text('Chưa tìm thấy tin phù hợp. Thử từ khóa khác nhé.'))),
        LayoutBuilder(builder: (context, constraints) {
          final columns = constraints.maxWidth >= 850 ? 4 : constraints.maxWidth >= 560 ? 3 : 2;
          return GridView.builder(
            shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
            itemCount: filtered.length,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: columns, crossAxisSpacing: 12, mainAxisSpacing: 12, childAspectRatio: wide ? 0.82 : 0.72),
            itemBuilder: (context, index) => _card(filtered[index]),
          );
        }),
      ]),
    ));
  }

  Widget _card(_Listing item) => Card(
    clipBehavior: Clip.antiAlias, elevation: 0, color: Colors.white,
    child: InkWell(onTap: () => showDialog<void>(context: context, builder: (context) => AlertDialog(
      title: Text(item.name),
      content: Text('${_price(item.price)} · ${item.area}\n\nĐây là tin minh họa, không có người bán thật.'),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Đóng'))],
    )), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Expanded(child: Container(width: double.infinity, color: const Color(0xFFFFF1E8), child: Icon(item.icon, size: 64, color: _orange))),
      Padding(padding: const EdgeInsets.all(10), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Text(_price(item.price), style: const TextStyle(color: _orange, fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text(item.area, style: const TextStyle(color: Colors.black54, fontSize: 12)),
      ])),
    ])),
  );

  String _price(int value) {
    final digits = value.toString();
    final output = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) output.write('.');
      output.write(digits[i]);
    }
    return '${output.toString()} đ';
  }

  Widget _placeholder(IconData icon, String title, String detail) => Center(child: Padding(
    padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, size: 56, color: _orange), const SizedBox(height: 12),
      Text(title, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
      const SizedBox(height: 8), Text(detail, textAlign: TextAlign.center),
    ]),
  ));

  Widget _post() => Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 560), child: ListView(
    padding: const EdgeInsets.all(24), children: [
      const Text('Đăng món đồ của bạn', style: TextStyle(fontSize: 25, fontWeight: FontWeight.bold)),
      const SizedBox(height: 12),
      const TextField(decoration: InputDecoration(labelText: 'Tên món đồ')),
      const SizedBox(height: 12),
      const TextField(keyboardType: TextInputType.number, decoration: InputDecoration(labelText: 'Giá bán (đ)')),
      const SizedBox(height: 12),
      SwitchListTile(title: const Text('Chỉ hiển thị vị trí gần đúng'), subtitle: const Text('Bật mặc định trong bản xem trước'), value: approximate, onChanged: (value) => setState(() => approximate = value)),
      const SizedBox(height: 12),
      FilledButton(onPressed: () => ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Đây là bản xem trước. Chưa đăng dữ liệu lên Passy.'))), child: const Text('Xem thử thao tác đăng tin')),
    ],
  )));
}

part of 'cloud_app.dart';

class PassyChapter {
  const PassyChapter(
    this.label,
    this.icon,
    this.title,
    this.story,
    this.action,
    this.color,
  );
  final String label, icon, title, story, action;
  final Color color;
}

const marketplaceOpening = PassyChapter(
  'Chợ đồ cũ của hàng xóm quanh bạn',
  'couch',
  'Mua bán đồ cũ ngay gần bạn',
  'Chiếc ghế bạn không còn dùng có thể là góc đọc sách của một người hàng xóm. Đăng tin miễn phí, trò chuyện trực tiếp và hẹn gặp ở nơi thuận tiện cho cả hai.',
  'Đăng tin miễn phí',
  Color(0xFFFFEBD9),
);

const passyChapters = [
  PassyChapter(
    'Câu chuyện Passy',
    'shop',
    'Đồ đi tiếp.\nNgười gần nhau hơn.',
    'Một chiếc ghế từng ở cạnh cửa sổ nhà bạn có thể thành góc đọc sách của một người hàng xóm. Passy bắt đầu từ ý nghĩ giản dị ấy: khi đồ còn dùng được, câu chuyện của nó vẫn còn tiếp.',
    'Xem đồ quanh bạn',
    Color(0xFFFFEBD9),
  ),
  PassyChapter(
    'Ký gửi tại Passy',
    'parcel',
    'Gửi một món đồ,\nnhường chỗ cho điều mới.',
    'Bạn dọn nhà và còn một chiếc đèn tốt, nhưng chẳng có thời gian đăng bán và hẹn khách. Gửi yêu cầu cho Passy, cùng chốt giá và hoa hồng, rồi bàn giao tại điểm tiếp nhận đã hẹn.',
    'Xem cách ký gửi',
    Color(0xFFFFE8D4),
  ),
  PassyChapter(
    'Quyên góp',
    'gift',
    'Cuốn sách cũ,\ntrang đầu của ai đó.',
    'Một cuốn sách đã đọc xong có thể mở ra trang đầu cho người khác. Passy kết nối những món đồ cũ còn dùng tốt với các đợt tiếp nhận có nhu cầu và điểm đến được công bố rõ ràng.',
    'Khám phá quyên góp',
    Color(0xFFFCE4E8),
  ),
  PassyChapter(
    'Cộng đồng',
    'apartments',
    'Chung một mái nhà,\nthêm một lời chào.',
    'Một câu hỏi trong nhóm chung cư có thể dẫn tới buổi đổi sách ở sảnh. Bắt đầu bằng một bài viết hỏi đáp, lời nhờ giúp đỡ hay lời rủ gặp mặt với những người sống bên cạnh.',
    'Gặp hàng xóm',
    Color(0xFFDEEEE6),
  ),
];

class PassyChapterPanel extends StatelessWidget {
  const PassyChapterPanel({
    super.key,
    required this.chapter,
    this.action,
    this.secondary,
    this.compact = false,
    this.dense = false,
  });

  final PassyChapter chapter;
  final VoidCallback? action;
  final Widget? secondary;
  final bool compact;
  /// Tighter phone layout for short screens, so the banner fits without scrolling.
  final bool dense;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final horizontal = box.maxWidth >= 640;
      final tight = dense && !horizontal;
      final story = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PassyText(
            chapter.label,
            style: const TextStyle(
              color: Color(0xFF674E42),
              fontWeight: FontWeight.w700,
            ),
          ),
          SizedBox(height: tight ? 6 : 10),
          PassyText(
            chapter.title,
            style: TextStyle(
              fontSize: horizontal && !compact ? 43 : tight ? 23 : 27,
              height: 1.08,
              letterSpacing: -.8,
              fontWeight: FontWeight.w900,
            ),
          ),
          SizedBox(height: tight ? 8 : 12),
          PassyText(
            chapter.story,
            style: const TextStyle(color: Color(0xFF53443E), height: 1.5),
          ),
          if (action != null || secondary != null) ...[
            SizedBox(height: tight ? 10 : 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (action != null)
                  FilledButton(onPressed: action, child: PassyText(chapter.action)),
                if (secondary != null) secondary!,
              ],
            ),
          ],
        ],
      );
      final art = ExcludeSemantics(
        child: Container(
          height: horizontal ? (compact ? 178 : 224) : tight ? 58 : 91,
          width: horizontal ? (compact ? 190 : 264) : tight ? 68 : 106,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              colors: [
                Colors.white.withValues(alpha: .92),
                Colors.white.withValues(alpha: .16),
              ],
            ),
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (horizontal && !compact)
                Positioned(
                  right: 18,
                  top: 10,
                  child: emoji(
                    chapter.icon == 'apartments'
                        ? 'chat'
                        : chapter.icon == 'shop' || chapter.icon == 'couch'
                        ? 'pin'
                        : 'heart',
                    65,
                  ),
                ),
              if (horizontal && chapter.icon == 'couch')
                Positioned(left: 18, bottom: 6, child: emoji('books', 65)),
              emoji(chapter.icon, horizontal ? (compact ? 147 : 177) : tight ? 50 : 78),
              if (horizontal && chapter.icon == 'couch')
                Positioned(right: 4, bottom: 12, child: emoji('bicycle', 75)),
            ],
          ),
        ),
      );
      return Container(
        width: double.infinity,
        padding: EdgeInsets.all(horizontal ? 30 : tight ? 14 : 18),
        decoration: BoxDecoration(
          color: chapter.color,
          borderRadius: BorderRadius.circular(24),
        ),
        child: horizontal
            ? Row(
                children: [
                  Expanded(child: story),
                  const SizedBox(width: 28),
                  art,
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [art, story],
              ),
      );
    },
  );
}

class PassyStoryCarousel extends StatefulWidget {
  const PassyStoryCarousel({
    super.key,
    required this.onAction,
    required this.onPost,
  });
  final ValueChanged<int> onAction;
  final VoidCallback onPost;

  @override
  State<PassyStoryCarousel> createState() => _PassyStoryCarouselState();
}

class _PassyStoryCarouselState extends State<PassyStoryCarousel> {
  static const initialPage = 1000;
  final controller = PageController(initialPage: initialPage);
  Timer? timer;

  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(seconds: 9), (_) {
      if (!mounted || !controller.hasClients ||
          controller.position.isScrollingNotifier.value ||
          MediaQuery.disableAnimationsOf(context) ||
          !(ModalRoute.of(context)?.isCurrent ?? false)) return;
      final page = controller.page;
      if (page == null) return;
      controller.animateToPage(page.round() + 1,
        duration: const Duration(milliseconds: 440), curve: Curves.easeInOut);
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final desktop = box.maxWidth >= 640;
      final scaled = MediaQuery.textScalerOf(context).scale(16) / 16;
      final full = (desktop ? 340.0 : 421.0) + (scaled - 1).clamp(0, 4) * 350;
      // On short phone screens keep the banner to a bit over half the screen,
      // so the market below stays in view.
      final screen = MediaQuery.sizeOf(context).height;
      final height = desktop || scaled > 1.1
          ? full
          : (screen * .58).clamp(300.0, full).toDouble();
      final dense = !desktop && height < 400;
      return SizedBox(
        height: height,
        child: PageView.builder(
          controller: controller,
          itemBuilder: (context, page) {
            final index = (page - initialPage) % passyChapters.length;
            final panel = PassyChapterPanel(
              chapter: index == 0 ? marketplaceOpening : passyChapters[index],
              action: index == 0 ? widget.onPost : () => widget.onAction(index),
              secondary: index == 0
                  ? TextButton(
                      onPressed: () => widget.onAction(0),
                      child: const PassyText('Xem đồ quanh bạn'),
                    )
                  : null,
              dense: dense,
            );
            // No inner scroll view: a vertical swipe on the banner must scroll
            // the market page. If the text is still taller than the banner,
            // shrink it to fit instead of cutting off the buttons.
            return FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.topCenter,
              child: SizedBox(
                width: box.maxWidth,
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: height),
                  child: panel,
                ),
              ),
            );
          },
        ),
      );
    },
  );

}

class PassyStoryTour extends StatefulWidget {
  const PassyStoryTour({super.key});

  @override
  State<PassyStoryTour> createState() => _PassyStoryTourState();
}

class _PassyStoryTourState extends State<PassyStoryTour> {
  int index = 0;

  @override
  Widget build(BuildContext context) => Dialog(
    insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 20),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 780),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: PassyText(
                    'Chào mừng đến Passy  ·  ${index + 1}/${passyChapters.length}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                IconButton(
                  tooltip: tr('Bỏ qua'),
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            PassyChapterPanel(chapter: passyChapters[index], compact: true),
            const SizedBox(height: 12),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 8,
              children: [
                if (index > 0)
                  TextButton(
                    onPressed: () => setState(() => index--),
                    child: const PassyText('Quay lại'),
                  ),
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const PassyText('Bỏ qua'),
                ),
                FilledButton(
                  onPressed: index == passyChapters.length - 1
                      ? () => Navigator.pop(context)
                      : () => setState(() => index++),
                  child: PassyText(
                    index == passyChapters.length - 1
                        ? 'Bắt đầu khám phá'
                        : 'Tiếp theo',
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

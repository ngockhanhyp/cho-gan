part of 'cloud_app.dart';

// Public pages need no account bridge. Keep registration inside Flutter so
// it uses the existing session and never asks for a second sign-in.
class _PublicStory extends StatefulWidget {
  const _PublicStory({this.donation = false});
  final bool donation;
  @override
  State<_PublicStory> createState() => _PublicStoryState();
}

class _PublicStoryState extends State<_PublicStory> {
  static final site = Uri.parse(
    const bool.fromEnvironment('PASSY_STAGING')
        ? 'https://passy-staging.pages.dev/'
        : 'https://passy.id.vn/',
  );
  WebViewController? view;
  bool failed = false;
  @override
  void initState() {
    super.initState();
    open();
  }

  Future<void> open() async {
    try {
      final controller = WebViewController();
      await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      await controller.setNavigationDelegate(
        NavigationDelegate(
          onWebResourceError: (error) {
            if (mounted && error.isForMainFrame == true) {
              setState(() => failed = true);
            }
          },
          onNavigationRequest: (request) {
            final uri = Uri.tryParse(request.url);
            if (!mounted || uri == null || uri.scheme != 'https') {
              return NavigationDecision.prevent;
            }
            if (uri.origin == passySiteBase.origin) {
              if (uri.fragment == '/donation' ||
                  uri.fragment == '/donation-register') {
                Navigator.pushNamed(context, uri.fragment);
                return NavigationDecision.prevent;
              }
              if (uri.path == '/' || uri.path == site.path) {
                Navigator.maybePop(context);
                return NavigationDecision.prevent;
              }
              return NavigationDecision.navigate;
            }
            if (request.isMainFrame) {
              unawaited(launchUrl(uri, mode: LaunchMode.externalApplication));
            }
            return NavigationDecision.prevent;
          },
        ),
      );
      await controller.loadRequest(
        site
            .resolve(widget.donation ? 'quyen-gop/' : 'story.html')
            .replace(
              queryParameters: {'lang': PassyLocale.current.value.languageCode},
            ),
      );
      if (mounted) setState(() => view = controller);
    } catch (failure, trace) { reportPassyError(failure, trace, 'public_story:69');
      if (mounted) setState(() => failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (failed && widget.donation) return DeferredPage(load: donation.loadLibrary, build: () => donation.DonationPage());
    return Scaffold(
      appBar: AppBar(
        title: PassyText(widget.donation ? 'Quyên góp' : 'Về chúng tôi'),
      ),
      body: SafeArea(
        child: failed
            ? const PassyStoryTour()
            : view == null
            ? const Center(child: CircularProgressIndicator())
            : WebViewWidget(controller: view!),
      ),
    );
  }
}

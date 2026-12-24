import 'package:material_ui/material_ui.dart';

import 'links.dart';
import 'store.dart';
import 'theme.dart';
import 'widgets.dart';

/// 처음 켰을 때 한 번 보여 주는 네 장: 인사, 쓰는 법, 글씨 크기, 알림.
class Onboarding extends StatefulWidget {
  const Onboarding({super.key});

  @override
  State<Onboarding> createState() => _OnboardingState();
}

class _OnboardingState extends State<Onboarding> {
  static const _sizePage = 2, _lastPage = 3;
  final _pages = PageController();
  int _page = 0;
  bool _busy = false;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _go(int page) => _pages.animateToPage(
    page,
    duration: Duration(milliseconds: MediaQuery.disableAnimationsOf(context) ? 1 : 250),
    curve: Curves.easeOut,
  );

  /// 알림 권한은 [알림 받기]를 눌렀을 때만 묻는다. 거절해도 그대로 끝낸다.
  Future<void> _finish({required bool askNotifications}) async {
    if (_busy) return;
    _busy = true;
    final store = StoreScope.of(context);
    if (askNotifications) await store.askNotifications();
    await store.finishOnboarding();
  }

  Future<void> _openPrivacy() async {
    final toast = toaster(context);
    if (!await openOutside(Uri.parse(privacyUrl))) toast('인터넷 브라우저를 열 수 없어요', null);
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context), s = Sz.of(context);
    final small = MediaQuery.sizeOf(context).height < 620;
    // 점과 버튼 사이. 화면이 작거나 폰 글씨가 아주 크면 글 자리를 위해 조금 줄인다.
    final dotGap = small || MediaQuery.textScalerOf(context).scale(10) > 13 ? 24.0 : 40.0;
    final link = s.big ? 17.0 : 14.0;
    return PopScope(
      canPop: _page == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _go(_page - 1);
      },
      child: Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              SizedBox(
                height: 48,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: _page < _sizePage
                      ? Padding(
                          padding: const EdgeInsets.only(right: 12),
                          child: TextTap('건너뛰기', size: link, onTap: () => _go(_sizePage)),
                        )
                      : null,
                ),
              ),
              Expanded(
                child: PageView(
                  controller: _pages,
                  onPageChanged: (i) => setState(() => _page = i),
                  children: [
                    _Page(
                      image: 'hello',
                      imageLabel: '알약을 안은 다람쥐',
                      small: small,
                      title: '약 드실 시간,\n메디토리가 챙겨 드려요',
                      text: '회원가입 없이 바로 써요.\n기록은 이 폰에만 저장돼요.',
                      extra: privacyUrl.isEmpty
                          ? null
                          : TextTap('개인정보 처리방침 보기', size: s.big ? 15 : 13, color: C.chestnut, onTap: _openPrivacy),
                    ),
                    _Page(
                      image: 'celebrate',
                      imageLabel: '만세하는 다람쥐',
                      small: small,
                      title: '먹고 나서\n[복용]만 누르세요',
                      text: '하루 약을 다 드시면\n도토리 1개를 받아요.',
                    ),
                    _Page(
                      small: small,
                      title: '글씨 크기를\n골라 주세요',
                      text: '설정에서 언제든 바꿀 수 있어요.',
                      extra: Column(
                        children: [
                          _SizeOption('기본', Sz.basic, on: !s.big, onTap: () => store.setBig(false)),
                          const SizedBox(height: 10),
                          _SizeOption('크게', Sz.large, on: s.big, onTap: () => store.setBig(true)),
                        ],
                      ),
                    ),
                    _Page(
                      image: 'remind',
                      imageLabel: '알약을 내미는 다람쥐',
                      small: small,
                      title: '약 드실 시간에\n알려 드릴까요?',
                      text: '다음 화면에서 [허용]을\n눌러 주세요.',
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
                child: Column(
                  children: [
                    Semantics(
                      label: '${_lastPage + 1}장 중 ${_page + 1}장',
                      liveRegion: true,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          for (var i = 0; i <= _lastPage; i++)
                            Container(
                              width: i == _page ? 20 : 7,
                              height: 7,
                              margin: const EdgeInsets.symmetric(horizontal: 3),
                              decoration: BoxDecoration(
                                color: i == _page ? C.chestnut : const Color(0xFFE0CBAE),
                                borderRadius: BorderRadius.circular(9),
                              ),
                            ),
                        ],
                      ),
                    ),
                    SizedBox(height: dotGap),
                    WideButton(switch (_page) {
                      _sizePage => '이 크기로 할게요',
                      _lastPage => '알림 받기',
                      _ => '다음',
                    }, onTap: () => _page == _lastPage ? _finish(askNotifications: true) : _go(_page + 1)),
                    ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 48),
                      child: _page == _lastPage
                          ? TextTap('나중에 할게요', size: link, onTap: () => _finish(askNotifications: false))
                          : null,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Page extends StatelessWidget {
  const _Page({
    this.image,
    this.imageLabel = '',
    required this.small,
    required this.title,
    required this.text,
    this.extra,
  });
  final String? image;
  final String imageLabel, title, text;
  final bool small;
  final Widget? extra;

  @override
  Widget build(BuildContext context) {
    final s = Sz.of(context);
    // 글이 길거나 화면이 작으면 내려서 본다. 아래 버튼은 늘 그 자리에 있다.
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: box.maxHeight),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (image != null) ...[
                Squirrel(image!, size: small ? 130 : 200, label: imageLabel),
                SizedBox(height: small ? 14 : 24),
              ],
              Semantics(
                header: true,
                child: Text(
                  title,
                  textAlign: TextAlign.center,
                  style: ts(s.big ? 28 : 24, weight: bold, height: 1.35),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                text,
                textAlign: TextAlign.center,
                style: ts(s.big ? 20 : 17, color: C.sub, height: 1.5),
              ),
              if (extra != null) ...[const SizedBox(height: 12), extra!],
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }
}

/// 글씨 크기 고르기. 그 크기 그대로 보여 준다.
class _SizeOption extends StatelessWidget {
  const _SizeOption(this.name, this.size, {required this.on, required this.onTap});
  final String name;
  final Sz size;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tap(
    selected: on,
    onTap: onTap,
    child: Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: on ? const Color(0xFFFDF0DC) : Colors.white,
        border: Border.all(color: on ? C.acorn : C.line, width: 2),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(name, style: ts(size.name + (size.big ? 2 : 1), weight: bold)),
          Text('혈압약 · 1정 · 식후', style: ts(size.desc + 1, color: C.sub)),
        ],
      ),
    ),
  );
}

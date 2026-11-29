import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_tokens.dart';
import '../followups/follow_ups_tab.dart';
import '../vip/salon_vip_section.dart';

enum GuideTopic { vip, ordinary, vipFollowups }

class FeatureGuideScreen extends ConsumerStatefulWidget {
  const FeatureGuideScreen({super.key, required this.topic});

  final GuideTopic topic;

  @override
  ConsumerState<FeatureGuideScreen> createState() => _FeatureGuideScreenState();
}

class _FeatureGuideScreenState extends ConsumerState<FeatureGuideScreen> {
  final PageController _pages = PageController();
  int _page = 0;

  static const _vipSteps = [
    _GuideStep(
      title: 'محدوده و فهرست را انتخاب کنید',
      body: 'محدوده را بزنید و از فهرست‌های در دسترس، یکی را انتخاب کنید.',
      icon: Icons.location_on_rounded,
      smallIcon: Icons.format_list_bulleted_rounded,
    ),
    _GuideStep(
      title: 'تعداد و تخفیف را ببینید',
      body: 'گروه ۳۰، ۵۰ یا ۱۰۰ را بزنید. تعداد واقعی در خلاصهٔ سفارش می‌آید؛ تخفیف اختیاری است.',
      icon: Icons.people_alt_rounded,
      smallIcon: Icons.local_offer_rounded,
    ),
    _GuideStep(
      title: 'نمونه‌کار را بفرستید',
      body: 'با ساخت پیش‌نویس، ۳۰ دقیقه برای نمونه‌کار وقت دارید. سپس درخواست را ثبت کنید؛ ارسال پیام با ادمین است.',
      icon: Icons.add_photo_alternate_rounded,
      smallIcon: Icons.check_circle_rounded,
    ),
  ];

  static const _ordinarySteps = [
    _GuideStep(
      title: 'مشتری‌ها را انتخاب کنید',
      body: 'از بخش «مشتریان»، یک یا چند مشتری سالن را انتخاب کنید.',
      icon: Icons.people_alt_rounded,
      smallIcon: Icons.checklist_rounded,
    ),
    _GuideStep(
      title: 'متن پیام را آماده کنید',
      body: 'نام، زمان، تخفیف و اطلاعات سالن را برای هر پیام بازبینی کنید.',
      icon: Icons.edit_note_rounded,
      smallIcon: Icons.sms_outlined,
    ),
    _GuideStep(
      title: 'درخواست را ثبت کنید',
      body: 'پس از تأیید، درخواست در صف قرار می‌گیرد. نتیجه را در «فرصت‌ها» ببینید.',
      icon: Icons.outbox_rounded,
      smallIcon: Icons.check_circle_rounded,
    ),
  ];

  static const _followupSteps = [
    _GuideStep(
      title: 'مراجعه‌های VIP را باز کنید',
      body: 'در «پیگیری‌ها»، تب «مراجعه‌های VIP» را انتخاب کنید.',
      icon: Icons.workspace_premium_rounded,
      smallIcon: Icons.list_alt_rounded,
    ),
    _GuideStep(
      title: 'قصد مراجعه را ببینید',
      body: 'زمان و وضعیت هر مورد را بررسی کنید. اطلاعات تماس فقط در صورت مجوز نمایش داده می‌شود.',
      icon: Icons.event_note_rounded,
      smallIcon: Icons.visibility_outlined,
    ),
    _GuideStep(
      title: 'مراجعهٔ واقعی را ثبت کنید',
      body: 'وقتی مشتری آمد، «مراجعه کرد» را بزنید و مراجعه را ثبت کنید.',
      icon: Icons.how_to_reg_rounded,
      smallIcon: Icons.check_circle_rounded,
    ),
  ];

  List<_GuideStep> get _steps => switch (widget.topic) {
    GuideTopic.vip => _vipSteps,
    GuideTopic.ordinary => _ordinarySteps,
    GuideTopic.vipFollowups => _followupSteps,
  };

  String get _title => switch (widget.topic) {
    GuideTopic.vip => 'راهنمای پیام VIP',
    GuideTopic.ordinary => 'راهنمای پیام عادی',
    GuideTopic.vipFollowups => 'راهنمای پیگیری VIP',
  };

  String get _actionLabel => switch (widget.topic) {
    GuideTopic.vip => 'رفتن به بخش VIP',
    GuideTopic.ordinary => 'رفتن به مشتریان',
    GuideTopic.vipFollowups => 'دیدن پیگیری‌های VIP',
  };

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _openFeature() {
    switch (widget.topic) {
      case GuideTopic.vip:
        ref.read(vipSectionOpenProvider.notifier).setOpen(true);
        context.go('/opportunities');
      case GuideTopic.ordinary:
        context.go('/customers');
      case GuideTopic.vipFollowups:
        context.go(FollowUpsTab.vip.route);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTokens.bg,
      body: Stack(
        children: [
          const Positioned.fill(child: _GuideBackdrop()),
          SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: 'بستن راهنما',
                        onPressed: () => context.pop(),
                        icon: const Icon(Icons.close_rounded),
                      ),
                      Expanded(
                        child: Text(
                          _title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.end,
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: PageView.builder(
                    key: const Key('feature-guide-pages'),
                    controller: _pages,
                    itemCount: _steps.length,
                    onPageChanged: (index) => setState(() => _page = index),
                    itemBuilder: (context, index) {
                      final item = _steps[index];
                      return LayoutBuilder(
                        builder: (context, constraints) => ListView(
                          padding: const EdgeInsets.fromLTRB(24, 20, 24, 12),
                          children: [
                            SizedBox(
                              height: (constraints.maxHeight * 0.53).clamp(
                                210.0,
                                330.0,
                              ),
                              child: _GuideArt(step: item, index: index),
                            ),
                            const SizedBox(height: 22),
                            Text(
                              'گام ${index + 1} از ${_steps.length}',
                              style: const TextStyle(
                                color: AppTokens.accent,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              item.title,
                              style: Theme.of(context).textTheme.headlineMedium
                                  ?.copyWith(fontWeight: FontWeight.w800),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              item.body,
                              style: Theme.of(context).textTheme.bodyLarge
                                  ?.copyWith(
                                    color: AppTokens.textSecondary,
                                    height: 1.65,
                                  ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          for (var index = 0; index < _steps.length; index++)
                            AnimatedContainer(
                              duration: const Duration(milliseconds: 220),
                              width: index == _page ? 28 : 8,
                              height: 8,
                              margin: const EdgeInsets.symmetric(horizontal: 4),
                              decoration: BoxDecoration(
                                color: index == _page
                                    ? AppTokens.accent
                                    : AppTokens.accentSecondary.withValues(
                                        alpha: 0.55,
                                      ),
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      SizedBox(
                        width: double.infinity,
                        height: 54,
                        child: FilledButton(
                          key: const Key('feature-guide-next'),
                          onPressed: _page == _steps.length - 1
                              ? _openFeature
                              : () => _pages.nextPage(
                                  duration: const Duration(milliseconds: 280),
                                  curve: Curves.easeOutCubic,
                                ),
                          child: Text(
                            _page == _steps.length - 1 ? _actionLabel : 'بعدی',
                          ),
                        ),
                      ),
                      if (_page > 0)
                        TextButton(
                          onPressed: () => _pages.previousPage(
                            duration: const Duration(milliseconds: 280),
                            curve: Curves.easeOutCubic,
                          ),
                          child: const Text('قبلی'),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _GuideStep {
  const _GuideStep({
    required this.title,
    required this.body,
    required this.icon,
    required this.smallIcon,
  });

  final String title;
  final String body;
  final IconData icon;
  final IconData smallIcon;
}

class _GuideBackdrop extends StatelessWidget {
  const _GuideBackdrop();

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      gradient: RadialGradient(
        center: const Alignment(0.65, -0.55),
        radius: 1.2,
        colors: [
          AppTokens.accentSecondary.withValues(alpha: 0.37),
          AppTokens.surfaceElevated,
          AppTokens.bg,
        ],
        stops: const [0, 0.52, 1],
      ),
    ),
  );
}

class _GuideArt extends StatelessWidget {
  const _GuideArt({required this.step, required this.index});

  final _GuideStep step;
  final int index;

  @override
  Widget build(BuildContext context) => Center(
    child: SizedBox(
      width: 310,
      height: 285,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            width: 225,
            height: 225,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [
                  AppTokens.accentSecondary.withValues(alpha: 0.42),
                  AppTokens.accentSecondary.withValues(alpha: 0),
                ],
              ),
            ),
          ),
          Positioned(
            right: 36,
            top: 30,
            child: Transform.rotate(
              angle: -0.13,
              child: _ArtCard(
                icon: step.smallIcon,
                size: 108,
                color: AppTokens.accentSecondary,
              ),
            ),
          ),
          Positioned(
            left: 24,
            bottom: 20,
            child: Transform.rotate(
              angle: 0.11,
              child: _ArtCard(
                icon: step.icon,
                size: 175,
                color: AppTokens.accent,
              ),
            ),
          ),
          Positioned(
            right: 16,
            bottom: 37,
            child: Container(
              width: 48,
              height: 48,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: AppTokens.surfaceElevated,
                shape: BoxShape.circle,
                border: Border.all(color: AppTokens.line),
              ),
              child: Text(
                '${index + 1}',
                style: const TextStyle(
                  color: AppTokens.accent,
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _ArtCard extends StatelessWidget {
  const _ArtCard({required this.icon, required this.size, required this.color});

  final IconData icon;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(30),
      gradient: LinearGradient(
        begin: Alignment.topRight,
        end: Alignment.bottomLeft,
        colors: [color.withValues(alpha: 0.5), AppTokens.surfaceElevated],
      ),
      border: Border.all(color: color.withValues(alpha: 0.65)),
      boxShadow: [
        BoxShadow(
          color: color.withValues(alpha: 0.28),
          blurRadius: 32,
          offset: const Offset(0, 16),
        ),
      ],
    ),
    child: Icon(icon, color: AppTokens.textPrimary, size: size * 0.42),
  );
}

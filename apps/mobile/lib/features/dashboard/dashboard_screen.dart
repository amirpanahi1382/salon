import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/state/providers.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/widgets/app_widgets.dart';
import '../../shared/labels.dart';
import '../../shared/models/models.dart';
import '../followups/follow_ups_tab.dart';
import '../recovery/open_agreed_returns_screen.dart';
import 'dashboard_widgets.dart';
import 'overall_performance_card.dart';

class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key});

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  SalonOverallPerformance? _performance;
  SalonProfile? _salon;
  Object? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final salonRepo = ref.read(salonRepositoryProvider);
      final salon = await salonRepo.current();
      final performance = await salonRepo.overallPerformance();
      if (!mounted) {
        return;
      }
      setState(() {
        _salon = salon;
        _performance = performance;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authControllerProvider).user;
    final guide = _GuideCard(
      onVipTap: () => context.push('/guide/vip'),
      onOrdinaryTap: () => context.push('/guide/ordinary'),
      onVipFollowupsTap: () => context.push('/guide/vip-followups'),
    );
    if (_loading && _performance == null) {
      return Scaffold(
        body: Stack(
          children: [
            const Positioned.fill(child: DashboardBackdrop()),
            SafeArea(
              child: ListView(
                padding: const EdgeInsets.all(AppTokens.space16),
                children: [
                  guide,
                  const SizedBox(height: AppTokens.space16),
                  const LoadingSkeleton(lines: 4),
                ],
              ),
            ),
          ],
        ),
      );
    }
    if (_error != null && _performance == null) {
      return Scaffold(
        body: Stack(
          children: [
            const Positioned.fill(child: DashboardBackdrop()),
            SafeArea(
              child: ListView(
                padding: const EdgeInsets.all(AppTokens.space16),
                children: [
                  guide,
                  const SizedBox(height: AppTokens.space16),
                  ErrorView(message: friendlyError(_error!), onRetry: _load),
                ],
              ),
            ),
          ],
        ),
      );
    }
    final performance = _performance!;
    final isStaff = user?.role == 'STAFF';
    final displayName = _salon?.name ?? user?.name ?? AppStrings.appName;
    return Scaffold(
      body: Stack(
        children: [
          const Positioned.fill(child: DashboardBackdrop()),
          SafeArea(
            bottom: false,
            child: RefreshIndicator(
              onRefresh: _load,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final extra = constraints.maxWidth > AppTokens.contentMaxWidth
                      ? (constraints.maxWidth - AppTokens.contentMaxWidth) / 2
                      : AppTokens.space16;
                  final pad = extra.clamp(AppTokens.space16, 80.0);
                  return ListView(
                    primary: true,
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: EdgeInsets.fromLTRB(
                      pad,
                      AppTokens.space12,
                      pad,
                      AppTokens.space32,
                    ),
                    children: [
                      _DashboardHeader(name: displayName),
                      if (_error != null)
                        TextButton(
                          onPressed: _load,
                          child: const Text('به‌روزرسانی نشد · تلاش دوباره'),
                        ),
                      const SizedBox(height: AppTokens.space20),
                      guide,
                      const SizedBox(height: AppTokens.space16),
                      OverallPerformanceCard(
                        performance: performance,
                        onSalonMessageResultsTap: () =>
                            context.push(FollowUpsTab.customers.route),
                        onVipMessageResultsTap: () =>
                            context.push(FollowUpsTab.vip.route),
                      ),
                      if (isStaff) ...[
                        const SizedBox(height: AppTokens.space16),
                        OpenAgreedReturnsEntry(
                          onTap: () => context.push('/open-returns'),
                        ),
                      ],
                    ],
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DashboardHeader extends StatelessWidget {
  const _DashboardHeader({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              colors: [
                AppTokens.accent.withValues(alpha: 0.22),
                AppTokens.surfaceElevated.withValues(alpha: 0.92),
              ],
            ),
            border: Border.all(
              color: AppTokens.accent.withValues(alpha: 0.65),
              width: 1.4,
            ),
            boxShadow: [
              BoxShadow(
                color: AppTokens.accent.withValues(alpha: 0.16),
                blurRadius: 14,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: const Icon(
            Icons.person_outline_rounded,
            color: AppTokens.accent,
            size: 28,
          ),
        ),
        const SizedBox(width: AppTokens.space12),
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                AppStrings.dashboardWelcome,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: AppTokens.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _GuideCard extends StatelessWidget {
  const _GuideCard({
    required this.onVipTap,
    required this.onOrdinaryTap,
    required this.onVipFollowupsTap,
  });

  final VoidCallback onVipTap;
  final VoidCallback onOrdinaryTap;
  final VoidCallback onVipFollowupsTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DashboardGlassPanel(
      accent: DashboardAccent.copper,
      prominent: true,
      padding: const EdgeInsets.all(AppTokens.space20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      AppStrings.dashboardGuideTitle,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: AppTokens.space4),
                    Text(
                      AppStrings.dashboardGuideBody,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: AppTokens.textSecondary,
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppTokens.space12),
              const DashboardIconTile(
                icon: Icons.auto_stories_outlined,
                accent: DashboardAccent.copper,
                size: 58,
                iconSize: 27,
                prominent: true,
              ),
            ],
          ),
          const SizedBox(height: AppTokens.space16),
          _GuideChoice(
            key: const Key('dashboard-guide-vip'),
            label: AppStrings.dashboardGuideVipButton,
            icon: Icons.workspace_premium_outlined,
            onTap: onVipTap,
          ),
          const SizedBox(height: AppTokens.space8),
          _GuideChoice(
            key: const Key('dashboard-guide-ordinary'),
            label: AppStrings.dashboardGuideOrdinaryButton,
            icon: Icons.mail_outline_rounded,
            onTap: onOrdinaryTap,
          ),
          const SizedBox(height: AppTokens.space8),
          _GuideChoice(
            key: const Key('dashboard-guide-vip-followups'),
            label: AppStrings.dashboardGuideVipFollowupsButton,
            icon: Icons.event_available_outlined,
            onTap: onVipFollowupsTap,
          ),
        ],
      ),
    );
  }
}

class _GuideChoice extends StatelessWidget {
  const _GuideChoice({
    super.key,
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final radius = BorderRadius.circular(AppTokens.radiusMd);
    return Material(
      color: AppTokens.surface.withValues(alpha: 0.72),
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: const BorderSide(color: AppTokens.line),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppTokens.space12,
            vertical: AppTokens.space12,
          ),
          child: Row(
            children: [
              Icon(icon, color: AppTokens.accent, size: 23),
              const SizedBox(width: AppTokens.space12),
              Expanded(
                child: Text(
                  label,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const Icon(
                Icons.chevron_left_rounded,
                color: AppTokens.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

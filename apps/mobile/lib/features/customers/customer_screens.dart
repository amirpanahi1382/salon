import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors/api_exception.dart';
import '../../core/state/providers.dart';
import '../../core/state/cursor_page_state.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/widgets/app_widgets.dart';
import '../../shared/jalali.dart';
import '../../shared/jalali_date_picker.dart';
import '../../shared/labels.dart';
import '../../shared/models/models.dart';
import '../outreach/manual_outreach_selection.dart';
import '../recovery/recovery_presentation.dart';
import '../recovery/return_commitment_form.dart';
import '../vip/salon_vip_section.dart';
import 'customer_validation.dart';

class CustomersScreen extends ConsumerStatefulWidget {
  const CustomersScreen({super.key});

  @override
  ConsumerState<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends ConsumerState<CustomersScreen> {
  final _search = TextEditingController();
  List<Customer> _items = const [];
  String? _nextCursor;
  bool _hasMore = false;
  Object? _error;
  bool _loading = true;
  bool _loadingMore = false;
  bool _vipEntitled = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _nextCursor = null;
      _hasMore = false;
    });
    try {
      final page = await ref
          .read(customerRepositoryProvider)
          .list(query: _search.text);
      var entitled = false;
      try {
        entitled = (await ref.read(vipRepositoryProvider).capability()).entitled;
      } catch (_) {}
      if (!mounted) {
        return;
      }
      setState(() {
        _items = page.items;
        _nextCursor = page.nextCursor;
        _hasMore = page.hasMore;
        _vipEntitled = entitled;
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

  Future<void> _loadMore() async {
    if (_loading || _loadingMore || !_hasMore || _nextCursor == null) {
      return;
    }
    setState(() => _loadingMore = true);
    try {
      final page = await ref
          .read(customerRepositoryProvider)
          .list(query: _search.text, cursor: _nextCursor);
      if (!mounted) {
        return;
      }
      setState(() {
        _items = [..._items, ...page.items];
        _nextCursor = page.nextCursor;
        _hasMore = page.hasMore;
        _loadingMore = false;
      });
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() => _loadingMore = false);
    }
  }

  int? get _accurateCustomerCount {
    if (_loading || _error != null || _hasMore) {
      return null;
    }
    return _items.length;
  }

  Future<void> _openCreateCustomer() async {
    final created = await context.push<Object?>('/customers/new');
    if (!mounted) {
      return;
    }
    if (created == true || created is Customer) {
      await _load();
    }
  }

  Future<void> _openVipOutreach() async {
    if (!_vipEntitled) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text(AppStrings.vipNeedEntitlement)),
      );
      return;
    }
    final count = await showModalBottomSheet<int>(
      context: context,
      builder: (context) => const _VipCountSheet(),
    );
    if (count == null || !mounted) {
      return;
    }
    ref.read(vipSelectedCountProvider.notifier).setValue(count);
    ref.read(vipSectionOpenProvider.notifier).setOpen(true);
    context.go('/opportunities');
  }

  void _enterOrdinarySelection() {
    if (_items.isEmpty) {
      return;
    }
    ref.read(manualOutreachSelectionProvider.notifier).enterSelection();
  }

  void _toggleCustomer(Customer customer) {
    final ok = ref
        .read(manualOutreachSelectionProvider.notifier)
        .toggle(customer);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text(AppStrings.selectionLimitReached)),
      );
    }
  }

  Future<void> _openCustomerDetails(Customer customer) async {
    final deleted = await context.push<bool>('/customers/${customer.id}');
    if (deleted == true && mounted) {
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final outreach = ref.watch(manualOutreachSelectionProvider);
    final selecting = outreach.selecting;
    return Scaffold(
      appBar: AppBar(
        title: const Text(AppStrings.customers),
        leading: selecting
            ? IconButton(
                tooltip: 'بازگشت',
                icon: const BackButtonIcon(),
                onPressed: () {
                  ref.read(manualOutreachSelectionProvider.notifier).cancelPendingSelection();
                  if (context.canPop()) {
                    context.pop();
                  } else {
                    context.go('/opportunities');
                  }
                },
              )
            : null,
      ),
      bottomNavigationBar: selecting
          ? Material(
              color: Colors.transparent,
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppTokens.space16,
                    AppTokens.space8,
                    AppTokens.space16,
                    AppTokens.space8,
                  ),
                  child: FilledButton(
                    key: const Key('customers-continue-outreach'),
                    onPressed: outreach.selectedCount == 0
                        ? null
                        : () {
                            ref
                                .read(manualOutreachSelectionProvider.notifier)
                                .confirmAndFocusOpportunities();
                            context.go('/opportunities');
                          },
                    child: Text(
                      AppStrings.continueToSendMessageFor(
                        outreach.selectedCount,
                      ),
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ),
            )
          : null,
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppTokens.space16,
              AppTokens.space8,
              AppTokens.space16,
              AppTokens.space12,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!selecting) ...[
                  _CustomersActionCard(
                    key: const Key('customers-ordinary-outreach'),
                    title: AppStrings.selectSalonCustomersForMessage,
                    subtitle: AppStrings.ordinaryMessageToRegisteredCustomers,
                    icon: Icons.groups_outlined,
                    onTap: _items.isEmpty ? null : _enterOrdinarySelection,
                  ),
                  const SizedBox(height: AppTokens.space12),
                  _CustomersActionCard(
                    key: const Key('customers-vip-outreach'),
                    title: AppStrings.vipSendMessageTitle,
                    subtitle: AppStrings.vipAttractNewInSalonRange,
                    icon: Icons.military_tech_outlined,
                    emphasized: true,
                    onTap: _openVipOutreach,
                  ),
                  const SizedBox(height: AppTokens.space16),
                ] else ...[
                  _CustomersActionCard(
                    key: const Key('customers-ordinary-outreach'),
                    title: AppStrings.selectSalonCustomersForMessage,
                    subtitle: AppStrings.ordinaryMessageToRegisteredCustomers,
                    icon: Icons.groups_outlined,
                    compact: true,
                    onTap: null,
                  ),
                  const SizedBox(height: AppTokens.space12),
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: AppTokens.space12,
                    runSpacing: AppTokens.space8,
                    children: [
                      _CountChip(
                        icon: Icons.people_outline,
                        label: AppStrings.selectedCustomersChip(
                          outreach.selectedCount,
                        ),
                      ),
                      Container(
                        width: 1,
                        height: 18,
                        color: AppTokens.line,
                      ),
                      TextButton(
                        key: const Key('customers-cancel-selection'),
                        onPressed: () => ref
                            .read(manualOutreachSelectionProvider.notifier)
                            .cancelPendingSelection(),
                        child: const Text(AppStrings.cancelSelection),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppTokens.space12),
                ],
                TextField(
                  controller: _search,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: AppStrings.searchCustomers,
                    prefixIcon: const Icon(Icons.search),
                    filled: true,
                    fillColor: AppTokens.surfaceGlass,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: AppTokens.space16,
                      vertical: 14,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppTokens.radiusLg),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppTokens.radiusLg),
                      borderSide: const BorderSide(color: AppTokens.line),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppTokens.radiusLg),
                      borderSide: const BorderSide(color: AppTokens.accent),
                    ),
                  ),
                  onSubmitted: (_) => _load(),
                  onChanged: (value) {
                    if (value.isEmpty) {
                      _load();
                    }
                  },
                ),
              ],
            ),
          ),
          if (outreach.limitMessage != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppTokens.space16,
                0,
                AppTokens.space16,
                AppTokens.space8,
              ),
              child: Text(
                outreach.limitMessage!,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          if (!selecting &&
              !_loading &&
              _error == null &&
              _items.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppTokens.space16,
                0,
                AppTokens.space16,
                AppTokens.space8,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      AppStrings.salonCustomersHeading,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  if (_accurateCustomerCount != null)
                    _CountChip(
                      icon: Icons.people_outline,
                      label: AppStrings.salonCustomerCountChip(
                        _accurateCustomerCount!,
                      ),
                    ),
                ],
              ),
            ),
          ],
          Expanded(
            child: _loading
                ? const LoadingView()
                : _error != null
                ? ErrorView(message: friendlyError(_error!), onRetry: _load)
                : RefreshIndicator(
                    onRefresh: _load,
                    child: PagedNotificationListener(
                      hasMore: _hasMore,
                      loading: _loading || _loadingMore,
                      onLoadMore: _loadMore,
                      child: _items.isEmpty
                          ? ListView(
                              primary: true,
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppTokens.space16,
                              ),
                              children: [
                                const SizedBox(height: 48),
                                EmptyStateView(
                                  title: _search.text.trim().isEmpty
                                      ? AppStrings.noCustomers
                                      : AppStrings.noMatchingCustomers,
                                  body: _search.text.trim().isEmpty
                                      ? AppStrings.addFirstCustomer
                                      : AppStrings.changeCustomerSearch,
                                  action: _search.text.trim().isNotEmpty
                                      ? null
                                      : Wrap(
                                          alignment: WrapAlignment.center,
                                          spacing: 8,
                                          runSpacing: 8,
                                          children: [
                                            FilledButton(
                                              onPressed: _openCreateCustomer,
                                              child: const Text(
                                                AppStrings.addCustomer,
                                              ),
                                            ),
                                            OutlinedButton(
                                              onPressed: () async {
                                                final imported = await context
                                                    .push<bool>(
                                                      '/customers/import',
                                                    );
                                                if (imported == true &&
                                                    mounted) {
                                                  _load();
                                                }
                                              },
                                              child: const Text(
                                                AppStrings.importFromExcel,
                                              ),
                                            ),
                                          ],
                                        ),
                                ),
                              ],
                            )
                          : ListView.separated(
                              primary: true,
                              padding: const EdgeInsets.fromLTRB(
                                AppTokens.space16,
                                0,
                                AppTokens.space16,
                                AppTokens.space16,
                              ),
                              itemCount:
                                  _items.length + 1 + (_hasMore ? 1 : 0),
                              separatorBuilder: (_, _) =>
                                  const SizedBox(height: AppTokens.space12),
                              itemBuilder: (context, index) {
                                if (index < _items.length) {
                                  final customer = _items[index];
                                  final selected = outreach.isSelected(
                                    customer.id,
                                  );
                                  return _SalonCustomerCard(
                                    key: Key('customer-card-${customer.id}'),
                                    customer: customer,
                                    selecting: selecting,
                                    selected: selected,
                                    onTap: selecting
                                        ? () => _toggleCustomer(customer)
                                        : () => _openCustomerDetails(customer),
                                  );
                                }
                                if (index == _items.length) {
                                  return _AddCustomerCard(
                                    onTap: _openCreateCustomer,
                                  );
                                }
                                return PagedFooter(loading: _loadingMore);
                              },
                            ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _CustomersActionCard extends StatelessWidget {
  const _CustomersActionCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.onTap,
    this.emphasized = false,
    this.compact = false,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final VoidCallback? onTap;
  final bool emphasized;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final enabled = onTap != null || compact;
    final chevron = Directionality.of(context) == TextDirection.rtl
        ? Icons.chevron_left
        : Icons.chevron_right;
    final content = Row(
      children: [
        _CircleGlyph(
          icon: icon,
          emphasized: emphasized,
          compact: compact,
        ),
        const SizedBox(width: AppTokens.space12),
        Expanded(
          child: compact
              ? Text(
                  title,
                  style: theme.textTheme.titleSmall,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  softWrap: true,
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.titleSmall,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: AppTokens.space4),
                    Text(
                      subtitle,
                      style: theme.textTheme.bodySmall,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
        ),
        if (!compact) ...[
          const SizedBox(width: AppTokens.space8),
          Icon(chevron, color: AppTokens.textSecondary),
        ],
      ],
    );
    return Semantics(
      button: onTap != null,
      enabled: onTap != null,
      label: '$title. $subtitle',
      child: Opacity(
        opacity: enabled ? 1 : 0.55,
        child: AppSurface(
          tone: emphasized ? AppSurfaceTone.hero : AppSurfaceTone.base,
          radius: AppTokens.radiusLg,
          padding: EdgeInsets.symmetric(
            horizontal: compact ? AppTokens.space12 : AppTokens.space16,
            vertical: compact ? AppTokens.space8 : AppTokens.space16,
          ),
          onTap: onTap,
          child: content,
        ),
      ),
    );
  }
}

class _CircleGlyph extends StatelessWidget {
  const _CircleGlyph({
    required this.icon,
    required this.emphasized,
    this.compact = false,
  });

  final IconData icon;
  final bool emphasized;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final size = compact ? 36.0 : 44.0;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: emphasized ? AppTokens.accentMuted : AppTokens.surfaceElevated,
        border: Border.all(
          color: emphasized ? AppTokens.accent.withValues(alpha: 0.45) : AppTokens.line,
        ),
      ),
      child: Icon(
        icon,
        size: compact ? 18 : 22,
        color: emphasized ? AppTokens.accent : AppTokens.textSecondary,
      ),
    );
  }
}

class _CountChip extends StatelessWidget {
  const _CountChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppTokens.space12,
        vertical: AppTokens.space8,
      ),
      decoration: BoxDecoration(
        color: AppTokens.accentMuted,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: AppTokens.accent),
          const SizedBox(width: AppTokens.space8),
          Text(
            label,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: AppTokens.accent,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _SalonCustomerCard extends StatelessWidget {
  const _SalonCustomerCard({
    super.key,
    required this.customer,
    required this.selecting,
    required this.selected,
    required this.onTap,
  });

  final Customer customer;
  final bool selecting;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final chevron = Directionality.of(context) == TextDirection.rtl
        ? Icons.chevron_left
        : Icons.chevron_right;
    final radius = AppTokens.radiusLg;
    final label = selecting
        ? '${AppStrings.outreachSelectCustomer} ${customer.fullName}'
        : customer.fullName;
    return Semantics(
      button: true,
      selected: selecting ? selected : null,
      label: label,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(radius),
          child: Ink(
            decoration: BoxDecoration(
              color: selected
                  ? Color.alphaBlend(AppTokens.accentMuted, AppTokens.surface)
                  : AppTokens.surface,
              borderRadius: BorderRadius.circular(radius),
              border: Border.all(
                color: selected ? AppTokens.accent : AppTokens.line,
                width: selected ? 1.25 : 1,
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppTokens.space16,
                vertical: AppTokens.space12,
              ),
              child: Row(
                children: [
                  _CustomerPersonBadge(selected: selected),
                  const SizedBox(width: AppTokens.space12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          customer.fullName,
                          style: theme.textTheme.titleSmall,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: AppTokens.space4),
                        LtrText(
                          customer.phoneNumber,
                          style: theme.textTheme.bodySmall,
                          maxLines: 1,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppTokens.space8),
                  if (selecting)
                    ExcludeSemantics(
                      child: IgnorePointer(
                        child: Checkbox(
                          value: selected,
                          onChanged: (_) {},
                        ),
                      ),
                    )
                  else
                    Icon(chevron, color: AppTokens.textSecondary),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CustomerPersonBadge extends StatelessWidget {
  const _CustomerPersonBadge({required this.selected});

  final bool selected;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: selected ? AppTokens.accentMuted : AppTokens.surfaceElevated,
        border: Border.all(
          color: selected ? AppTokens.accent.withValues(alpha: 0.45) : AppTokens.line,
        ),
      ),
      child: Icon(
        Icons.person_outline,
        color: selected ? AppTokens.accent : AppTokens.textSecondary,
      ),
    );
  }
}

class _AddCustomerCard extends StatelessWidget {
  const _AddCustomerCard({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: AppStrings.addCustomer,
      child: AppSurface(
        radius: AppTokens.radiusLg,
        onTap: onTap,
        child: Row(
          children: [
            Expanded(
              child: Text(
                AppStrings.addCustomer,
                key: const Key('customers-add'),
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  color: AppTokens.accentSecondary,
                ),
              ),
            ),
            const SizedBox(width: AppTokens.space12),
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: AppTokens.accentSecondary.withValues(alpha: 0.7),
                ),
              ),
              child: const Icon(
                Icons.add,
                color: AppTokens.accentSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class CustomerFormScreen extends ConsumerStatefulWidget {
  const CustomerFormScreen({super.key, this.customer});

  final Customer? customer;

  @override
  ConsumerState<CustomerFormScreen> createState() => _CustomerFormScreenState();
}

class _CustomerFormScreenState extends ConsumerState<CustomerFormScreen> {
  late final TextEditingController _first;
  late final TextEditingController _last;
  late final TextEditingController _phone;
  String? _error;
  bool _loading = false;
  bool _created = false;
  Customer? _createdCustomer;

  @override
  void initState() {
    super.initState();
    _first = TextEditingController(text: widget.customer?.firstName ?? '');
    _last = TextEditingController(text: widget.customer?.lastName ?? '');
    _phone = TextEditingController(text: widget.customer?.phoneNumber ?? '');
  }

  @override
  void dispose() {
    _first.dispose();
    _last.dispose();
    _phone.dispose();
    super.dispose();
  }

  bool get _isCreate => widget.customer == null;

  void _returnToCustomers() {
    final result = _createdCustomer ?? _created;
    if (context.canPop()) {
      context.pop(result);
      return;
    }
    context.go('/customers');
  }

  Future<void> _save() async {
    final firstNameError = CustomerFieldValidation.firstNameError(_first.text);
    final lastNameError = CustomerFieldValidation.lastNameError(_last.text);
    final phoneError = CustomerFieldValidation.phoneError(_phone.text);
    if (firstNameError != null || lastNameError != null || phoneError != null) {
      setState(() {
        _error = firstNameError ?? lastNameError ?? phoneError;
      });
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      if (_isCreate) {
        final created = await ref
            .read(customerRepositoryProvider)
            .create(
              firstName: _first.text.trim(),
              lastName: _last.text.trim(),
              phoneNumber: _phone.text,
            );
        if (!mounted) {
          return;
        }
        setState(() {
          _createdCustomer = created;
          _created = true;
          _loading = false;
        });
      } else {
        await ref
            .read(customerRepositoryProvider)
            .update(
              id: widget.customer!.id,
              firstName: _first.text.trim(),
              lastName: _last.text.trim(),
              phoneNumber: _phone.text,
            );
        if (!mounted) {
          return;
        }
        context.pop(true);
      }
    } catch (error) {
      setState(() => _error = friendlyError(error));
    } finally {
      if (mounted && !_created) {
        setState(() => _loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_isCreate,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop || !_isCreate) {
          return;
        }
        _returnToCustomers();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            _isCreate ? AppStrings.addCustomer : AppStrings.editCustomer,
          ),
          leading: _isCreate
              ? IconButton(
                  icon: const BackButtonIcon(),
                  onPressed: _returnToCustomers,
                )
              : null,
        ),
        body: _created
            ? ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  Text(
                    AppStrings.customerCreated,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 24),
                  FilledButton(
                    onPressed: _returnToCustomers,
                    child: const Text(AppStrings.backToCustomers),
                  ),
                ],
              )
            : ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  AppTextField(label: AppStrings.firstName, controller: _first),
                  const SizedBox(height: 12),
                  AppTextField(label: AppStrings.lastName, controller: _last),
                  const SizedBox(height: 12),
                  AppTextField(
                    label: AppStrings.phoneNumber,
                    controller: _phone,
                    keyboardType: TextInputType.phone,
                    textDirection: TextDirection.ltr,
                  ),
                  const SizedBox(height: 8),
                  const Text(AppStrings.phoneHint),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ],
                  const SizedBox(height: 24),
                  AppButton(
                    label: AppStrings.save,
                    onPressed: _save,
                    loading: _loading,
                  ),
                  if (_isCreate) ...[
                    const SizedBox(height: 12),
                    FilledButton(
                      key: const Key('import-customers-from-excel'),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppTokens.success,
                        foregroundColor: AppTokens.textPrimary,
                      ),
                      onPressed: () async {
                        final imported = await context.push<bool>(
                          '/customers/import',
                        );
                        if (!context.mounted) {
                          return;
                        }
                        if (imported == true) {
                          context.pop(true);
                        }
                      },
                      child: const Text(AppStrings.importCustomersViaExcel),
                    ),
                  ],
                ],
              ),
      ),
    );
  }
}

class CustomerDetailScreen extends ConsumerStatefulWidget {
  const CustomerDetailScreen({super.key, required this.customerId});

  final String customerId;

  @override
  ConsumerState<CustomerDetailScreen> createState() =>
      _CustomerDetailScreenState();
}

class _CustomerDetailScreenState extends ConsumerState<CustomerDetailScreen> {
  Customer? _customer;
  CustomerIntelligence? _intelligence;
  List<Visit> _visits = const [];
  String? _visitsCursor;
  bool _visitsHasMore = false;
  bool _loadingMoreVisits = false;
  List<CustomerActivityItem> _activity = const [];
  String? _activityCursor;
  bool _activityHasMore = false;
  bool _loadingMoreActivity = false;
  late final CursorPageState<MessageDelivery> _messagesPage = CursorPageState(
    keyOf: (item) => item.id, changed: () { if (mounted) setState(() {}); },
  );
  late final CursorPageState<ReturnCommitment> _commitmentsPage = CursorPageState(
    keyOf: (item) => item.id, changed: () { if (mounted) setState(() {}); },
  );
  late final CursorPageState<ObservedReturn> _observedPage = CursorPageState(
    keyOf: (item) => item.visitId, changed: () { if (mounted) setState(() {}); },
  );
  List<MessageDelivery> get _messages => _messagesPage.items;
  List<ReturnCommitment> get _commitments => _commitmentsPage.items;
  List<ObservedReturn> get _observedReturns => _observedPage.items;
  Object? _error;
  bool _loading = true;
  int _loadGeneration = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant CustomerDetailScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.customerId != widget.customerId) _load();
  }

  Future<void> _load() async {
    final generation = ++_loadGeneration;
    setState(() {
      _loading = true;
      _error = null;
      _customer = null;
      _intelligence = null;
    });
    try {
      final customer = await ref
          .read(customerRepositoryProvider)
          .getById(widget.customerId);
      final intelligence = await ref
          .read(intelligenceRepositoryProvider)
          .forCustomer(widget.customerId);
      final visits = await ref
          .read(visitRepositoryProvider)
          .listForCustomer(widget.customerId);
      final activity = await ref
          .read(customerRepositoryProvider)
          .listActivity(widget.customerId);
      if (!mounted || generation != _loadGeneration) {
        return;
      }
      setState(() {
        _customer = customer;
        _intelligence = intelligence;
        _visits = visits.items;
        _visitsCursor = visits.nextCursor;
        _visitsHasMore = visits.hasMore;
        _activity = activity.items;
        _activityCursor = activity.nextCursor;
        _activityHasMore = activity.hasMore;
        _loading = false;
      });
      await _loadRecovery();
    } catch (error) {
      if (!mounted || generation != _loadGeneration) {
        return;
      }
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  Future<void> _loadMoreVisits() async {
    if (_loading || _loadingMoreVisits || !_visitsHasMore || _visitsCursor == null) {
      return;
    }
    setState(() => _loadingMoreVisits = true);
    try {
      final page = await ref
          .read(visitRepositoryProvider)
          .listForCustomer(widget.customerId, cursor: _visitsCursor);
      if (!mounted) {
        return;
      }
      setState(() {
        _visits = [..._visits, ...page.items];
        _visitsCursor = page.nextCursor;
        _visitsHasMore = page.hasMore;
        _loadingMoreVisits = false;
      });
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() => _loadingMoreVisits = false);
    }
  }

  Future<void> _loadMoreActivity() async {
    if (_loading || _loadingMoreActivity || !_activityHasMore || _activityCursor == null) {
      return;
    }
    setState(() => _loadingMoreActivity = true);
    try {
      final page = await ref
          .read(customerRepositoryProvider)
          .listActivity(widget.customerId, cursor: _activityCursor);
      if (!mounted) {
        return;
      }
      setState(() {
        final seen = {for (final item in _activity) '${item.type}:${item.id}'};
        _activity = [
          ..._activity,
          ...page.items.where((item) => seen.add('${item.type}:${item.id}')),
        ];
        _activityCursor = page.nextCursor;
        _activityHasMore = page.hasMore;
        _loadingMoreActivity = false;
      });
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() => _loadingMoreActivity = false);
    }
  }

  Future<void> _loadRecovery() async {
    _messagesPage.reset();
    _commitmentsPage.reset();
    _observedPage.reset();
    await Future.wait([_loadMoreMessages(), _loadMoreCommitments(), _loadMoreObserved()]);
  }

  Future<void> _loadMoreMessages() => _messagesPage.load((cursor) =>
      ref.read(messageRepositoryProvider).listForCustomer(widget.customerId, cursor: cursor));

  Future<void> _loadMoreCommitments() => _commitmentsPage.load((cursor) =>
      ref.read(returnCommitmentRepositoryProvider).listForCustomer(widget.customerId, cursor: cursor));

  Future<void> _loadMoreObserved() => _observedPage.load((cursor) =>
      ref.read(returnCommitmentRepositoryProvider).listObservedReturns(widget.customerId, cursor: cursor));

  Future<void> _recordCommitment(MessageDelivery message) async {
    final saved = await showReturnCommitmentForm(
      context: context,
      ref: ref,
      customerId: widget.customerId,
      messageRequestId: message.id,
    );
    if (saved != null) {
      await _load();
    }
  }

  Future<void> _editCommitment(ReturnCommitment commitment) async {
    if (!isOpenReturnCommitment(commitment)) {
      return;
    }
    final saved = await showReturnCommitmentForm(
      context: context,
      ref: ref,
      customerId: widget.customerId,
      existing: commitment,
    );
    if (saved != null) {
      await _load();
    } else {
      await _loadRecovery();
    }
  }

  Future<void> _arrive(ReturnCommitment commitment) async {
    await context.push<bool>(
      '/customers/${widget.customerId}/record-visit',
      extra: commitment,
    );
    await _load();
  }

  Future<void> _deleteCustomer(Customer customer) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text(AppStrings.deleteCustomer),
        content: const Text(AppStrings.deleteCustomerConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text(AppStrings.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text(AppStrings.delete),
          ),
        ],
      ),
    );
    if (confirmed != true) {
      return;
    }
    try {
      await ref.read(customerRepositoryProvider).delete(customer.id);
      if (!mounted) {
        return;
      }
      if (context.canPop()) {
        context.pop(true);
      } else {
        context.go('/customers');
      }
    } catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(friendlyError(error))));
    }
  }

  Future<void> _deleteVisit(Visit visit) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text(AppStrings.deleteVisit),
        content: const Text(AppStrings.deleteVisitConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text(AppStrings.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text(AppStrings.delete),
          ),
        ],
      ),
    );
    if (confirmed != true) {
      return;
    }
    try {
      await ref.read(visitRepositoryProvider).delete(visit.id);
      if (!mounted) {
        return;
      }
      await _load();
    } catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(friendlyError(error))));
    }
  }

  List<Widget> _outcomeCards(BuildContext context) {
    final backed = [
      for (final row in _commitments)
        if (row.commitmentBackedReturn != null) row,
    ];
    final observed = _commitmentsPage.hasMore ? <ObservedReturn>[] : observedReturnsWithoutCommitmentWins(
      observed: _observedReturns,
      commitments: _commitments,
    );
    if (backed.isEmpty && observed.isEmpty) {
      return const [];
    }
    return [
      for (final row in backed)
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  commitmentBackedHeadline(),
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 8),
                Text(commitmentBackedBody()),
                const SizedBox(height: 8),
                Text(
                  '${AppStrings.agreedAtLabel}: ${formatJalaliDateTime(row.expectedAt)}',
                ),
                Text(
                  '${AppStrings.actualVisitLabel}: ${formatJalaliDateTime(row.commitmentBackedReturn!.visitedAt)}',
                ),
                const SizedBox(height: 8),
                Text(associatedRevenueCopy(row.commitmentBackedReturn!.associatedRevenue)),
              ],
            ),
          ),
        ),
      for (final row in observed)
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  observedReturnCopy(),
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 8),
                Text(associatedRevenueCopy(row.associatedRevenue)),
              ],
            ),
          ),
        ),
    ];
  }

  List<Widget> _agreedReturnCards(BuildContext context) {
    if (_commitments.isEmpty) {
      return const [];
    }
    return [
      Text(
        AppStrings.agreedReturnsTitle,
        style: Theme.of(context).textTheme.titleMedium,
      ),
      const SizedBox(height: 8),
      for (final row in _commitments)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  formatJalaliPrettyDate(row.expectedAt),
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                Text(formatClock(row.expectedAt)),
                const SizedBox(height: 4),
                Text(
                  row.isFulfilled
                      ? AppStrings.recoveryCommitmentBackedTitle
                      : !row.operationallyOpen
                          ? AppStrings.operationallySettledUnlinked
                          : isAgreedTimePast(row)
                              ? AppStrings.agreedTimePast
                              : AppStrings.agreedReturnCaption,
                ),
                if (row.recordedBySupport)
                  Text(
                    AppStrings.recordedBySupport,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                if (isOpenReturnCommitment(row)) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      OutlinedButton(
                        onPressed: () => _editCommitment(row),
                        child: const Text(AppStrings.editAgreedReturn),
                      ),
                      FilledButton(
                        onPressed: () => _arrive(row),
                        child: const Text(AppStrings.markArrived),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      const SizedBox(height: 8),
    ];
  }

  List<Widget> _messageHistory(BuildContext context) {
    if ((_messagesPage.loading || _messagesPage.error != null) && _messages.isEmpty) {
      return const [];
    }
    return [
      Text(
        AppStrings.customerMessagesTitle,
        style: Theme.of(context).textTheme.titleMedium,
      ),
      const SizedBox(height: 8),
      if (_messages.isEmpty)
        const Padding(
          padding: EdgeInsets.only(bottom: 16),
          child: Text(AppStrings.noCustomerMessages),
        )
      else
        for (final message in _messages)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    message.opportunityType == null
                        ? AppStrings.messageManualOrigin
                        : AppStrings.messageOpportunityOrigin,
                  ),
                  Text(messageStatusLabel(message.status)),
                  Text(
                    formatJalaliDateTime(message.submittedAt ?? message.createdAt),
                  ),
                  if (canRecordReturnCommitment(message)) ...[
                    const SizedBox(height: 8),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: OutlinedButton(
                        onPressed: () => _recordCommitment(message),
                        child: const Text(AppStrings.recordAgreedReturn),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
      const SizedBox(height: 8),
    ];
  }

  Widget _recoveryPageControl<T>(
    CursorPageState<T> page,
    Future<void> Function() load,
    String label,
  ) {
    if (page.error != null) {
      return ErrorView(message: friendlyError(page.error!), onRetry: load);
    }
    if (page.loading) return const Center(child: CircularProgressIndicator());
    if (page.hasMore) {
      return TextButton(onPressed: load, child: Text(label));
    }
    return const SizedBox.shrink();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading && _customer == null) {
      return const Scaffold(body: LoadingView());
    }
    if (_error != null && _customer == null) {
      return Scaffold(
        appBar: AppBar(),
        body: ErrorView(message: friendlyError(_error!), onRetry: _load),
      );
    }
    final customer = _customer!;
    final intelligence = _intelligence;
    final canManage = ref.watch(authControllerProvider).user?.role != 'STAFF';
    return Scaffold(
      appBar: AppBar(
        title: Text(customer.fullName),
        actions: [
          TextButton(
            onPressed: () async {
              final created = await context.push<Object?>('/customers/new');
              if (!context.mounted) {
                return;
              }
              if (created == true || created is Customer) {
                context.go('/customers');
              }
            },
            child: const Text(AppStrings.addCustomer),
          ),
          if (canManage)
            IconButton(
              tooltip: AppStrings.editCustomer,
              onPressed: () async {
                final updated = await context.push<bool>(
                  '/customers/${customer.id}/edit',
                  extra: customer,
                );
                if (updated == true) {
                  _load();
                }
              },
              icon: const Icon(Icons.edit_outlined),
            ),
          if (canManage)
            IconButton(
              tooltip: AppStrings.deleteCustomer,
              onPressed: () => _deleteCustomer(customer),
              icon: const Icon(Icons.delete_outline),
            ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          final recorded = await context.push<bool>(
            '/customers/${customer.id}/record-visit',
          );
          if (recorded == true) {
            _load();
          }
        },
        icon: const Icon(Icons.event_available_outlined),
        label: const Text(AppStrings.recordVisit),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: OutlinedButton(
            onPressed: () => context.push('/customers/${customer.id}/visit-intention'),
            child: const Text(AppStrings.recordVisitIntention),
          ),
        ),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: PagedNotificationListener(
          hasMore: _visitsHasMore || _activityHasMore,
          loading: _loading || _loadingMoreVisits || _loadingMoreActivity,
          onLoadMore: () {
            _loadMoreVisits();
            _loadMoreActivity();
          },
          child: ListView(
          primary: true,
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
          children: [
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    customer.fullName,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 8),
                  LtrText(customer.phoneNumber),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton(
                      onPressed: () => context.push('/customers/${customer.id}/visit-intentions'),
                      child: const Text(AppStrings.inspectVisitIntentions),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            if (intelligence != null) ...[
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      AppStrings.completedRevenueTitle,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 8),
                    LtrText(
                      '${intelligence.revenue?.totalRevenue ?? '0.00'} ${AppStrings.rial}',
                    ),
                    Text(
                      '${toPersianDigits('${intelligence.revenue?.transactionCount ?? 0}')} تراکنش تکمیل‌شده',
                    ),
                    if (intelligence.revenue?.averageSpendPerVisit != null)
                      Text(
                        '${AppStrings.avgSpendPerVisit} ${intelligence.revenue!.averageSpendPerVisit} ${AppStrings.rial}',
                      ),
                    if (intelligence.revenue?.averageRevenuePerTransaction !=
                        null)
                      Text(
                        '${AppStrings.avgRevenuePerTransaction} ${intelligence.revenue!.averageRevenuePerTransaction} ${AppStrings.rial}',
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ],
            ..._outcomeCards(context),
            ..._agreedReturnCards(context),
            ..._messageHistory(context),
            _recoveryPageControl(
              _commitmentsPage, _loadMoreCommitments, AppStrings.loadMoreAgreedReturns,
            ),
            if (_commitmentsPage.hasMore && _observedReturns.isNotEmpty)
              const Text(AppStrings.observedPendingCommitments),
            _recoveryPageControl(
              _observedPage, _loadMoreObserved, AppStrings.loadMoreObservedReturns,
            ),
            _recoveryPageControl(
              _messagesPage, _loadMoreMessages, AppStrings.loadMoreMessages,
            ),
            Builder(
              builder: (context) {
                final visibleActivity = [
                  for (final item in _activity)
                    if (item.type != 'VISIT')
                      item,
                ];
                if (visibleActivity.isEmpty && !_activityHasMore) {
                  return const SizedBox.shrink();
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      AppStrings.customerActivity,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    ...visibleActivity.map((item) {
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(customerActivityTitle(item)),
                        subtitle: Text(
                          item.type == 'MANUAL_MESSAGE' ||
                                  item.type == 'OPPORTUNITY_ACTION'
                              ? '${customerActivitySubtitle(item)}\n${formatJalaliDateTime(item.occurredAt)}'
                              : customerActivitySubtitle(item),
                        ),
                        isThreeLine: item.type == 'MANUAL_MESSAGE' ||
                            item.type == 'OPPORTUNITY_ACTION',
                      );
                    }),
                    if (_activityHasMore)
                      PagedFooter(loading: _loadingMoreActivity),
                    const SizedBox(height: 16),
                  ],
                );
              },
            ),
            Text(
              AppStrings.visitHistory,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            if (_visits.isEmpty)
              const EmptyStateView(
                title: AppStrings.noVisits,
                body: AppStrings.emptyVisitHistoryBody,
              )
            else
              ..._visits.map(
                (visit) => ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: canManage
                      ? IconButton(
                          tooltip: AppStrings.deleteVisit,
                          onPressed: () => _deleteVisit(visit),
                          icon: const Icon(Icons.delete_outline),
                        )
                      : null,
                  title: Text(formatJalaliDateTime(visit.visitedAt)),
                  subtitle: Text(
                    '${visit.serviceLabel} · ${visit.amountLabel}',
                  ),
                ),
              ),
            if (_visitsHasMore) PagedFooter(loading: _loadingMoreVisits),
          ],
        ),
        ),
      ),
    );
  }
}

class RecordVisitScreen extends ConsumerStatefulWidget {
  const RecordVisitScreen({
    super.key,
    this.customerId,
    this.commitment,
    this.visitIntentionId,
    this.createCustomer = false,
    this.disclosedDisplayName,
    this.disclosedPhone,
    this.identityDisclosure,
  });

  final String? customerId;
  final ReturnCommitment? commitment;
  final String? visitIntentionId;
  final bool createCustomer;
  final String? disclosedDisplayName;
  final String? disclosedPhone;
  final String? identityDisclosure;

  @override
  ConsumerState<RecordVisitScreen> createState() => _RecordVisitScreenState();
}

final _amountPattern = RegExp(r'^(0|[1-9]\d*)(\.\d{1,2})?$');

class _RecordVisitScreenState extends ConsumerState<RecordVisitScreen> {
  DateTime _visitedAt = DateTime.now();
  String? _error;
  bool _phoneExists = false;
  bool _loading = false;
  String? _idempotencyKey;
  List<SalonService> _services = const [];
  String? _serviceId;
  bool _loadingServices = false;
  final _amount = TextEditingController();
  final _firstName = TextEditingController();
  final _lastName = TextEditingController();
  final _phone = TextEditingController();

  bool get _canCaptureSale {
    final role = ref.read(authControllerProvider).user?.role;
    return role == 'OWNER' || role == 'MANAGER';
  }

  bool get _mayShowDisclosure {
    final basis = widget.identityDisclosure;
    return basis == 'SALON_SUPPLIED' || basis == 'ADMIN_AUTHORIZED';
  }

  @override
  void initState() {
    super.initState();
    if (widget.createCustomer && _mayShowDisclosure && CustomerFieldValidation.isValidPhone(widget.disclosedPhone ?? '')) {
      _phone.text = widget.disclosedPhone!;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_canCaptureSale) {
        _loadServices();
      }
    });
  }

  @override
  void dispose() {
    _amount.dispose();
    _firstName.dispose();
    _lastName.dispose();
    _phone.dispose();
    super.dispose();
  }

  String _newIdempotencyKey() {
    final rnd = Random.secure();
    final bytes = List<int>.generate(16, (_) => rnd.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  String _normalizedAmount() {
    return _amount.text.replaceAll(',', '').replaceAll(' ', '').trim();
  }

  Future<void> _loadServices() async {
    setState(() {
      _loadingServices = true;
      _error = null;
    });
    try {
      final page = await ref.read(serviceRepositoryProvider).list();
      if (!mounted) {
        return;
      }
      final active = page.items
          .where((item) => item.status == 'ACTIVE')
          .toList();
      setState(() {
        _services = active;
        _serviceId = active.any((item) => item.id == _serviceId)
            ? _serviceId
            : (active.isEmpty ? null : active.first.id);
        _loadingServices = false;
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _error = friendlyError(error);
        _loadingServices = false;
      });
    }
  }

  Future<void> _pickDate() async {
    final selected = await showJalaliDatePicker(
      context: context,
      initialDate: _visitedAt,
      firstDate: DateTime(2018),
      lastDate: DateTime.now(),
    );
    if (selected == null || !mounted) {
      return;
    }
    setState(() {
      _visitedAt = replaceLocalDateKeepingTime(_visitedAt, selected);
      _idempotencyKey = null;
    });
  }

  Future<void> _pickTime() async {
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_visitedAt),
    );
    if (time == null || !mounted) {
      return;
    }
    setState(() {
      _visitedAt = DateTime(
        _visitedAt.year,
        _visitedAt.month,
        _visitedAt.day,
        time.hour,
        time.minute,
      );
      _idempotencyKey = null;
    });
  }

  Future<void> _save() async {
    if (_loading) {
      return;
    }
    final captureSale = _canCaptureSale;
    final amount = _normalizedAmount();
    final wantsSale = captureSale && amount.isNotEmpty && amount != '0' && amount != '0.0' && amount != '0.00';
    if (wantsSale && !_amountPattern.hasMatch(amount)) {
      setState(() => _error = AppStrings.amountInvalid);
      return;
    }
    if (wantsSale && _serviceId == null) {
      setState(() => _error = AppStrings.selectActiveService);
      return;
    }
    if (widget.createCustomer) {
      final nameError = CustomerFieldValidation.firstNameError(_firstName.text);
      final lastError = CustomerFieldValidation.lastNameError(_lastName.text);
      final phoneError = CustomerFieldValidation.phoneError(_phone.text.trim());
      if (nameError != null || lastError != null || phoneError != null) {
        setState(() => _error = nameError ?? lastError ?? phoneError);
        return;
      }
    }

    _loading = true;
    setState(() {
      _error = null;
    });
    try {
      _idempotencyKey ??= _newIdempotencyKey();
      if (widget.commitment != null) {
        await ref.read(returnCommitmentRepositoryProvider).arrive(
              id: widget.commitment!.id,
              visitedAt: _visitedAt,
              idempotencyKey: _idempotencyKey!,
              serviceId: wantsSale ? _serviceId : null,
              amount: wantsSale ? amount : null,
            );
      } else if (widget.visitIntentionId != null) {
        await ref.read(visitIntentionRepositoryProvider).arrive(
              id: widget.visitIntentionId!,
              visitedAt: _visitedAt,
              customerId: widget.createCustomer ? null : widget.customerId,
              firstName: widget.createCustomer ? _firstName.text.trim() : null,
              lastName: widget.createCustomer ? _lastName.text.trim() : null,
              phoneNumber: widget.createCustomer ? _phone.text.trim() : null,
              idempotencyKey: _idempotencyKey!,
              serviceId: wantsSale ? _serviceId : null,
              amount: wantsSale ? amount : null,
            );
      } else if (wantsSale) {
        await ref.read(visitRepositoryProvider).recordCompletedWithSale(
              customerId: widget.customerId!,
              visitedAt: _visitedAt,
              serviceId: _serviceId!,
              amount: amount,
              idempotencyKey: _idempotencyKey!,
            );
      } else {
        await ref.read(visitRepositoryProvider).record(
              customerId: widget.customerId!,
              visitedAt: _visitedAt,
              idempotencyKey: _idempotencyKey!,
            );
      }
      if (!mounted) {
        return;
      }
      context.pop(true);
    } catch (error) {
      setState(() {
        _error = friendlyError(error);
        _phoneExists = error is ApiException && error.code == 'CUSTOMER_PHONE_EXISTS';
      });
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Widget _serviceSelector() {
    if (_loadingServices) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_error != null && _services.isEmpty) {
      return ErrorView(message: _error!, onRetry: _loadServices);
    }
    if (_services.isEmpty) {
      final isOwner = ref.read(authControllerProvider).user?.role == 'OWNER';
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const EmptyStateView(
            title: AppStrings.noActiveServices,
            body: AppStrings.noActiveServicesBody,
          ),
          if (isOwner) ...[
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: () => context.push('/profile/services'),
              child: const Text(AppStrings.manageServices),
            ),
          ],
        ],
      );
    }
    return InputDecorator(
      decoration: const InputDecoration(labelText: AppStrings.serviceLabel),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: _serviceId,
          isExpanded: true,
          items: _services
              .map(
                (service) => DropdownMenuItem(
                  value: service.id,
                  child: Text(service.name),
                ),
              )
              .toList(),
          onChanged: _loading
              ? null
              : (value) => setState(() => _serviceId = value),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final captureSale = _canCaptureSale;
    final arriving = widget.commitment != null || widget.visitIntentionId != null;
    return Scaffold(
      appBar: AppBar(
        title: Text(arriving ? AppStrings.markArrived : AppStrings.recordVisit),
      ),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text(
            arriving ? AppStrings.arrivalHint : AppStrings.recordVisitHint,
            style: const TextStyle(height: 1.65),
          ),
          if (widget.createCustomer) ...[
            const SizedBox(height: 16),
            if (_mayShowDisclosure && (widget.disclosedDisplayName?.trim().isNotEmpty ?? false))
              Text('${AppStrings.disclosedNameHint}: ${widget.disclosedDisplayName}'),
            TextField(
              key: const Key('new-customer-first-name'),
              controller: _firstName,
              decoration: const InputDecoration(labelText: AppStrings.firstName),
              onChanged: (_) => _idempotencyKey = null,
            ),
            TextField(
              key: const Key('new-customer-last-name'),
              controller: _lastName,
              decoration: const InputDecoration(labelText: AppStrings.lastName),
              onChanged: (_) => _idempotencyKey = null,
            ),
            TextField(
              key: const Key('new-customer-phone'),
              controller: _phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: AppStrings.phoneNumber),
              onChanged: (_) => _idempotencyKey = null,
            ),
          ],
          if (widget.commitment != null) ...[
            const SizedBox(height: 16),
            Text(
              '${AppStrings.agreedAtLabel}: ${formatJalaliDateTime(widget.commitment!.expectedAt)}',
            ),
          ],
          const SizedBox(height: 24),
          ListTile(
            key: const Key('visit-date-tile'),
            title: const Text(AppStrings.visitDate),
            subtitle: Text(formatJalaliPrettyDate(_visitedAt)),
            trailing: const Icon(Icons.event),
            onTap: _pickDate,
          ),
          ListTile(
            key: const Key('visit-time-tile'),
            title: const Text(AppStrings.visitTime),
            subtitle: Text(
              toPersianDigits(
                '${_visitedAt.hour.toString().padLeft(2, '0')}:${_visitedAt.minute.toString().padLeft(2, '0')}',
              ),
            ),
            trailing: const Icon(Icons.schedule),
            onTap: _pickTime,
          ),
          if (captureSale) ...[
            const SizedBox(height: 8),
            _serviceSelector(),
            if (_services.isNotEmpty) ...[
              const SizedBox(height: 16),
              TextField(
                controller: _amount,
                enabled: !_loading,
                keyboardType: TextInputType.number,
                textDirection: TextDirection.ltr,
                decoration: const InputDecoration(
                  labelText: AppStrings.amountReceived,
                ),
              ),
              const SizedBox(height: 8),
              const Text(AppStrings.complimentaryHint),
            ],
          ],
          if (_error != null &&
              !(captureSale && _services.isEmpty && !_loadingServices)) ...[
            const SizedBox(height: 12),
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
            if (_phoneExists && widget.visitIntentionId != null)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  onPressed: () => context.push(
                    '/visit-intentions/${widget.visitIntentionId}/choose-customer?q=${Uri.encodeQueryComponent(_phone.text.trim())}',
                  ),
                  child: const Text(AppStrings.chooseCustomerForVisit),
                ),
              ),
          ],
          const SizedBox(height: 24),
            AppButton(
              key: const Key('save-visit'),
              label: arriving
                  ? AppStrings.markArrived
                  : AppStrings.saveCompletedVisit,
              onPressed: _loading ? null : _save,
              loading: _loading,
            ),
        ],
      ),
    );
  }
}

class _VipCountSheet extends StatelessWidget {
  const _VipCountSheet();

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(AppStrings.vipChooseCount),
            const SizedBox(height: 12),
            for (final count in [30, 50, 100])
              ListTile(
                title: Text('$count'),
                onTap: () => Navigator.of(context).pop(count),
              ),
          ],
        ),
      ),
    );
  }
}

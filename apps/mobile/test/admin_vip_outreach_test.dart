import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:salon_mobile/core/errors/api_exception.dart';
import 'package:salon_mobile/core/networking/api_client.dart';
import 'package:salon_mobile/core/networking/repositories.dart';
import 'package:salon_mobile/core/state/providers.dart';
import 'package:salon_mobile/core/storage/session_store.dart';
import 'package:salon_mobile/features/admin/admin_vip_outreach_screen.dart';
import 'package:salon_mobile/features/vip/vip_progress_card.dart';
import 'package:salon_mobile/shared/labels.dart';
import 'package:salon_mobile/shared/models/models.dart';

ApiClient _client() {
  return ApiClient(
    baseUrl: 'http://example.test',
    sessionStore: MemorySessionStore(),
  );
}

AdminVipOutreachFolder _folder({
  required String salonId,
  required String name,
  int requests = 1,
  int pending = 0,
  int sent = 0,
  int failed = 0,
}) {
  return AdminVipOutreachFolder(
    salonId: salonId,
    salonName: name,
    requestCount: requests,
    recipientCount: pending + sent + failed,
    pendingMessageCount: pending,
    sentMessageCount: sent,
    failedMessageCount: failed,
  );
}

AdminVipOutreachRequest _request({
  required String id,
  required String salonId,
  String listName = 'VIP-01-01',
  String? regionCode = '01',
  String? regionName = 'مرکز؛ حسن‌آباد، بازار و انقلاب',
  int sent = 0,
  int pending = 30,
  int requestedCount = 30,
  String status = 'SUBMITTED',
  VipRequestProgress? progress,
}) {
  return AdminVipOutreachRequest(
    id: id,
    salonId: salonId,
    salonName: 'Salon A',
    listId: 'list-$id',
    listName: listName,
    regionCode: regionCode,
    regionName: regionName,
    requestedCount: requestedCount,
    geographicRange: regionName ?? 'ونک',
    status: status,
    recipientCount: pending + sent,
    notYetQueuedCount: pending,
    queuedCount: 0,
    inPipelineCount: 0,
    sentCount: sent,
    failedCount: 0,
    sampleWorkCount: 1,
    canDispatchManual: status == 'SUBMITTED' || status == 'BALE_NOT_IMPLEMENTED',
    displayTitle: regionName == null
        ? 'Salon A — درخواست VIP شماره 1 — ${pending + sent} مخاطب'
        : 'Salon A — $regionName — ${pending + sent} مخاطب',
    progress: progress,
  );
}

VipRequestProgress _progress({
  required String headline,
  required String explanation,
  String nextActor = 'PLATFORM_ADMIN',
  String nextActorLabel = 'اقدام بعدی با پلتفرم است',
  List<VipProgressCountLine> countLines = const [],
  String? activeStopNote,
}) {
  return VipRequestProgress(
    headline: headline,
    explanation: explanation,
    nextActor: nextActor,
    nextActorLabel: nextActorLabel,
    reservationStillValid: false,
    countLines: countLines,
    activeStopNote: activeStopNote,
  );
}

AdminVipOutreachSalonPage _salonPage(AdminVipOutreachRequest request) {
  return AdminVipOutreachSalonPage(
    salonId: request.salonId,
    salonName: request.salonName,
    page: ItemPage(items: [request], hasMore: false),
  );
}

class _AdminIntentionRetry extends VisitIntentionRepository {
  _AdminIntentionRetry() : super(_client());

  final List<String> keys = [];
  String? lastName;
  String? lastPhone;

  @override
  Future<VisitIntention> createAdminVip({
    required String vipRequestId,
    required String recipientId,
    required Map<String, dynamic> time,
    required String idempotencyKey,
    required String disclosedDisplayName,
    required String disclosedPhone,
    required bool prospectAuthorizedSharingWithSalon,
  }) async {
    keys.add(idempotencyKey);
    lastName = disclosedDisplayName;
    lastPhone = disclosedPhone;
    if (keys.length == 1) throw const NetworkException();
    if (keys.toSet().length != 1) {
      throw const ApiException(
        statusCode: 409,
        code: 'CONFLICT',
        message: 'An open visit intention already exists for this VIP recipient',
      );
    }
    return VisitIntention(
      id: 'saved-vip',
      subject: 'VIP_PROSPECT',
      reportedBy: 'PLATFORM_ADMIN',
      reportChannel: 'REPORTED_DURING_MANUAL_HANDLING',
      reportedAt: DateTime.utc(2026, 10, 1),
      timePrecision: 'UNKNOWN',
      timeKnown: false,
      operationallyOpen: true,
      updatedAt: DateTime.utc(2026, 10, 1),
    );
  }
}

class _FakeVipRepository extends VipRepository {
  _FakeVipRepository({
    this.folders = const [],
    this.requestsBySalon = const {},
    this.recipientsByRequest = const {},
    this.foldersError,
    this.queryResponses = const {},
    this.salonScript,
    this.requestScript,
  }) : super(_client());

  final List<AdminVipOutreachFolder> folders;
  final Map<String, List<AdminVipOutreachRequest>> requestsBySalon;
  final Map<String, List<AdminVipOutreachRecipient>> recipientsByRequest;
  final Object? foldersError;
  final Map<String, Future<ItemPage<AdminVipOutreachFolder>>> queryResponses;
  final List<Future<AdminVipOutreachSalonPage>>? salonScript;
  final List<Future<AdminVipOutreachRequestPage>>? requestScript;
  final List<String> replacements = [];

  @override
  Future<void> replaceVipRecipient(String requestId, String recipientId) async {
    replacements.add('$requestId/$recipientId');
    recipientsByRequest[requestId] = [const AdminVipOutreachRecipient(id: 'replacement', sortOrder: 101, phoneNumber: '09121111114', executionState: 'QUEUED', messageRequestId: 'replacement-message')];
  }

  final List<String> folderQueries = [];
  final List<String> salonLoads = [];
  int _salonScriptIndex = 0;
  int _requestScriptIndex = 0;

  @override
  Future<AdminVipInventoryPage> adminLists({
    String? cursor,
    String? catalogMembership,
  }) async {
    return const AdminVipInventoryPage(
      items: [],
      hasMore: false,
      listCount: 0,
      contactRowCount: 0,
      recordedContactCount: 0,
    );
  }

  @override
  Future<ItemPage<AdminSalonSummary>> adminSalons({String? cursor, String? q}) async {
    return const ItemPage(items: [], hasMore: false);
  }

  @override
  Future<ItemPage<AdminVipOutreachFolder>> adminOutreachSalons({
    String? cursor,
    String? query,
  }) async {
    folderQueries.add(query ?? '');
    final q = query?.trim() ?? '';
    final controlled = queryResponses[q];
    if (controlled != null) {
      return controlled;
    }
    if (foldersError != null) {
      throw foldersError!;
    }
    return ItemPage(
      items: q.isEmpty
          ? folders
          : folders.where((row) => row.salonName.contains(q)).toList(),
      hasMore: false,
    );
  }

  @override
  Future<AdminVipOutreachSalonPage> adminOutreachSalon(
    String salonId, {
    String? cursor,
  }) async {
    salonLoads.add(salonId);
    final script = salonScript;
    if (script != null) {
      return script[_salonScriptIndex++];
    }
    return AdminVipOutreachSalonPage(
      salonId: salonId,
      salonName: folders
          .firstWhere(
            (row) => row.salonId == salonId,
            orElse: () => _folder(salonId: salonId, name: 'Salon'),
          )
          .salonName,
      page: ItemPage(items: requestsBySalon[salonId] ?? const [], hasMore: false),
    );
  }

  @override
  Future<AdminVipOutreachRequestPage> adminOutreachRequest(
    String requestId, {
    String? cursor,
  }) async {
    final script = requestScript;
    if (script != null) {
      return script[_requestScriptIndex++];
    }
    final request = requestsBySalon.values
        .expand((rows) => rows)
        .firstWhere((row) => row.id == requestId);
    return AdminVipOutreachRequestPage(
      request: request,
      page: ItemPage(
        items: recipientsByRequest[requestId] ?? const [],
        hasMore: false,
      ),
    );
  }
}

Future<void> _pumpAdmin(WidgetTester tester, _FakeVipRepository repo) async {
  tester.view.physicalSize = const Size(800, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [vipRepositoryProvider.overrideWithValue(repo)],
      child: const MaterialApp(home: AdminVipOutreachFoldersScreen()),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('shows one folder per salon with factual counts', (tester) async {
    final repo = _FakeVipRepository(
      folders: [
        _folder(salonId: 's1', name: 'Salon A', requests: 3, pending: 60, sent: 30),
        _folder(salonId: 's2', name: 'Salon B', requests: 1, pending: 10, failed: 5),
      ],
    );
    await _pumpAdmin(tester, repo);
    expect(find.text(AppStrings.adminVipMessagingTitle), findsWidgets);
    expect(find.text('Salon A'), findsOneWidget);
    expect(find.text('Salon B'), findsOneWidget);
    expect(find.textContaining('${AppStrings.vipOutreachRequests} 3'), findsOneWidget);
    expect(find.text(AppStrings.sentOfTotal(30, 90)), findsOneWidget);
    expect(find.textContaining('${AppStrings.vipOutreachFailed} 5'), findsOneWidget);
  });

  testWidgets('empty folders are not treated as an API error', (tester) async {
    await _pumpAdmin(tester, _FakeVipRepository());
    expect(find.text(AppStrings.vipOutreachEmptyTitle), findsWidgets);
  });

  testWidgets('folder load errors stay errors', (tester) async {
    await _pumpAdmin(
      tester,
      _FakeVipRepository(
        foldersError: const ApiException(
          statusCode: 500,
          code: 'INTERNAL',
          message: 'down',
        ),
      ),
    );
    expect(find.text(AppStrings.vipOutreachEmptyTitle), findsNothing);
    expect(find.text(AppStrings.retry), findsOneWidget);
  });

  testWidgets('VIP search shows a filtered empty state', (tester) async {
    await _pumpAdmin(
      tester,
      _FakeVipRepository(folders: [_folder(salonId: 's1', name: 'Salon A')]),
    );
    await tester.enterText(find.byType(TextField), 'وجود ندارد');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.vipOutreachFilteredEmptyTitle), findsOneWidget);
    expect(find.text(AppStrings.vipOutreachEmptyTitle), findsNothing);
  });

  testWidgets('a stale VIP search cannot overwrite a newer query', (tester) async {
    final oldResponse = Completer<ItemPage<AdminVipOutreachFolder>>();
    final newResponse = Completer<ItemPage<AdminVipOutreachFolder>>();
    final repo = _FakeVipRepository(
      folders: [_folder(salonId: 'initial', name: 'نتیجه اولیه')],
      queryResponses: {'قدیمی': oldResponse.future, 'جدید': newResponse.future},
    );
    await _pumpAdmin(tester, repo);
    await tester.enterText(find.byType(TextField), 'قدیمی');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'جدید');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    newResponse.complete(ItemPage(
      items: [_folder(salonId: 'new', name: 'نتیجه جدید')], hasMore: false,
    ));
    await tester.pumpAndSettle();
    oldResponse.complete(ItemPage(
      items: [_folder(salonId: 'old', name: 'نتیجه قدیمی')], hasMore: false,
    ));
    await tester.pumpAndSettle();
    expect(find.text('نتیجه جدید'), findsOneWidget);
    expect(find.text('نتیجه قدیمی'), findsNothing);
  });

  testWidgets('opening a salon folder shows only that salon’s requests', (tester) async {
    final repo = _FakeVipRepository(
      folders: [_folder(salonId: 's1', name: 'Salon A', requests: 2)],
      requestsBySalon: {
        's1': [
          _request(id: 'r1', salonId: 's1', listName: 'VIP-01-01'),
          _request(id: 'r2', salonId: 's1', listName: 'VIP-02-01', regionCode: '02', regionName: 'شمال'),
        ],
        's2': [_request(id: 'r3', salonId: 's2', listName: 'VIP-03-01')],
      },
    );
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => const AdminVipOutreachSalonScreen(salonId: 's1'),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [vipRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    expect(repo.salonLoads, ['s1']);
    expect(find.textContaining('مرکز؛ حسن‌آباد، بازار و انقلاب'), findsOneWidget);
    expect(find.textContaining('شمال'), findsOneWidget);
    expect(find.textContaining('نام لیست: VIP-01-01'), findsOneWidget);
    expect(find.textContaining('نام لیست: VIP-02-01'), findsOneWidget);
    expect(find.textContaining('VIP-03-01'), findsNothing);
    expect(find.textContaining(AppStrings.vipNeedsReview), findsWidgets);
  });

  testWidgets('replacement action reloads the same request after a failed recipient', (tester) async {
    final repo = _FakeVipRepository(
      requestsBySalon: {'s1': [_request(id: 'r1', salonId: 's1', pending: 0, status: 'MANUAL_QUEUED')]},
      recipientsByRequest: {'r1': [const AdminVipOutreachRecipient(id: 'failed', sortOrder: 1, phoneNumber: '09121111113', executionState: 'FAILED', messageRequestId: 'failed-message')]},
    );
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(ProviderScope(overrides: [vipRepositoryProvider.overrideWithValue(repo)], child: const MaterialApp(home: AdminVipOutreachRequestScreen(requestId: 'r1'))));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('جایگزینی مخاطب'));
    await tester.tap(find.text('جایگزینی مخاطب'));
    await tester.pumpAndSettle();
    expect(repo.replacements, ['r1/failed']);
    expect(find.text('09121111114'), findsOneWidget);
    expect(find.text('09121111113'), findsNothing);
    expect(find.text('جایگزینی مخاطب'), findsNothing);
  });

  testWidgets('request recipients show execution state and hide empty as queued', (tester) async {
    final repo = _FakeVipRepository(
      requestsBySalon: {
        's1': [_request(id: 'r1', salonId: 's1', pending: 0, sent: 1, status: 'MANUAL_QUEUED')],
      },
      recipientsByRequest: {
        'r1': [
          const AdminVipOutreachRecipient(
            id: 'c1',
            sortOrder: 0,
            displayName: 'مینا',
            phoneNumber: '09121111111',
            executionState: 'SENT',
            deliveryMode: 'MANUAL',
            messageRequestId: 'm1',
          ),
          const AdminVipOutreachRecipient(
            id: 'c2',
            sortOrder: 1,
            phoneNumber: '09121111112',
            executionState: 'NOT_YET_QUEUED',
          ),
          const AdminVipOutreachRecipient(
            id: 'c3',
            sortOrder: 2,
            displayName: 'سارا',
            phoneNumber: '09121111113',
            executionState: 'QUEUED',
            messageRequestId: 'm2',
            canMarkManualSent: true,
            canCancel: true,
          ),
        ],
      },
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [vipRepositoryProvider.overrideWithValue(repo)],
        child: const MaterialApp(
          home: AdminVipOutreachRequestScreen(requestId: 'r1'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('مینا'), findsOneWidget);
    expect(find.text('09121111111'), findsOneWidget);
    expect(find.text(AppStrings.vipManuallyMarkedSent), findsOneWidget);
    expect(find.text(AppStrings.outreachStatusSent), findsNothing);
    expect(find.text(AppStrings.vipOutreachNotQueued), findsOneWidget);
    expect(find.text(AppStrings.vipUnnamedContact), findsOneWidget);
    expect(find.text(AppStrings.adminMarkRecipientSent), findsOneWidget);
    expect(find.text(AppStrings.adminRemoveFromQueue), findsOneWidget);
  });

  testWidgets('unqueued VIP recipients expose the request-level prerequisite', (tester) async {
    final repo = _FakeVipRepository(
      requestsBySalon: {
        's1': [_request(id: 'r1', salonId: 's1')],
      },
      recipientsByRequest: {
        'r1': const [
          AdminVipOutreachRecipient(
            id: 'c1', sortOrder: 0, phoneNumber: '09121111111',
            executionState: 'NOT_YET_QUEUED',
          ),
        ],
      },
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [vipRepositoryProvider.overrideWithValue(repo)],
        child: const MaterialApp(
          home: AdminVipOutreachRequestScreen(requestId: 'r1'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.vipOutreachDispatchPrerequisite), findsNWidgets(2));
    expect(find.text(AppStrings.vipOutreachDispatchAllManual), findsOneWidget);
    expect(find.text(AppStrings.adminMarkRecipientSent), findsNothing);
  });

  testWidgets('admin VIP intention retry keeps the idempotency key for the same time', (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    final repo = _FakeVipRepository(
      requestsBySalon: {
        's1': [_request(id: 'r1', salonId: 's1', pending: 0, sent: 0, status: 'MANUAL_QUEUED')],
      },
      recipientsByRequest: {
        'r1': const [
          AdminVipOutreachRecipient(
            id: 'recipient-1',
            sortOrder: 0,
            displayName: 'مینا',
            phoneNumber: '09121111111',
            executionState: 'QUEUED',
          ),
        ],
      },
    );
    final intentions = _AdminIntentionRetry();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          vipRepositoryProvider.overrideWithValue(repo),
          visitIntentionRepositoryProvider.overrideWithValue(intentions),
        ],
        child: const MaterialApp(home: AdminVipOutreachRequestScreen(requestId: 'r1')),
      ),
    );
    await tester.pumpAndSettle();
    await _submitAdminDisclosure(tester);
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.networkError), findsOneWidget);
    expect(intentions.lastName, 'نگار');
    expect(intentions.lastPhone, '09120000000');
    expect(intentions.lastName, isNot('مینا'));
    expect(intentions.lastPhone, isNot('09121111111'));
    await _submitAdminDisclosure(tester);
    await tester.pumpAndSettle();
    expect(intentions.keys, hasLength(2));
    expect(intentions.keys.first, intentions.keys.last);
    expect(find.text('An open visit intention already exists for this VIP recipient'), findsNothing);
  });

  testWidgets('admin disclosure requires an explicit sharing confirmation', (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    final intentions = _AdminIntentionRetry();
    await tester.pumpWidget(const MaterialApp(home: AdminVipIntentionDialog()));
    await tester.pumpAndSettle();
    expect(find.text('مینا'), findsNothing);
    expect(find.text('09121111111'), findsNothing);
    await tester.enterText(find.byKey(const Key('admin-disclosed-name')), 'نگار');
    await tester.enterText(find.byKey(const Key('admin-disclosed-phone')), '09120000000');
    await tester.tap(find.widgetWithText(FilledButton, AppStrings.recordVisitIntention));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.adminShareConfirm), findsOneWidget);
    expect(find.text(AppStrings.adminShareConfirmHint), findsWidgets);
    expect(intentions.keys, isEmpty);
  });

  testWidgets('a lifted global skip does not claim the stop is still active', (tester) async {
    final repo = _FakeVipRepository(
      requestsBySalon: {
        's1': [_request(id: 'r1', salonId: 's1', status: 'MANUAL_QUEUED')],
      },
      recipientsByRequest: {
        'r1': const [
          AdminVipOutreachRecipient(
            id: 'lifted',
            sortOrder: 0,
            displayName: 'مینا',
            phoneNumber: '09121111111',
            executionState: 'GLOBALLY_STOPPED',
          ),
          AdminVipOutreachRecipient(
            id: 'active',
            sortOrder: 1,
            displayName: 'سارا',
            phoneNumber: '09121111112',
            executionState: 'GLOBALLY_STOPPED',
            globalMessageStopActive: true,
          ),
        ],
      },
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [vipRepositoryProvider.overrideWithValue(repo)],
        child: const MaterialApp(home: AdminVipOutreachRequestScreen(requestId: 'r1')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.vipGloballyStopped), findsNWidgets(2));
    expect(find.text(AppStrings.adminStopActive), findsOneWidget);
    expect(find.text(AppStrings.adminStopMessages), findsNothing);
  });

  testWidgets('manual folder progress stays per recipient and is not labeled sent', (
    tester,
  ) async {
    final request = _request(
      id: 'r1',
      salonId: 's1',
      status: 'MANUAL_QUEUED',
      progress: _progress(
        headline: 'رسیدگی دستی شروع شده',
        explanation: 'کل درخواست ارسال‌شده نیست',
        countLines: const [
          VipProgressCountLine(key: 'inHandling', label: 'در صف یا در حال رسیدگی', count: 2),
          VipProgressCountLine(
            key: 'manuallyMarkedSent',
            label: 'علامت‌خورده به‌عنوان ارسال دستی',
            count: 1,
          ),
        ],
      ),
    );
    final repo = _FakeVipRepository(
      folders: [_folder(salonId: 's1', name: 'Salon A')],
      requestsBySalon: {'s1': [request]},
    );
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [vipRepositoryProvider.overrideWithValue(repo)],
        child: const MaterialApp(home: AdminVipOutreachSalonScreen(salonId: 's1')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('رسیدگی دستی شروع شده'), findsOneWidget);
    expect(find.text('در صف یا در حال رسیدگی: ۲'), findsOneWidget);
    expect(find.text('علامت‌خورده به‌عنوان ارسال دستی: ۱'), findsOneWidget);
    expect(find.text(AppStrings.vipSendManual), findsNothing);
    expect(find.textContaining('0912'), findsNothing);
    expect(
      tester.widget<Directionality>(find.descendant(
        of: find.byType(VipProgressCard),
        matching: find.byType(Directionality),
      )).textDirection,
      TextDirection.rtl,
    );
  });

  testWidgets('a stale salon folder cannot replace the newer progress', (tester) async {
    final stale = Completer<AdminVipOutreachSalonPage>();
    final fresh = Completer<AdminVipOutreachSalonPage>();
    final first = _request(
      id: 'r1',
      salonId: 's1',
      progress: _progress(headline: 'اول', explanation: 'شروع'),
    );
    final repo = _FakeVipRepository(
      salonScript: [
        Future.value(_salonPage(first)),
        stale.future,
        fresh.future,
      ],
    );
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [vipRepositoryProvider.overrideWithValue(repo)],
        child: const MaterialApp(home: AdminVipOutreachSalonScreen(salonId: 's1')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('اول'), findsOneWidget);
    final indicator = tester.widget<RefreshIndicator>(find.byType(RefreshIndicator));
    final older = indicator.onRefresh();
    final newer = indicator.onRefresh();
    fresh.complete(_salonPage(_request(
      id: 'r1',
      salonId: 's1',
      progress: _progress(headline: 'تازه', explanation: 'جدید'),
    )));
    await newer;
    await tester.pumpAndSettle();
    stale.complete(_salonPage(_request(
      id: 'r1',
      salonId: 's1',
      progress: _progress(headline: 'کهنه', explanation: 'قدیمی'),
    )));
    await older;
    await tester.pumpAndSettle();
    expect(find.text('تازه'), findsOneWidget);
    expect(find.text('کهنه'), findsNothing);
  });

  testWidgets('a stale request detail cannot replace the newer progress', (tester) async {
    final stale = Completer<AdminVipOutreachRequestPage>();
    final fresh = Completer<AdminVipOutreachRequestPage>();
    AdminVipOutreachRequestPage page(String headline) {
      final request = _request(
        id: 'r1',
        salonId: 's1',
        progress: _progress(headline: headline, explanation: headline),
      );
      return AdminVipOutreachRequestPage(
        request: request,
        page: const ItemPage(items: [], hasMore: false),
      );
    }
    final repo = _FakeVipRepository(
      requestScript: [Future.value(page('اول')), stale.future, fresh.future],
    );
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [vipRepositoryProvider.overrideWithValue(repo)],
        child: const MaterialApp(home: AdminVipOutreachRequestScreen(requestId: 'r1')),
      ),
    );
    await tester.pumpAndSettle();
    final indicator = tester.widget<RefreshIndicator>(find.byType(RefreshIndicator));
    final older = indicator.onRefresh();
    final newer = indicator.onRefresh();
    fresh.complete(page('تازه'));
    await newer;
    await tester.pumpAndSettle();
    stale.complete(page('کهنه'));
    await older;
    await tester.pumpAndSettle();
    expect(find.text('تازه'), findsWidgets);
    expect(find.text('کهنه'), findsNothing);
  });

  testWidgets('request detail shows Bale as unavailable and offers manual handling', (
    tester,
  ) async {
    final repo = _FakeVipRepository(
      requestsBySalon: {
        's1': [
          _request(
            id: 'r1',
            salonId: 's1',
            status: 'BALE_NOT_IMPLEMENTED',
            progress: _progress(
              headline: 'ارسال با بله در دسترس نیست',
              explanation: 'رسیدگی دستی همچنان ممکن است.',
            ),
          ),
        ],
      },
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [vipRepositoryProvider.overrideWithValue(repo)],
        child: const MaterialApp(home: AdminVipOutreachRequestScreen(requestId: 'r1')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('ارسال با بله در دسترس نیست'), findsOneWidget);
    expect(find.text('رسیدگی دستی همچنان ممکن است.'), findsOneWidget);
    expect(find.text(AppStrings.vipOutreachDispatchAllManual), findsOneWidget);
    expect(find.text(AppStrings.vipOutreachDispatchPrerequisite), findsNothing);
  });

  testWidgets(
    'admin request detail keeps 2 recorded and 98 pending without the handling paragraph',
    (tester) async {
      const explanation =
          'رسیدگی دستی شروع شده است. کل درخواست ارسال‌شده نیست. هر گیرنده جداگانه هنوز در صف نیست، در صف یا در حال رسیدگی است، علامت ارسال دستی دارد، ناموفق است، لغو شده، یا برای همین درخواست رد شده است. علامت ارسال دستی تحویل پیام را ثابت نمی‌کند.';
      final repo = _FakeVipRepository(
        requestsBySalon: {
          's1': [
            _request(
              id: 'r1',
              salonId: 's1',
              status: 'MANUAL_QUEUED',
              sent: 2,
              pending: 98,
              requestedCount: 100,
              progress: _progress(
                headline: 'رسیدگی دستی شروع شده',
                explanation: explanation,
                countLines: const [
                  VipProgressCountLine(
                    key: 'manuallyMarkedSent',
                    label: 'علامت‌خورده به‌عنوان ارسال دستی',
                    count: 2,
                  ),
                  VipProgressCountLine(
                    key: 'notYetQueued',
                    label: 'هنوز به صف پیام نرسیده',
                    count: 98,
                  ),
                ],
              ),
            ),
          ],
        },
      );
      tester.view.physicalSize = const Size(800, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [vipRepositoryProvider.overrideWithValue(repo)],
          child: const MaterialApp(
            home: AdminVipOutreachRequestScreen(requestId: 'r1'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('رسیدگی دستی شروع شده'), findsOneWidget);
      expect(find.text('اقدام بعدی با پلتفرم است'), findsOneWidget);
      expect(find.text('علامت‌خورده به‌عنوان ارسال دستی: ۲'), findsOneWidget);
      expect(find.text('هنوز به صف پیام نرسیده: ۹۸'), findsOneWidget);
      expect(find.text(explanation), findsNothing);
      expect(find.textContaining('کل درخواست ارسال‌شده نیست'), findsNothing);
      expect(
        find.textContaining('علامت ارسال دستی تحویل پیام را ثابت نمی‌کند'),
        findsNothing,
      );
    },
  );
}

Future<void> _submitAdminDisclosure(WidgetTester tester) async {
  await tester.tap(find.text(AppStrings.recordVisitIntention));
  await tester.pumpAndSettle();
  await tester.tap(find.text(AppStrings.timeUnknown));
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(const Key('admin-disclosed-name')), 'نگار');
  await tester.enterText(find.byKey(const Key('admin-disclosed-phone')), '09120000000');
  await tester.tap(find.byKey(const Key('admin-share-confirm')));
  await tester.pumpAndSettle();
  await tester.tap(find.widgetWithText(FilledButton, AppStrings.recordVisitIntention));
  await tester.pumpAndSettle();
}

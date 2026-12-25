import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/admin/admin_activation_receipts_screen.dart';
import '../../features/admin/admin_message_queue_screen.dart';
import '../../features/admin/admin_message_stops_screen.dart';
import '../../features/admin/admin_support_screen.dart';
import '../../features/profile/support_conversation_screen.dart';
import '../../features/admin/admin_vip_screen.dart';
import '../../features/admin/admin_vip_outreach_screen.dart';
import '../../features/admin/admin_vip_salon_access_screen.dart';
import '../../features/admin/admin_vip_salon_profile_screen.dart';
import '../../features/activation/payment_screen.dart';
import '../../features/agreement/agreement_screen.dart';
import '../../features/auth/auth_screens.dart';
import '../../features/auth/password_recovery_screen.dart';
import '../../features/customers/customer_edit_loader.dart';
import '../../features/customers/customer_import_screen.dart';
import '../../features/customers/customer_screens.dart';
import '../../features/dashboard/dashboard_screen.dart';
import '../../features/followups/follow_ups_screen.dart';
import '../../features/followups/follow_ups_tab.dart';
import '../../features/guide/feature_guide_screen.dart';
import '../../features/opportunities/opportunities_screen.dart';
import '../../features/recovery/open_agreed_returns_screen.dart';
import '../../features/profile/profile_screen.dart';
import '../../features/services/service_screens.dart';
import '../../features/shell/app_shell.dart';
import '../../features/visits/visits_screen.dart';
import '../../shared/models/models.dart';
import '../state/providers.dart';
import 'salon_access.dart';

export 'salon_access.dart';

/// Lets admin list screens reload when a pushed detail route is popped or replaced.
final RouteObserver<ModalRoute<void>> adminRouteObserver = RouteObserver<ModalRoute<void>>();

class _AuthRefresh extends ChangeNotifier {
  void ping() => notifyListeners();
}

final _authRefreshProvider = Provider<_AuthRefresh>((ref) {
  final refresh = _AuthRefresh();
  ref.listen<AuthState>(authControllerProvider, (_, _) => refresh.ping());
  ref.onDispose(refresh.dispose);
  return refresh;
});

final routerProvider = Provider<GoRouter>((ref) {
  final refresh = ref.watch(_authRefreshProvider);
  return GoRouter(
    initialLocation: '/splash',
    refreshListenable: refresh,
    observers: [adminRouteObserver],
    redirect: (context, state) {
      final auth = ref.read(authControllerProvider);
      final loggingIn =
          state.matchedLocation == '/login' ||
          state.matchedLocation == '/register' ||
          state.matchedLocation == '/forgot-password';
      final splashing = state.matchedLocation == '/splash';
      final isPlatformAdmin = auth.user?.isPlatformAdmin == true;
      final onAdmin = state.matchedLocation.startsWith('/admin');
      if (auth.status == AuthStatus.unknown) {
        return splashing ? null : '/splash';
      }
      if (auth.status == AuthStatus.signedOut) {
        return loggingIn ? null : '/login';
      }
      if (isPlatformAdmin) {
        if (loggingIn || splashing || !onAdmin) {
          return '/admin/messages';
        }
        return null;
      }
      if (onAdmin) {
        return '/';
      }
      final accessRedirect = signedInSalonRedirect(
        accessState: auth.user?.accessState ?? 'PRODUCT',
        sessionScope: auth.user?.sessionScope ?? 'product',
        location: state.matchedLocation,
      );
      if (accessRedirect != null) {
        return accessRedirect;
      }
      if (loggingIn || splashing) {
        return '/';
      }
      return null;
    },
    routes: [
      GoRoute(
        path: '/splash',
        builder: (context, state) => const SplashScreen(),
      ),
      GoRoute(path: '/login', builder: (context, state) => const LoginScreen()),
      GoRoute(
        path: '/forgot-password',
        builder: (context, state) => const PasswordRecoveryScreen(),
      ),
      GoRoute(
        path: '/admin/messages',
        builder: (context, state) => const AdminMessageQueueScreen(),
      ),
      GoRoute(
        path: '/admin/message-stops',
        builder: (context, state) => const AdminMessageStopsScreen(),
      ),
      GoRoute(
        path: '/admin/messages/salons/:salonId',
        builder: (context, state) => AdminNormalSalonFolderScreen(
          salonId: state.pathParameters['salonId']!,
        ),
      ),
      GoRoute(
        path: '/admin/vip/outreach',
        builder: (context, state) => const AdminVipOutreachFoldersScreen(),
      ),
      GoRoute(
        path: '/admin/vip/salons/:salonId',
        builder: (context, state) => AdminVipSalonProfileScreen(
          salonId: state.pathParameters['salonId']!,
        ),
      ),
      GoRoute(
        path: '/admin/vip/salons',
        builder: (context, state) => const AdminVipSalonAccessScreen(),
      ),
      GoRoute(
        path: '/admin/vip',
        builder: (context, state) => const AdminVipScreen(),
      ),
      GoRoute(
        path: '/admin/activation-receipts',
        builder: (context, state) => const AdminActivationReceiptsScreen(),
      ),
      GoRoute(
        path: '/admin/activation-receipts/:id',
        builder: (context, state) => AdminActivationReceiptScreen(
          receiptId: state.pathParameters['id']!,
        ),
      ),
      GoRoute(
        path: '/admin/support',
        builder: (context, state) => const AdminSupportListScreen(),
      ),
      GoRoute(
        path: '/admin/support/:id',
        builder: (context, state) => AdminSupportThreadScreen(
          conversationId: state.pathParameters['id']!,
        ),
      ),
      GoRoute(
        path: '/admin/vip/outreach/request/:requestId',
        builder: (context, state) => AdminVipOutreachRequestScreen(
          requestId: state.pathParameters['requestId']!,
        ),
      ),
      GoRoute(
        path: '/admin/vip/outreach/:salonId',
        builder: (context, state) => AdminVipOutreachSalonScreen(
          salonId: state.pathParameters['salonId']!,
        ),
      ),
      GoRoute(
        path: '/admin/vip/:id',
        builder: (context, state) => AdminVipListDetailScreen(
          listId: state.pathParameters['id']!,
        ),
      ),
      GoRoute(
        path: '/register',
        builder: (context, state) => const RegisterScreen(),
      ),
      GoRoute(
        path: '/agreement',
        builder: (context, state) => const AgreementScreen(),
      ),
      GoRoute(path: '/vip/purchase', builder: (context, state) => const PaymentScreen()),
      GoRoute(path: '/vip/purchase/agreement', builder: (context, state) => const AgreementScreen()),
      GoRoute(
        path: '/payment',
        builder: (context, state) => const PaymentScreen(),
      ),
      GoRoute(
        path: '/guide/vip',
        builder: (context, state) =>
            const FeatureGuideScreen(topic: GuideTopic.vip),
      ),
      GoRoute(
        path: '/guide/ordinary',
        builder: (context, state) =>
            const FeatureGuideScreen(topic: GuideTopic.ordinary),
      ),
      GoRoute(
        path: '/guide/vip-followups',
        builder: (context, state) =>
            const FeatureGuideScreen(topic: GuideTopic.vipFollowups),
      ),
      ShellRoute(
        builder: (context, state, child) => AppShell(child: child),
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) => const DashboardScreen(),
          ),
          GoRoute(
            path: '/customers',
            builder: (context, state) => const CustomersScreen(),
          ),
          GoRoute(
            path: '/visits',
            builder: (context, state) => const VisitsScreen(),
          ),
          GoRoute(
            path: '/opportunities',
            builder: (context, state) => const OpportunitiesScreen(),
          ),
          GoRoute(
            path: '/profile',
            builder: (context, state) => const ProfileScreen(),
          ),
          GoRoute(
            path: '/open-returns',
            builder: (context, state) => const OpenAgreedReturnsScreen(),
          ),
          GoRoute(
            path: FollowUpsTab.path,
            builder: (context, state) => FollowUpsScreen(
              initialTab: FollowUpsTab.parse(
                state.uri.queryParameters[FollowUpsTab.queryName],
              ),
            ),
          ),
          GoRoute(
            path: '/profile/support',
            builder: (context, state) => const SupportConversationScreen(),
          ),
          GoRoute(
            path: '/profile/services',
            builder: (context, state) => const ServiceManagementScreen(),
          ),
          GoRoute(
            path: '/profile/services/new',
            builder: (context, state) => const ServiceFormScreen(),
          ),
          GoRoute(
            path: '/profile/services/:id/edit',
            builder: (context, state) {
              final extra = state.extra;
              if (extra is SalonService) {
                return ServiceFormScreen(service: extra);
              }
              return const ServiceManagementScreen();
            },
          ),
        ],
      ),
      GoRoute(
        path: '/customers/new',
        builder: (context, state) => const CustomerFormScreen(),
      ),
      GoRoute(
        path: '/customers/import',
        builder: (context, state) => const CustomerImportScreen(),
      ),
      GoRoute(
        path: '/customers/:id',
        builder: (context, state) =>
            CustomerDetailScreen(customerId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/customers/:id/edit',
        builder: (context, state) {
          final extra = state.extra;
          if (extra is Customer) {
            return CustomerFormScreen(customer: extra);
          }
          return CustomerEditLoader(customerId: state.pathParameters['id']!);
        },
      ),
      GoRoute(
        path: '/customers/:id/record-visit',
        builder: (context, state) {
          final extra = state.extra;
          final link = extra is RecordVisitLink ? extra : null;
          return RecordVisitScreen(
            customerId: state.pathParameters['id']!,
            commitment: extra is ReturnCommitment
                ? extra
                : link?.commitment,
            visitIntentionId: link?.visitIntentionId,
          );
        },
      ),
      GoRoute(
        path: '/customers/:id/visit-intention',
        builder: (context, state) => VisitIntentionFormScreen(
          targetId: state.pathParameters['id']!,
        ),
      ),
      GoRoute(
        path: '/customers/:id/visit-intentions',
        builder: (context, state) => CustomerIntentionsScreen(
          customerId: state.pathParameters['id']!,
        ),
      ),
      GoRoute(
        path: '/vip/requests/:id/visit-intention',
        builder: (context, state) => VisitIntentionFormScreen(
          targetId: state.pathParameters['id']!,
          vipRequest: true,
        ),
      ),
      GoRoute(
        path: '/visit-intentions/:id/choose-customer',
        builder: (context, state) {
          final extra = state.extra;
          return VipArrivalCustomerScreen(
            intentionId: state.pathParameters['id']!,
            link: extra is RecordVisitLink ? extra : null,
            initialQuery: state.uri.queryParameters['q'] ?? '',
          );
        },
      ),
      GoRoute(
        path: '/visit-intentions/:id/record-visit',
        builder: (context, state) {
          final extra = state.extra;
          final link = extra is RecordVisitLink ? extra : null;
          return RecordVisitScreen(
            visitIntentionId: state.pathParameters['id']!,
            createCustomer: link?.createCustomer ?? true,
            disclosedDisplayName: link?.disclosedDisplayName,
            disclosedPhone: link?.disclosedPhone,
            identityDisclosure: link?.identityDisclosure,
          );
        },
      ),
    ],
  );
});

import 'package:go_router/go_router.dart';

import 'screens/plan_detail_screen.dart';
import 'screens/plans_screen.dart';

/// Plans & challenges, inside the Bible tab.
const String kPlansPath = '/bible/plans';

/// One plan's days.
String planDetailPath(String planId) => '$kPlansPath/$planId';

/// `plans` and `plans/:id` under the Bible tab's route. Listed before the
/// reader's `:book/:chapter`, which would otherwise take `plans/<id>`.
final GoRoute plansRoute = GoRoute(
  path: 'plans',
  builder: (context, state) => const PlansScreen(),
  routes: [
    GoRoute(
      path: ':id',
      builder: (context, state) =>
          PlanDetailScreen(planId: state.pathParameters['id']!),
    ),
  ],
);

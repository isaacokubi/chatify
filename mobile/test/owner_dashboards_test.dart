import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:chatify/owner_dashboards.dart';

void main() {
  Future<void> scrollBusinessDashboardToBottom(WidgetTester tester) async {
    final dashboardList = find.byType(ListView).first;
    for (var attempt = 0; attempt < 6; attempt++) {
      await tester.drag(dashboardList, const Offset(0, -700));
      await tester.pumpAndSettle();
    }
  }

  testWidgets('school owner dashboard shows metrics for an owned school',
      (tester) async {
    Future<Map<String, dynamic>> api(String method, String path,
        [Map<String, dynamic>? body]) async {
      if (path == '/api/schools') {
        return {
          'schools': [
            {
              'id': 'school-1',
              'name': 'Lakeview Community School',
              'code': 'LCS',
              'role': 'admin',
              'isOwner': true
            }
          ]
        };
      }
      if (path.contains('/students')) return {'total': 6};
      if (path.contains('/attendance')) return {'total': 12};
      if (path.contains('/members')) return {'total': 3};
      if (path.contains('/fee-balances')) return {'total': 6};
      return {};
    }

    await tester.pumpWidget(MaterialApp(
      home: SchoolOwnerDashboard(
        apiCall: api,
        currentUserId: 'owner-1',
        onManage: () {},
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('School owner dashboard'), findsOneWidget);
    expect(find.text('Lakeview Community School'), findsOneWidget);
    expect(find.text('Students'), findsOneWidget);
    expect(find.text('Attendance records'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('School operations'), 400,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('School operations'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Students & admissions'), 400,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('Students & admissions'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Fees & balances'), 400,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('Fees & balances'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Manage school workspace'), 400,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('Manage school workspace'), findsOneWidget);
  });

  testWidgets('school owner has a direct pupil receipts workspace action',
      (tester) async {
    var receiptsOpened = false;
    Future<Map<String, dynamic>> api(String method, String path,
        [Map<String, dynamic>? body]) async {
      if (path == '/api/schools') {
        return {
          'schools': [
            {
              'id': 'school-receipts',
              'name': 'Receipt Test School',
              'code': 'RTS',
              'role': 'admin',
              'isOwner': true
            }
          ]
        };
      }
      if (path.contains('/workspace-billing/school/'))
        return {
          'billing': {'locked': false, 'status': 'ACTIVE'}
        };
      if (path.contains('/students') ||
          path.contains('/attendance') ||
          path.contains('/members') ||
          path.contains('/fee-balances')) return {'total': 1};
      return {};
    }

    await tester.pumpWidget(MaterialApp(
      home: SchoolOwnerDashboard(
        apiCall: api,
        currentUserId: 'owner-1',
        onManage: () {},
        onViewReceipts: () {
          receiptsOpened = true;
        },
      ),
    ));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Pupil fee receipts'), 400,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pupil fee receipts'));
    expect(receiptsOpened, isTrue);
  });

  testWidgets('school dashboard does not present staff workspace as owner data',
      (tester) async {
    Future<Map<String, dynamic>> api(String method, String path,
            [Map<String, dynamic>? body]) async =>
        {
          'schools': [
            {
              'id': 'school-2',
              'name': 'Another School',
              'role': 'staff',
              'isOwner': false
            }
          ]
        };

    await tester.pumpWidget(MaterialApp(
      home: SchoolOwnerDashboard(
        apiCall: api,
        currentUserId: 'staff-1',
        onManage: () {},
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('No school linked'), findsOneWidget);
    expect(find.text('Another School'), findsNothing);
    expect(find.text('Open school workspace'), findsOneWidget);
  });

  testWidgets(
      'school dashboard gives a clear connection message when data cannot load',
      (tester) async {
    Future<Map<String, dynamic>> api(String method, String path,
        [Map<String, dynamic>? body]) async {
      throw Exception('SocketException: Failed host lookup');
    }

    await tester.pumpWidget(MaterialApp(
      home: SchoolOwnerDashboard(
        apiCall: api,
        currentUserId: 'owner-1',
        onManage: () {},
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Connect to the internet or Wi-Fi to continue.'),
        findsOneWidget);
    expect(find.textContaining('SocketException'), findsNothing);
  });

  testWidgets(
      'school dashboard does not show an empty state when loading fails',
      (tester) async {
    Future<Map<String, dynamic>> api(String method, String path,
        [Map<String, dynamic>? body]) async {
      throw Exception('SocketException: Failed host lookup');
    }

    await tester.pumpWidget(MaterialApp(
        home: SchoolOwnerDashboard(
            apiCall: api, currentUserId: 'owner-1', onManage: () {})));
    await tester.pumpAndSettle();
    expect(find.text('Connect to the internet or Wi-Fi to continue.'),
        findsOneWidget);
    expect(find.text('No school linked'), findsNothing);
  });

  testWidgets(
      'business dashboard does not show an empty state when loading fails',
      (tester) async {
    Future<Map<String, dynamic>> api(String method, String path,
        [Map<String, dynamic>? body]) async {
      throw Exception('SocketException: Failed host lookup');
    }

    await tester.pumpWidget(MaterialApp(
        home: BusinessOwnerDashboard(
            apiCall: api, currentUserId: 'owner-1', onManage: () {})));
    await tester.pumpAndSettle();
    expect(find.text('Connect to the internet or Wi-Fi to continue.'),
        findsOneWidget);
    expect(find.text('No business linked'), findsNothing);
  });

  testWidgets('business owner dashboard uses only organizations owned by user',
      (tester) async {
    Future<Map<String, dynamic>> api(String method, String path,
        [Map<String, dynamic>? body]) async {
      if (path == '/api/business/organizations') {
        return {
          'organizations': [
            {
              '_id': 'business-1',
              'ownerId': 'owner-1',
              'name': "Makena's Market",
              'industry': 'retail',
              'currency': 'KES',
              'branches': [{}, {}]
            },
            {
              '_id': 'business-2',
              'ownerId': 'someone-else',
              'name': 'Private Other Business'
            }
          ]
        };
      }
      if (path.endsWith('/dashboard')) {
        return {
          'metrics': {
            'customers': 8,
            'activeCatalogItems': 5,
            'documents': 4,
            'openTasks': 2,
            'openCases': 1,
            'lowStockItems': [],
            'briefing': 'Two tasks need attention.'
          }
        };
      }
      return {};
    }

    await tester.pumpWidget(MaterialApp(
      home: BusinessOwnerDashboard(
        apiCall: api,
        currentUserId: 'owner-1',
        onManage: () {},
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Business owner dashboard'), findsOneWidget);
    expect(find.text("Makena's Market"), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Operational focus'), 400,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('Operational focus'), findsOneWidget);
    expect(find.text('Owner briefing'), findsOneWidget);
    expect(find.text('No low-stock alerts'), findsOneWidget);
    expect(find.text('Private Other Business'), findsNothing);
    await tester.scrollUntilVisible(find.text('Customers'), 400,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('Customers'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Manage business workspace'), 400,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('Manage business workspace'), findsOneWidget);
  });

  testWidgets('school owner can switch between owned school dashboards',
      (tester) async {
    Future<Map<String, dynamic>> api(String method, String path,
        [Map<String, dynamic>? body]) async {
      if (path == '/api/schools') {
        return {
          'schools': [
            {
              'id': 'school-1',
              'name': 'First School',
              'code': 'ONE',
              'role': 'admin',
              'isOwner': true
            },
            {
              'id': 'school-2',
              'name': 'Second School',
              'code': 'TWO',
              'role': 'admin',
              'isOwner': true
            }
          ]
        };
      }
      if (path.contains('/students'))
        return {'total': path.contains('school-2') ? 22 : 11};
      if (path.contains('/attendance')) return {'total': 1};
      if (path.contains('/members')) return {'total': 1};
      if (path.contains('/fee-balances')) return {'total': 1};
      return {};
    }

    await tester.pumpWidget(MaterialApp(
      home: SchoolOwnerDashboard(
          apiCall: api, currentUserId: 'owner-1', onManage: () {}),
    ));
    await tester.pumpAndSettle();
    expect(find.text('First School'), findsWidgets);

    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Second School').last);
    await tester.pumpAndSettle();

    expect(find.text('Second School'), findsWidgets);
    expect(find.text('22'), findsOneWidget);
  });

  testWidgets('business owner can switch between owned organizations',
      (tester) async {
    Future<Map<String, dynamic>> api(String method, String path,
        [Map<String, dynamic>? body]) async {
      if (path == '/api/business/organizations') {
        return {
          'organizations': [
            {
              '_id': 'business-1',
              'ownerId': 'owner-1',
              'name': 'First Business',
              'branches': []
            },
            {
              '_id': 'business-2',
              'ownerId': 'owner-1',
              'name': 'Second Business',
              'branches': []
            }
          ]
        };
      }
      if (path.endsWith('/dashboard')) {
        return {
          'metrics': {'customers': path.contains('business-2') ? 44 : 33}
        };
      }
      return {};
    }

    await tester.pumpWidget(MaterialApp(
      home: BusinessOwnerDashboard(
          apiCall: api, currentUserId: 'owner-1', onManage: () {}),
    ));
    await tester.pumpAndSettle();
    expect(find.text('First Business'), findsWidgets);

    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Second Business').last);
    await tester.pumpAndSettle();

    expect(find.text('Second Business'), findsWidgets);
    for (var attempt = 0; attempt < 6; attempt++) {
      await tester.drag(find.byType(ListView).first, const Offset(0, 900));
      await tester.pumpAndSettle();
    }
    await tester.scrollUntilVisible(
      find.text('Customers'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('44'), findsOneWidget);
  });

  testWidgets('school owner sees billing lock before protected school metrics',
      (tester) async {
    var studentRequests = 0;
    Future<Map<String, dynamic>> api(String method, String path,
        [Map<String, dynamic>? body]) async {
      if (path == '/api/schools') {
        return {
          'schools': [
            {
              'id': 'school-locked',
              'name': 'New School',
              'code': 'NEW',
              'role': 'admin',
              'isOwner': true
            }
          ]
        };
      }
      if (path.contains('/workspace-billing/school/')) {
        return {
          'billing': {
            'locked': true,
            'status': 'SETUP_PAYMENT_REQUIRED',
            'setupFeePaid': false
          }
        };
      }
      if (path.contains('/students')) studentRequests++;
      return {'total': 0};
    }

    await tester.pumpWidget(MaterialApp(
      home: SchoolOwnerDashboard(
          apiCall: api, currentUserId: 'owner-1', onManage: () {}),
    ));
    await tester.pumpAndSettle();

    expect(find.text('New School'), findsOneWidget);
    expect(find.text('School workspace payment required'), findsOneWidget);
    expect(find.text('Pay setup · KSh 5000'), findsOneWidget);
    expect(find.text('Students'), findsNothing);
    expect(studentRequests, 0);
  });

  testWidgets('business owner sees platform approval gate before checkout',
      (tester) async {
    var dashboardRequests = 0;
    Future<Map<String, dynamic>> api(String method, String path,
        [Map<String, dynamic>? body]) async {
      if (path == '/api/business/organizations') {
        return {
          'organizations': [
            {
              '_id': 'business-pending',
              'ownerId': 'owner-1',
              'name': 'Pending Business',
              'approvalStatus': 'PENDING',
              'branches': []
            }
          ]
        };
      }
      if (path.contains('/workspace-billing/business/')) {
        return {
          'billing': {
            'locked': true,
            'status': 'SETUP_PAYMENT_REQUIRED',
            'setupFeePaid': false,
            'prices': {'setupFee': 1000}
          }
        };
      }
      if (path.endsWith('/dashboard')) dashboardRequests++;
      return {};
    }

    await tester.pumpWidget(MaterialApp(
      home: BusinessOwnerDashboard(
          apiCall: api, currentUserId: 'owner-1', onManage: () {}),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Pending Business'), findsOneWidget);
    await scrollBusinessDashboardToBottom(tester);
    expect(find.text('Awaiting approval.'), findsOneWidget);
    expect(find.textContaining('Pay setup'), findsNothing);
    expect(dashboardRequests, 0);
  });

  testWidgets(
      'approved business owner can complete a zero-priced setup checkout',
      (tester) async {
    var setupPaid = false;
    var checkoutCalls = 0;
    var paymentInitiationCalls = 0;
    Future<Map<String, dynamic>> api(String method, String path,
        [Map<String, dynamic>? body]) async {
      if (path == '/api/business/organizations') {
        return {
          'organizations': [
            {
              '_id': 'business-free',
              'ownerId': 'owner-1',
              'name': 'Free Setup Business',
              'approvalStatus': 'APPROVED',
              'branches': []
            }
          ]
        };
      }
      if (method == 'POST' && path.endsWith('/checkout')) {
        checkoutCalls++;
        setupPaid = true;
        return {
          'paid': true,
          'notice': 'No setup fee is due under current pricing.'
        };
      }
      if (method == 'POST' && path.contains('/initiate'))
        paymentInitiationCalls++;
      if (path.contains('/workspace-billing/business/')) {
        return {
          'billing': {
            'locked': !setupPaid,
            'status': setupPaid ? 'ACTIVE' : 'SETUP_PAYMENT_REQUIRED',
            'setupFeePaid': setupPaid,
            'prices': {'setupFee': 0, 'monthlyFee': 500}
          }
        };
      }
      if (path.endsWith('/dashboard'))
        return {
          'metrics': {'customers': 5}
        };
      return {};
    }

    await tester.pumpWidget(MaterialApp(
      home: BusinessOwnerDashboard(
          apiCall: api, currentUserId: 'owner-1', onManage: () {}),
    ));
    await tester.pumpAndSettle();

    await scrollBusinessDashboardToBottom(tester);
    expect(find.text('Pay setup · KSh 0'), findsOneWidget);
    await tester.tap(find.text('Pay setup · KSh 0'));
    await tester.pumpAndSettle();
    expect(setupPaid, isTrue,
        reason:
            'The zero-priced checkout must complete without requesting a phone number.');
    expect(checkoutCalls, 1);
    expect(paymentInitiationCalls, 0);
    expect(find.byType(TextField), findsNothing);
    // Flush any remaining async continuation from the billing refresh.
    for (var attempt = 0;
        attempt < 10 && find.text('Business overview').evaluate().isEmpty;
        attempt++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();

    // Scroll to the lazy dashboard sections by their actual content.
    await tester.scrollUntilVisible(
      find.text('Business workspace billing'),
      400,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Business workspace billing'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Business overview'),
      400,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Business overview'), findsOneWidget);

    await scrollBusinessDashboardToBottom(tester);
    expect(find.text('Customers'), findsOneWidget);
  });

  testWidgets('approved school owner can complete a zero-priced setup checkout',
      (tester) async {
    var setupPaid = false;
    var checkoutCalls = 0;
    var paymentInitiationCalls = 0;
    Future<Map<String, dynamic>> api(String method, String path,
        [Map<String, dynamic>? body]) async {
      if (path == '/api/schools') {
        return {
          'schools': [
            {
              'id': 'school-free',
              'name': 'Free Setup School',
              'code': 'FREE',
              'role': 'admin',
              'isOwner': true
            }
          ]
        };
      }
      if (method == 'POST' && path.endsWith('/checkout')) {
        checkoutCalls++;
        setupPaid = true;
        return {
          'paid': true,
          'notice': 'No school setup fee is due under current pricing.'
        };
      }
      if (method == 'POST' && path.contains('/initiate'))
        paymentInitiationCalls++;
      if (path.contains('/workspace-billing/school/')) {
        return {
          'billing': {
            'locked': !setupPaid,
            'status': setupPaid ? 'ACTIVE' : 'SETUP_PAYMENT_REQUIRED',
            'setupFeePaid': setupPaid,
            'prices': {'setupFee': 0, 'monthlyFee': 2500}
          }
        };
      }
      if (path.contains('/students')) return {'total': 4};
      return {'total': 0};
    }

    await tester.pumpWidget(MaterialApp(
      home: SchoolOwnerDashboard(
          apiCall: api, currentUserId: 'owner-1', onManage: () {}),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Pay setup · KSh 0'), findsOneWidget);
    await tester.tap(find.text('Pay setup · KSh 0'));
    await tester.pumpAndSettle();
    expect(setupPaid, isTrue,
        reason:
            'The zero-priced checkout must complete without requesting a phone number.');
    expect(checkoutCalls, 1);
    expect(paymentInitiationCalls, 0);
    expect(find.byType(TextField), findsNothing);

    expect(find.text('School overview'), findsOneWidget);
    expect(find.text('Students'), findsOneWidget);
    expect(find.text('School workspace billing'), findsOneWidget);
  });

  testWidgets(
      'resumes an initiated workspace payment without another STK prompt',
      (tester) async {
    var setupPaid = false;
    var paymentInitiationCalls = 0;
    var paymentStatusCalls = 0;
    Future<Map<String, dynamic>> api(String method, String path,
        [Map<String, dynamic>? body]) async {
      if (path == '/api/business/organizations') {
        return {
          'organizations': [
            {
              '_id': 'business-pending',
              'ownerId': 'owner-1',
              'name': 'Pending Setup Business',
              'approvalStatus': 'APPROVED',
              'branches': []
            }
          ]
        };
      }
      if (method == 'POST' && path.endsWith('/checkout')) {
        return {
          'paid': false,
          'payment': {
            'paymentId': 'existing-payment',
            'initiatedAt': '2026-11-14T09:00:00.000Z'
          }
        };
      }
      if (method == 'POST' && path.contains('/initiate')) {
        paymentInitiationCalls++;
        return {};
      }
      if (method == 'GET' && path == '/api/payments/existing-payment') {
        paymentStatusCalls++;
        setupPaid = true;
        return {
          'payment': {'status': 'SUCCESS'}
        };
      }
      if (path.contains('/workspace-billing/business/')) {
        return {
          'billing': {
            'locked': !setupPaid,
            'status': setupPaid ? 'ACTIVE' : 'SETUP_PAYMENT_REQUIRED',
            'setupFeePaid': setupPaid,
            'prices': {'setupFee': 1000, 'monthlyFee': 500}
          }
        };
      }
      if (path.endsWith('/dashboard'))
        return {
          'metrics': {'customers': 5}
        };
      return {};
    }

    await tester.pumpWidget(MaterialApp(
      home: BusinessOwnerDashboard(
          apiCall: api, currentUserId: 'owner-1', onManage: () {}),
    ));
    await tester.pumpAndSettle();
    await scrollBusinessDashboardToBottom(tester);
    expect(find.text('Pay setup · KSh 1000'), findsOneWidget);

    await tester.tap(find.text('Pay setup · KSh 1000'));
    await tester.pump();
    expect(find.byType(TextField), findsNothing,
        reason:
            'An existing STK request must resume without asking for another phone number.');
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();

    expect(paymentInitiationCalls, 0);
    expect(paymentStatusCalls, 1);
    expect(setupPaid, isTrue);
  });
}

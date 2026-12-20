import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:chatify/owner_dashboards.dart';

void main() {
  testWidgets('school dashboard quick actions open the selected operation',
      (tester) async {
    var academicsOpened = false;
    Future<Map<String, dynamic>> api(String method, String path,
        [Map<String, dynamic>? body]) async {
      if (path == '/api/schools') {
        return {
          'schools': [
            {
              'id': 'school-actions',
              'name': 'Action School',
              'code': 'ACT',
              'role': 'admin',
              'isOwner': true,
            }
          ]
        };
      }
      if (path.contains('/dashboard-summary')) {
        return {
          'summary': {
            'activeStudents': 3,
            'admissionsThisMonth': 1,
            'members': 2,
            'staff': 1,
            'attendance': {'present': 2, 'absent': 1, 'late': 0, 'excused': 0, 'total': 3},
            'fees': {'charged': 3000, 'paid': 2000, 'outstanding': 1000, 'overpaid': 0, 'charges': 3},
          }
        };
      }
      return {};
    }

    await tester.pumpWidget(MaterialApp(
      home: SchoolOwnerDashboard(
        apiCall: api,
        currentUserId: 'owner-1',
        onManage: () {},
        onViewAcademics: (_) => academicsOpened = true,
      ),
    ));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.widgetWithText(OutlinedButton, 'Assessments'),
      350,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.widgetWithText(OutlinedButton, 'Assessments'));
    expect(academicsOpened, isTrue);
  });

  testWidgets('business dashboard quick actions open the selected workspace tab',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var salesOpened = false;
    Future<Map<String, dynamic>> api(String method, String path,
        [Map<String, dynamic>? body]) async {
      if (path == '/api/business/organizations') {
        return {
          'organizations': [
            {
              '_id': 'business-actions',
              'ownerId': 'owner-1',
              'name': 'Action Business',
              'industry': 'retail',
              'currency': 'KES',
              'branches': [],
            }
          ]
        };
      }
      if (path.endsWith('/dashboard')) return {'metrics': {'customers': 2}};
      return {};
    }

    await tester.pumpWidget(MaterialApp(
      home: BusinessOwnerDashboard(
        apiCall: api,
        currentUserId: 'owner-1',
        onManage: () {},
        onOpenSales: (organizationId) =>
            salesOpened = organizationId == 'business-actions',
      ),
    ));
    await tester.pumpAndSettle();
    final createQuotation =
        find.widgetWithText(FilledButton, 'Create quotation');
    await tester.ensureVisible(createQuotation);
    await tester.pumpAndSettle();
    await tester.tap(createQuotation);
    expect(salesOpened, isTrue);
  });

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
      if (path.contains('/dashboard-summary')) {
        return {
          'summary': {
            'activeStudents': 6,
            'admissionsThisMonth': 2,
            'members': 3,
            'staff': 2,
            'attendance': {
              'present': 8,
              'absent': 1,
              'late': 2,
              'excused': 1,
              'total': 12
            },
            'fees': {
              'charged': 120000,
              'paid': 75000,
              'outstanding': 45000,
              'overpaid': 0,
              'charges': 6
            },
          }
        };
      }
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
    expect(find.text('Active students'), findsOneWidget);
    expect(find.text('Admissions this month'), findsOneWidget);
    expect(find.text('Attendance today'), findsOneWidget);
    expect(find.text('School control centre'), findsOneWidget);
    expect(find.byTooltip('Share school profile'), findsOneWidget);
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
      if (path.contains('/dashboard-summary'))
        return {
          'summary': {
            'activeStudents': 1,
            'admissionsThisMonth': 0,
            'members': 1,
            'staff': 1,
            'attendance': {
              'present': 1,
              'absent': 0,
              'late': 0,
              'excused': 0,
              'total': 1
            },
            'fees': {
              'charged': 1000,
              'paid': 0,
              'outstanding': 1000,
              'overpaid': 0,
              'charges': 1
            },
          }
        };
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
      if (path.contains('/dashboard-summary'))
        return {
          'summary': {
            'activeStudents': path.contains('school-2') ? 22 : 11,
            'admissionsThisMonth': 0,
            'members': 1,
            'staff': 1,
            'attendance': {
              'present': 1,
              'absent': 0,
              'late': 0,
              'excused': 0,
              'total': 1
            },
            'fees': {
              'charged': 1000,
              'paid': 0,
              'outstanding': 1000,
              'overpaid': 0,
              'charges': 1
            },
          }
        };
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
      if (path.contains('/dashboard-summary'))
        return {
          'summary': {
            'activeStudents': 4,
            'admissionsThisMonth': 1,
            'members': 2,
            'staff': 1,
            'attendance': {
              'present': 3,
              'absent': 1,
              'late': 0,
              'excused': 0,
              'total': 4
            },
            'fees': {
              'charged': 0,
              'paid': 0,
              'outstanding': 0,
              'overpaid': 0,
              'charges': 0
            },
          }
        };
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

    expect(find.text('School control centre'), findsOneWidget);
    expect(find.text('Active students'), findsOneWidget);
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

  testWidgets(
      'structured owner briefing shows readable priorities, totals and next actions',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final past = DateTime.now().subtract(const Duration(hours: 3));
    final future = DateTime.now().add(const Duration(hours: 5));
    Future<Map<String, dynamic>> api(String method, String path,
        [Map<String, dynamic>? body]) async {
      if (path == '/api/business/organizations') {
        return {
          'organizations': [
            {
              '_id': 'briefing-business',
              'ownerId': 'owner-1',
              'name': 'Briefing Business',
              'currency': 'KES',
              'branches': [],
            }
          ]
        };
      }
      if (path.endsWith('/workspace-billing/business/briefing-business')) {
        return {
          'billing': {'locked': false, 'status': 'ACTIVE'}
        };
      }
      if (path.endsWith('/dashboard')) {
        return {
          'metrics': {
            'customers': 12,
            'activeCatalogItems': 7,
            'documents': 9,
            'openTasks': 3,
            'openCases': 2,
            'lowStockItems': [],
            'briefing': {
              'generatedAt': DateTime.now().toIso8601String(),
              'overdueTasks': 2,
              'tasksDueWithin24Hours': 1,
              'outstandingDocuments': 4,
              'outstandingAmount': 12500,
              'unresolvedCases': 3,
              'nextActions': [
                {
                  'id': 'late-task',
                  'title': 'Follow up on the overdue supplier delivery',
                  'dueAt': past.toIso8601String(),
                  'status': 'open',
                },
                {
                  'id': 'soon-task',
                  'title': 'Confirm tomorrow customer appointment',
                  'dueAt': future.toIso8601String(),
                  'status': 'in_progress',
                },
              ],
            },
          },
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
    await tester.scrollUntilVisible(
      find.text('Owner briefing'),
      300,
      scrollable: find.byType(Scrollable).first,
    );

    expect(find.text('Needs attention'), findsOneWidget);
    expect(find.textContaining('2 overdue tasks'), findsOneWidget);
    expect(find.text('Overdue tasks'), findsOneWidget);
    expect(find.text('Due in 24 hours'), findsOneWidget);
    expect(find.text('Outstanding documents'), findsOneWidget);
    expect(find.text('Open support cases'), findsWidgets);
    expect(find.text('KSh 12,500'), findsOneWidget);
    expect(find.text('Next actions'), findsOneWidget);
    expect(find.text('Follow up on the overdue supplier delivery'),
        findsOneWidget);
    expect(find.text('Confirm tomorrow customer appointment'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('structured owner briefing has a clear all-caught-up state',
      (tester) async {
    Future<Map<String, dynamic>> api(String method, String path,
        [Map<String, dynamic>? body]) async {
      if (path == '/api/business/organizations') {
        return {
          'organizations': [
            {
              '_id': 'clear-business',
              'ownerId': 'owner-1',
              'name': 'Clear Business',
              'currency': 'KES',
              'branches': [],
            }
          ]
        };
      }
      if (path.contains('/workspace-billing/business/')) {
        return {
          'billing': {'locked': false, 'status': 'ACTIVE'}
        };
      }
      if (path.endsWith('/dashboard')) {
        return {
          'metrics': {
            'briefing': {
              'overdueTasks': 0,
              'tasksDueWithin24Hours': 0,
              'outstandingDocuments': 0,
              'outstandingAmount': 0,
              'unresolvedCases': 0,
              'nextActions': [],
            },
          },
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
    await tester.scrollUntilVisible(
      find.text('Owner briefing'),
      300,
      scrollable: find.byType(Scrollable).first,
    );

    expect(
        find.text(
            'Your business is up to date. There are no urgent tasks to action.'),
        findsOneWidget);
    expect(find.text('No scheduled tasks require immediate attention.'),
        findsOneWidget);
    expect(find.text('Needs attention'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('business owner briefing keeps supporting legacy text readable',
      (tester) async {
    Future<Map<String, dynamic>> api(String method, String path,
        [Map<String, dynamic>? body]) async {
      if (path == '/api/business/organizations') {
        return {
          'organizations': [
            {
              '_id': 'legacy-business',
              'ownerId': 'owner-1',
              'name': 'Legacy Business',
              'branches': [],
            }
          ]
        };
      }
      if (path.contains('/workspace-billing/business/')) {
        return {
          'billing': {'locked': false, 'status': 'ACTIVE'}
        };
      }
      if (path.endsWith('/dashboard')) {
        return {
          'metrics': {
            'briefing':
                'Review the pending supplier quotation and call the customer.',
          },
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
    await tester.scrollUntilVisible(
      find.text('Owner briefing'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      find.text('Review the pending supplier quotation and call the customer.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('business owner can edit and refresh the full business profile',
      (tester) async {
    var savedPayload = <String, dynamic>{};
    Future<Map<String, dynamic>> api(String method, String path,
        [Map<String, dynamic>? body]) async {
      if (path == '/api/business/organizations') {
        return {
          'organizations': [
            {
              '_id': 'profile-business',
              'ownerId': 'owner-1',
              'name': 'Old Business Name',
              'industry': 'retail',
              'currency': 'KES',
              'branches': [],
            }
          ]
        };
      }
      if (path.endsWith('/profile-business')) {
        if (method == 'PATCH') {
          savedPayload = Map<String, dynamic>.from(body ?? {});
          return {
            'organization': {
              ...savedPayload,
              '_id': 'profile-business',
              'ownerId': 'owner-1',
            }
          };
        }
        return {
          'organization': {
            '_id': 'profile-business',
            'ownerId': 'owner-1',
            'name': 'Old Business Name',
            'description': 'A complete business profile.',
            'email': 'owner@example.test',
            'phone': '0712345678',
            'website': 'https://example.test',
            'country': 'KE',
            'currency': 'KES',
            'timezone': 'Africa/Nairobi',
            'industry': 'retail',
            'branches': [],
          }
        };
      }
      if (path.contains('/workspace-billing/business/')) {
        return {
          'billing': {'locked': false, 'status': 'ACTIVE'}
        };
      }
      if (path.endsWith('/dashboard')) return {'metrics': {}};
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
    await tester.scrollUntilVisible(
      find.byTooltip('Edit business profile'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byTooltip('Edit business profile'));
    await tester.pumpAndSettle();
    expect(find.text('Edit business profile'), findsWidgets);
    await tester.enterText(find.byType(TextField).first, 'Updated Market');
    await tester.tap(find.text('Save profile'));
    await tester.pumpAndSettle();

    expect(savedPayload['name'], 'Updated Market');
    expect(savedPayload['currency'], 'KES');
    expect(savedPayload['timezone'], 'Africa/Nairobi');
    await tester.drag(find.byType(ListView).first, const Offset(0, 1200));
    await tester.pumpAndSettle();
    expect(find.text('Updated Market'), findsOneWidget);
    expect(find.text('Business profile updated.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('business dashboard renders low-stock items and opens workspace',
      (tester) async {
    var manageCalls = 0;
    Future<Map<String, dynamic>> api(String method, String path,
        [Map<String, dynamic>? body]) async {
      if (path == '/api/business/organizations') {
        return {
          'organizations': [
            {
              '_id': 'stock-business',
              'ownerId': 'owner-1',
              'name': 'Stock Business',
              'branches': [{}, {}, {}],
            }
          ]
        };
      }
      if (path.contains('/workspace-billing/business/')) {
        return {
          'billing': {'locked': false, 'status': 'ACTIVE'}
        };
      }
      if (path.endsWith('/dashboard')) {
        return {
          'metrics': {
            'customers': 6,
            'activeCatalogItems': 4,
            'documents': 8,
            'openTasks': 2,
            'openCases': 1,
            'lowStockItems': [
              {
                'id': 'item-1',
                'name': 'Maize flour',
                'stock': 2,
                'lowStockAt': 5
              },
              {
                'id': 'item-2',
                'name': 'Cooking oil',
                'stock': 1,
                'lowStockAt': 4
              },
            ],
          },
        };
      }
      return {};
    }

    await tester.pumpWidget(MaterialApp(
      home: BusinessOwnerDashboard(
        apiCall: api,
        currentUserId: 'owner-1',
        onManage: () => manageCalls++,
      ),
    ));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Low-stock watchlist'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Maize flour'), findsOneWidget);
    expect(find.text('Cooking oil'), findsOneWidget);
    expect(find.text('Stock: 2 · Reorder level: 5'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Manage business workspace'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    final manageButton = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Manage business workspace'),
    );
    manageButton.onPressed!();
    expect(manageCalls, 1);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}

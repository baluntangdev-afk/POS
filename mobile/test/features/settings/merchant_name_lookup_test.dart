import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:mobile/core/database/app_database.dart';
import 'package:mobile/core/providers/database_provider.dart';
import 'package:mobile/data/backend_api/errors/api_exception.dart';
import 'package:mobile/data/backend_api/schemas/webhook_token_dto.dart';
import 'package:mobile/data/backend_api/sources/auth_api.dart';
import 'package:mobile/features/settings/view/merchant_name_lookup.dart';

class _FakeAuthApi implements AuthApi {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
  _FakeAuthApi(this.names);

  final Map<String, String> names;
  final calls = <String>[];

  @override
  Future<WebhookTokenDto> fetchToken(String merchantId) async {
    calls.add(merchantId);
    final name = names[merchantId];
    if (name == null) throw const NetworkException('unknown store');
    return WebhookTokenDto(merchantId: merchantId, token: 't', exp: 0, merchantName: name);
  }
}

class _Form extends HookConsumerWidget {
  const _Form({required this.storeId, required this.name, required this.terminal});

  final TextEditingController storeId;
  final TextEditingController name;
  final TextEditingController terminal;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = useMerchantNameLookup(
      ref,
      storeIdCtrl: storeId,
      nameCtrl: name,
      terminalNameCtrl: terminal,
      delay: const Duration(milliseconds: 10),
    );
    return Text('status:${status.value.name}');
  }
}

void main() {
  late AppDatabase db;
  late _FakeAuthApi api;
  late TextEditingController storeId;
  late TextEditingController name;
  late TextEditingController terminal;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    api = _FakeAuthApi({'49': 'Uncle Brew Prime Lagtang', '50': 'Other Store'});
    storeId = TextEditingController();
    name = TextEditingController();
    terminal = TextEditingController();
  });

  tearDown(() async {
    storeId.dispose();
    name.dispose();
    terminal.dispose();
    await db.close();
  });

  Future<void> pump(WidgetTester tester) => tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            authApiProvider.overrideWithValue(api),
          ],
          child: MaterialApp(
            home: Scaffold(body: _Form(storeId: storeId, name: name, terminal: terminal)),
          ),
        ),
      );

  Future<void> typeId(WidgetTester tester, String id) async {
    storeId.text = id;
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump();
  }

  testWidgets('fills the store and terminal name once the Store ID is typed', (tester) async {
    await pump(tester);
    await typeId(tester, '49');

    expect(name.text, 'Uncle Brew Prime Lagtang');
    expect(terminal.text, 'Uncle Brew Prime Lagtang');
    expect(find.text('status:found'), findsOneWidget);
  });

  testWidgets('replaces its own earlier fill when the Store ID changes', (tester) async {
    await pump(tester);
    await typeId(tester, '49');
    await typeId(tester, '50');

    expect(name.text, 'Other Store');
  });

  testWidgets('never overwrites a name the user typed', (tester) async {
    await pump(tester);
    name.text = 'My Own Name';
    await typeId(tester, '49');

    expect(name.text, 'My Own Name');
    expect(terminal.text, 'Uncle Brew Prime Lagtang');
  });

  testWidgets('an unknown Store ID leaves the fields alone and says so', (tester) async {
    await pump(tester);
    await typeId(tester, '999');

    expect(name.text, isEmpty);
    expect(find.text('status:notFound'), findsOneWidget);
  });

  testWidgets('only the last ID typed is looked up', (tester) async {
    await pump(tester);
    storeId.text = '4';
    await tester.pump(const Duration(milliseconds: 2));
    storeId.text = '49';
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump();

    expect(api.calls, ['49']);
  });
}

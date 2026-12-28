import 'package:flutter/material.dart';
import 'package:flutter_hbb/desktop/widgets/update_card.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeApi extends UpdateApi {
  String check;
  List<String> states;
  bool session;
  final ran = <String>[];
  _FakeApi(this.check, {this.states = const [], this.session = false});

  @override
  Future<String> get(String key) async =>
      key == 'rv-update-check' ? check : states[0];
  @override
  Future<void> run(String key) async => ran.add(key);
  @override
  Future<bool> hasSession() async => session;
}

Future<void> _show(WidgetTester tester, _FakeApi api) async {
  await tester.pumpWidget(MaterialApp(
      home: Scaffold(
          body: Center(
              child: SizedBox(width: 200, child: UpdateCard(api: api))))));
  await tester.pump();
}

void main() {
  test('버전 이름', () {
    expect(updateBuildLabel(2026122801), '12월 28일 버전');
    expect(updateBuildLabel(2027010312), '1월 3일 버전 (12)');
    expect(updateBuildLabel(0), '이전 버전');
  });

  testWidgets('주소가 없으면 보이지 않는다', (tester) async {
    await _show(tester, _FakeApi(''));
    expect(find.byType(InkWell), findsNothing);
  });

  testWidgets('새 버전을 받아 다시 켠다', (tester) async {
    final api = _FakeApi('{"current":2026122801,"build":2026122901}',
        states: ['{"phase":"running","percent":40,"error":""}']);
    await _show(tester, api);
    expect(find.text('12월 29일 버전이 나왔습니다'), findsOneWidget);
    await tester.tap(find.text('업데이트'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(find.text('업데이트 중 40%'), findsOneWidget);
    expect(api.ran, ['rv-update-start']);
    api.states = ['{"phase":"ready","percent":100,"error":""}'];
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(api.ran.last, 'rv-update-restart');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('연결 중이면 먼저 묻고, 실패하면 이유를 보여 준다', (tester) async {
    final api = _FakeApi('{"current":0,"build":2026122901}',
        states: ['{"phase":"error","percent":0,"error":"손상"}'], session: true);
    await _show(tester, api);
    await tester.tap(find.text('업데이트'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('나중에'));
    await tester.pumpAndSettle();
    expect(api.ran, isEmpty);
    await tester.tap(find.text('업데이트'));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(
        of: find.byType(AlertDialog), matching: find.text('업데이트')));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(find.text('손상'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}

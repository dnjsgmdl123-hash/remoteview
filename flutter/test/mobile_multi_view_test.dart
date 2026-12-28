import 'package:flutter/material.dart';
import 'package:flutter_hbb/mobile/pages/multi_view_page.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('화면 크기 목록을 읽고, 깨진 값은 버린다', () {
    expect(
        parseDisplaySizes(
            '[{"x":0,"width":1920,"height":1080},{"width":800,"height":600}]'),
        [(1920, 1080), (800, 600)]);
    expect(parseDisplaySizes('oops'), isEmpty);
    expect(parseDisplaySizes(null), isEmpty);
  });

  test('세워도 눕혀도 4대는 2x2', () {
    expect(mobileMultiViewColumns(4, false), 2);
    expect(mobileMultiViewColumns(4, true), 2);
    expect(mobileMultiViewColumns(1, true), 1);
    expect(mobileMultiViewColumns(2, false), 1);
    expect(mobileMultiViewColumns(9, true), 3);
  });

  testWidgets('작은 칸은 상태를 보여 주고 누르면 열린다', (tester) async {
    var taps = 0;
    final session = MonitorSession('123')..state = MonitorState.needPassword;
    await tester.pumpWidget(MaterialApp(
        home: Center(
            child: SizedBox(
                width: 170,
                height: 96,
                child: MonitorTile(
                    session: session,
                    nameOf: (_) => '아주 긴 이름의 거상 게임 PC 일번',
                    onTap: () => taps++)))));
    expect(find.textContaining('비밀번호'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byType(MonitorTile));
    expect(taps, 1);
  });
}

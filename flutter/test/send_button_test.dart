import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hbb/desktop/widgets/send_button.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(bool Function() onPressed) => MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 260,
            child: SendButton(
                label: '연결', sentLabel: '연결 중', onPressed: onPressed),
          ),
        ),
      ),
    );

void main() {
  testWidgets('누르면 한 번만 실행되고 시간이 지나면 돌아온다', (tester) async {
    var calls = 0;
    await tester.pumpWidget(_host(() {
      calls++;
      return true;
    }));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('중'), findsNothing);
    await tester.tap(find.byType(SendButton));
    await tester.pump();
    await tester.tap(find.byType(SendButton));
    await tester.pump(const Duration(seconds: 2));
    expect(calls, 1);
    expect(find.text('중'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(find.text('중'), findsNothing);
    // 움직임이 끝나면 더 그리지 않는다.
    await tester.pumpAndSettle();
    await tester.tap(find.byType(SendButton));
    expect(calls, 2);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });

  testWidgets('마우스를 올리면 움직이고 벗어나면 멈춘다', (tester) async {
    await tester.pumpWidget(_host(() => true));
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(find.byType(SendButton)));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(tester.hasRunningAnimations, true);
    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();
    await mouse.removePointer();
  });

  testWidgets('보내지 않았으면 상태가 바뀌지 않는다', (tester) async {
    await tester.pumpWidget(_host(() => false));
    await tester.tap(find.byType(SendButton));
    await tester.pumpAndSettle();
    expect(find.text('중'), findsNothing);
  });
}

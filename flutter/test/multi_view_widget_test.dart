import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/desktop/widgets/multi_view.dart';
import 'package:flutter_hbb/desktop/widgets/tabbar_widget.dart';
import 'package:flutter_hbb/models/game_schedule.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

int _created = 0;

class _FakeScreen extends StatefulWidget {
  const _FakeScreen({Key? key}) : super(key: key);
  @override
  State<_FakeScreen> createState() => _FakeScreenState();
}

class _FakeScreenState extends State<_FakeScreen> {
  @override
  void initState() {
    super.initState();
    _created++;
  }

  @override
  Widget build(BuildContext context) => const ColoredBox(color: Colors.black);
}

/// 시험에는 원격 엔진이 없으므로 선택만 바꾼다.
class _FakeTabs extends DesktopTabController {
  _FakeTabs() : super(tabType: DesktopTabType.remoteScreen);

  @override
  bool jumpTo(int index, {bool callOnSelected = true}) {
    state.update((s) => s!.selected = index);
    return true;
  }
}

void main() {
  testWidgets('멀티뷰 막대가 보이고 배치를 바꿔도 화면이 다시 만들어지지 않는다', (tester) async {
    final shot = Platform.environment['RV_SHOT'];
    if (shot != null) {
      Future<ByteData> read(String p) async =>
          ByteData.view(Uint8List.fromList(File(p).readAsBytesSync()).buffer);
      await tester.runAsync(() async {
        await (FontLoader('KR')..addFont(read(r'C:\Windows\Fonts\malgun.ttf')))
            .load();
        final root = Platform.environment['FLUTTER_ROOT'];
        await (FontLoader('MaterialIcons')
              ..addFont(read(
                  '$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf')))
            .load();
      });
    }
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final controller = _FakeTabs();
    void add(String id) => controller.state.update((s) => s!.tabs.add(TabInfo(
        key: id, label: id, page: _FakeScreen(key: ValueKey('page-$id')))));
    add('193');
    final boundary = GlobalKey();
    await tester.pumpWidget(MaterialApp(
        theme: ThemeData(fontFamily: 'KR'),
        home: Scaffold(
            body: RepaintBoundary(
                key: boundary,
                child: MultiViewHost(
                    controller: controller,
                    schedule: GameSchedule(() => '', (_) async {}),
                    labelGetter: (id) => id.obs)))));

    // 한 대면 나누지 않고 바로 크게 보여 주며 편의기능을 쓸 수 있다.
    expect(find.text('모두 다시 연결'), findsNothing);
    expect(find.text('멀티뷰로 돌아가기'), findsNothing);
    expect(find.text('편의기능'), findsOneWidget);
    expect(multiViewActive, isTrue);
    if (shot != null) {
      await tester.runAsync(() async {
        final b = boundary.currentContext!.findRenderObject()
            as RenderRepaintBoundary;
        final png = await (await b.toImage())
            .toByteData(format: ui.ImageByteFormat.png);
        File('$shot.one.png').writeAsBytesSync(png!.buffer.asUint8List());
      });
    }

    add('194');
    await tester.pump();
    expect(find.text('연결 0 / 전체 2대'), findsOneWidget);
    if (shot != null) {
      await tester.runAsync(() async {
        final b = boundary.currentContext!.findRenderObject()
            as RenderRepaintBoundary;
        final png = await (await b.toImage())
            .toByteData(format: ui.ImageByteFormat.png);
        File(shot).writeAsBytesSync(png!.buffer.asUint8List());
      });
    }
    for (final label in ['2×2', '3×3', '자동']) {
      await tester.tap(find.text(label));
      await tester.pump();
    }
    multiViewEnabled.value = false;
    await tester.pump();
    expect(find.text('모두 다시 연결'), findsNothing);
    multiViewEnabled.value = true;
    await tester.pump();
    expect(_created, 2);

    // 다른 칸을 더블클릭하면 크게, 막대를 누르면 멀티뷰로 돌아온다.
    // 둘째 클릭은 실제 앱에서 원격 화면이 받으므로 제목 줄로 확인한다.
    // 고르면 제목 폭이 바뀌므로 마우스처럼 같은 자리를 두 번 누른다.
    final at = tester.getCenter(find.text('194'));
    await tester.tapAt(at);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(at);
    await tester.pump();
    expect(multiViewEnabled.value, isFalse);
    expect(controller.state.value.selected, 1);
    expect(multiViewActive, isTrue);
    // 스케줄 창을 연 채로 편의기능을 누르면 그 창으로 바뀐다.
    await tester.tap(find.text('스케줄 모드'));
    // 막대의 더블클릭인지 기다리는 시간
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.text('스케줄 켜기'), findsOneWidget);
    // 크게 본 채로 편의기능 창을 열고 닫는다.
    await tester.tap(find.text('편의기능'));
    // 막대의 더블클릭인지 기다리는 시간
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.text('거래소 기능'), findsOneWidget);
    await tester.tap(find.byTooltip('닫기'));
    await tester.pump();
    expect(find.text('거래소 기능'), findsNothing);
    await tester.tap(find.text('멀티뷰로 돌아가기'));
    // 더블클릭인지 기다리는 시간이 지나야 눌린다.
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(multiViewEnabled.value, isTrue);
    expect(find.text('모두 다시 연결'), findsOneWidget);

    // 동시 조종 버튼은 켜고 끌 수 있다.
    await tester.tap(find.text('동시 조종'));
    await tester.pump();
    expect(multiViewSync.value, isTrue);
    await tester.tap(find.text('동시 조종 중'));
    await tester.pump();
    expect(multiViewSync.value, isFalse);
    expect(_created, 2);

    // 좁은 창에서도 넘치지 않는다.
    tester.view.physicalSize = const Size(640, 480);
    await tester.pump();
    expect(tester.takeException(), isNull);
    // 편의기능 창은 버튼으로 열고 닫는다.
    tester.view.physicalSize = const Size(1280, 720);
    await tester.pump();
    await tester.tap(find.text('편의기능'));
    await tester.pump();
    expect(find.text('거래소 기능'), findsOneWidget);
    expect(find.text('연결된 PC가 없습니다'), findsOneWidget);
    await tester.tap(find.byTooltip('닫기'));
    await tester.pump();
    expect(find.text('거래소 기능'), findsNothing);
    expect(_created, 2);
    await tester.pumpWidget(const SizedBox());
  });
}

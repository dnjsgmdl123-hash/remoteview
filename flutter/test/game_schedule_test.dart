import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/desktop/widgets/game_schedule_panel.dart';
import 'package:flutter_hbb/models/game_schedule.dart';
import 'package:flutter_hbb/models/game_tasks.dart';
import 'package:flutter_hbb/utils/game_screen.dart';
import 'package:flutter_test/flutter_test.dart';

/// 늘 검은 화면이라 기능은 바로 멈춘다. 시작했는지만 본다.
class _BlankGame implements GameDevice {
  @override
  Future<GameFrame> capture() async =>
      GameFrame(Uint8List(GameFrame.width * 540 * 4), 540);
  @override
  dynamic noSuchMethod(Invocation invocation) => fail('누르면 안 된다');
}

void main() {
  var saved = '';
  GameSchedule open() => GameSchedule(() => saved, (v) async => saved = v);
  final first = GameTarget('1', 'A', _BlankGame());
  final second = GameTarget('2', 'B', _BlankGame());
  final early = DateTime(2026, 12, 31);

  setUp(() => saved = '');

  /// 매시간 하는 거래소와 이벤트를 꺼, 시각을 정한 것만 본다.
  Future<void> dailyOnly(GameSchedule schedule) async {
    await schedule.setPlan(GameTask.exchange, on: false, now: early);
    await schedule.setPlan(GameTask.event, on: false, now: early);
  }

  /// 그 시각에 시작한 것을 'PC 기능' 으로 돌려준다.
  Future<List<String>> tick(GameSchedule schedule, GameTasks tasks,
      DateTime now, List<GameTarget> ready) async {
    final before = tasks.logs.length;
    await schedule.tick(tasks, now, () => ready);
    if (tasks.logs.length == before) return [];
    return [for (final i in tasks.items) '${i.target.id} ${i.task.name}'];
  }

  test('켜 두면 정한 시각에 PC마다 하루 한 번만 시작한다', () async {
    final schedule = open();
    await dailyOnly(schedule);
    final tasks = GameTasks(delay: (_) async {});
    Future<List<String>> at(int day, int hour, int minute,
            [List<GameTarget>? ready]) =>
        tick(schedule, tasks, DateTime(2027, 1, day, hour, minute),
            ready ?? [first]);

    expect(await at(1, 20, 52), isEmpty, reason: '처음에는 꺼져 있다');
    await schedule.setEnabled(true, now: early);
    expect(await at(1, 20, 51), isEmpty);
    expect(await at(1, 8, 52), isEmpty, reason: '아침이다');
    tasks.running.value = true;
    expect(await at(1, 20, 52), isEmpty, reason: '다른 기능이 진행 중이다');
    tasks.running.value = false;
    expect(await at(1, 20, 53), ['1 boss'], reason: '끝난 뒤에 한다');
    expect(await at(1, 20, 53), isEmpty, reason: '이미 했다');
    expect(await at(1, 20, 56, [first, second]), ['2 boss'],
        reason: '늦게 연결된 PC 만');
    expect(await at(2, 20, 57), isEmpty, reason: '너무 늦었다');
    expect(await at(3, 20, 52, [first, second]), ['1 boss', '2 boss']);
    await schedule.setPlan(GameTask.boss, on: false, now: early);
    expect(await at(4, 20, 52), isEmpty);
  });

  test('기능마다 시각이 따로고, 같은 시각이면 차례대로 한다', () async {
    final schedule = open();
    await dailyOnly(schedule);
    final tasks = GameTasks(delay: (_) async {});
    await schedule.setEnabled(true, now: early);
    await schedule.setPlan(GameTask.dungeon, on: true, minute: 545, now: early);
    await schedule.setPlan(GameTask.daily, on: true, minute: 545, now: early);
    await schedule.setPlan(GameTask.boss,
        on: true, minute: 23 * 60 + 58, now: early);
    expect(await tick(schedule, tasks, DateTime(2027, 1, 1, 9, 5), [first]),
        ['1 daily', '1 dungeon']);
    // 자정을 넘겨도 기다리던 것은 한다.
    expect(await tick(schedule, tasks, DateTime(2027, 1, 2, 0, 1), [first]),
        ['1 boss']);
    expect(await tick(schedule, tasks, DateTime(2027, 1, 2, 0, 2), [first]),
        isEmpty);
    final next = schedule.next(DateTime(2027, 1, 2, 9, 5));
    expect(next?.$1, DateTime(2027, 1, 2, 23, 58));
    expect(next?.$2, [GameTask.boss]);
    expect(schedule.next(DateTime(2027, 1, 31, 23, 59))?.$1,
        DateTime(2027, 2, 1, 9, 5));
  });

  test('시각을 고르다 지금을 지나쳐도 바로 시작하지 않는다', () async {
    final schedule = open();
    await dailyOnly(schedule);
    final tasks = GameTasks(delay: (_) async {});
    await schedule.setEnabled(true, now: early);
    final now = DateTime(2027, 1, 1, 20, 54, 30);
    await schedule.setPlan(GameTask.daily,
        on: true, minute: 20 * 60 + 54, now: now);
    await schedule.setPlan(GameTask.boss, minute: 20 * 60 + 53, now: now);
    expect(await tick(schedule, tasks, now, [first]), isEmpty);
    // 조금 뒤로 정하면 오늘 바로 해 볼 수 있다.
    await schedule.setPlan(GameTask.boss, minute: 20 * 60 + 56, now: now);
    expect(await tick(schedule, tasks, DateTime(2027, 1, 1, 20, 56), [first]),
        ['1 boss']);
    // 이미 지난 시각에 스케줄을 켜도 마찬가지다.
    await schedule.setEnabled(true, now: DateTime(2027, 1, 2, 20, 57));
    expect(await tick(schedule, tasks, DateTime(2027, 1, 2, 20, 57), [first]),
        isEmpty);
  });

  test('껐다 켜도 정한 것이 남고, 저장된 값이 깨졌으면 처음 값을 쓴다', () async {
    final schedule = open();
    await schedule.setEnabled(true);
    await schedule.setPlan(GameTask.daily, on: true, minute: 615);
    await schedule.setPlan(GameTask.event, on: false);
    final again = open()..refresh();
    expect(again.enabled.value, true);
    expect(again.plan(GameTask.event).on, false);
    expect(again.plan(GameTask.daily).minute, 615);
    expect(again.plan(GameTask.boss).minute, 20 * 60 + 52);
    // 시각을 정하던 때에 꺼진 채로 저장된 것은 켜진 것으로 본다.
    saved = '{"on":true,"tasks":{"exchange":{"on":false,"minute":540}}}';
    final old = open()..refresh();
    expect(old.enabled.value, true);
    expect(old.plan(GameTask.exchange).on, true);
    // 전에 체크해 둔 사냥터 보내기는 하지 않는다.
    saved = '{"on":true,"tasks":{"hunt":{"on":true,"minute":540,"at":null},'
        '"exchange":{"on":false,"hourly":true},'
        '"event":{"on":false,"hourly":true}}}';
    final hunt = open();
    expect(
        await tick(hunt, GameTasks(delay: (_) async {}),
            DateTime(2027, 1, 1, 9), [first]),
        isEmpty);
    expect(hunt.enabled.value, true);
    for (final broken in [
      '{',
      '[1]',
      '{"on":true,"tasks":{"boss":{"on":1}}}'
    ]) {
      saved = broken;
      final other = open()..refresh();
      expect(other.plan(GameTask.boss).minute, 20 * 60 + 52, reason: broken);
    }
  });

  test('거래소와 이벤트는 켠 뒤 바로, 그다음부터 매시간 한다', () async {
    final schedule = open();
    final tasks = GameTasks(delay: (_) async {});
    Future<List<String>> at(int hour, int minute) =>
        tick(schedule, tasks, DateTime(2027, 1, 1, hour, minute), [first]);
    expect(await at(9, 20), isEmpty, reason: '꺼져 있다');
    await schedule.setEnabled(true, now: DateTime(2027, 1, 1, 9, 20));
    expect(await at(9, 20), ['1 exchange', '1 event']);
    expect(await at(9, 59), isEmpty);
    expect(await at(10, 0), ['1 exchange', '1 event']);
    expect(schedule.next(DateTime(2027, 1, 1, 10, 5))?.$1,
        DateTime(2027, 1, 1, 11));
    await schedule.setPlan(GameTask.event, on: false);
    expect(await at(11, 3), ['1 exchange']);
    // 정한 시각이 겹치면 그것을 먼저 한다.
    await schedule.setPlan(GameTask.daily, on: true, minute: 720, now: early);
    await schedule.setEnabled(true, now: early);
    expect(await at(12, 0), ['1 daily']);
    expect(await at(12, 0), ['1 exchange']);
  });

  testWidgets('창에서 켜고 끄고 시각을 바꾼다', (tester) async {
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
    final schedule = open();
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(fontFamily: 'KR'),
      home: Scaffold(
        body: RepaintBoundary(
          key: const ValueKey('shot'),
          child: Align(
            alignment: Alignment.topRight,
            child: GameSchedulePanel(
                schedule: schedule, tasks: GameTasks(), onClose: () {}),
          ),
        ),
      ),
    ));
    expect(find.text('오후 8시'), findsOneWidget);
    expect(find.textContaining('꺼져 있습니다'), findsOneWidget);
    expect(find.text('사냥터 보내기'), findsNothing);
    await tester.tap(find.text('스케줄 켜기'));
    await tester.pump();
    expect(schedule.enabled.value, true);
    expect(find.textContaining('다음 실행'), findsOneWidget);
    expect(schedule.plan(GameTask.exchange).on, true);
    expect(find.text('1시간마다 확인'), findsNWidgets(2));
    expect(find.byKey(const ValueKey('hour-exchange')), findsNothing);
    await tester.tap(find.text('일일임무'));
    await tester.pump();
    expect(schedule.plan(GameTask.daily).on, true);
    await tester.tap(find.byKey(const ValueKey('hour-daily')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('오전 10시').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('minute-daily')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('01분').last);
    await tester.pumpAndSettle();
    expect(schedule.plan(GameTask.daily).minute, 10 * 60 + 1);
    expect(schedule.plan(GameTask.boss).minute, 20 * 60 + 52);
    if (shot != null) {
      await tester.runAsync(() async {
        final r = tester.renderObject<RenderRepaintBoundary>(
            find.byKey(const ValueKey('shot')));
        final png = await (await r.toImage())
            .toByteData(format: ui.ImageByteFormat.png);
        File('$shot/schedule.png').writeAsBytesSync(png!.buffer.asUint8List());
      });
    }
  });
}

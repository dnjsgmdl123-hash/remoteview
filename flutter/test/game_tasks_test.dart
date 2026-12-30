import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'dart:ui' as ui;
import 'package:flutter_hbb/desktop/widgets/game_task_panel.dart';
import 'package:flutter_hbb/models/game_tasks.dart';
import 'package:flutter_hbb/utils/game_screen.dart';
import 'package:flutter_test/flutter_test.dart';

/// 실제 게임 화면은 저장소에 넣지 않으므로 폴더를 알려 줄 때만 시험한다.
final _dir = Platform.environment['RV_GAME_FRAMES'];
final _skip = _dir == null ? 'RV_GAME_FRAMES 없음' : false;

Future<GameFrame> _load(String name) async {
  final f = Directory(_dir!)
      .listSync()
      .whereType<File>()
      .firstWhere((f) => f.path.endsWith('$name.png'));
  return GameFrame.decode(f.readAsBytesSync());
}

/// 누른 것에 따라 실제로 찍힌 화면을 돌려주는 가짜 게임.
class _FakeGame implements GameDevice {
  String state;
  final Map<String, String> frames;
  final Map<String, String> moves;
  final List<String> log = [];
  _FakeGame(this.state, this.frames, this.moves);

  void _act(String what) {
    log.add('$state:$what');
    state = moves['$state:$what'] ?? state;
  }

  @override
  Future<GameFrame> capture() {
    final now = state;
    // 저절로 닫히는 안내 창
    state = moves['$state:wait'] ?? state;
    return _load(frames[now]!);
  }

  @override
  Future<void> key(int usbHid) async => _act('key$usbHid');
  @override
  Future<void> click(double x, double y) async =>
      _act('click${x.round()},${(y / 6).round() * 6}');
  @override
  Future<void> drag(double x, double fromY, double toY) async =>
      _act(toY > fromY ? 'up' : 'down');
}

class _BlankGame implements GameDevice {
  int inputs = 0;
  @override
  Future<GameFrame> capture() async =>
      GameFrame(Uint8List(GameFrame.width * 540 * 4), 540);
  @override
  Future<void> key(int usbHid) async => inputs++;
  @override
  Future<void> click(double x, double y) async => inputs++;
  @override
  Future<void> drag(double x, double fromY, double toY) async => inputs++;
}

/// 실제 일일임무 화면 위에 고른 임무와 수락 개수만 바꿔 그리는 가짜 게임.
class _FakeDaily implements GameDevice {
  static const rows = [142, 183, 223, 264, 304, 345];
  final Uint8List base;
  final int height;
  final bool acceptWorks, selectWorks;
  final List<int> accepted = [];
  int? selected;
  bool closed = false;
  _FakeDaily(this.base, this.height,
      {this.acceptWorks = true, this.selectWorks = true});

  @override
  Future<GameFrame> capture() async {
    if (closed) return _load('3sgze4_193');
    final px = Uint8List.fromList(base);
    int at(int x, int y) => (y * GameFrame.width + x) * 4;
    // 고른 임무마다 설명이 다르다.
    if (selected case final row?) {
      for (var y = 100; y < 110; y++) {
        for (var x = 760; x < 768; x++) {
          px.fillRange(at(x + row * 12, y), at(x + row * 12, y) + 3, 0);
        }
      }
    }
    // 1~4 는 막대 그림, 5 는 바로 옆 5 를 그대로 옮긴다.
    final n = accepted.length;
    for (var y = 481; n > 0 && y < 498; y++) {
      for (var x = 355; x < 366; x++) {
        final bar = x >= 356 && x < 356 + n * 2 && y > 484 && y < 494;
        for (var c = 0; c < 3; c++) {
          px[at(x, y) + c] =
              n == 5 ? base[at(x + 15, y) + c] : (bar ? 230 : 80);
        }
      }
    }
    return GameFrame(px, height);
  }

  @override
  Future<void> key(int usbHid) async => fail('키를 누르면 안 된다');
  @override
  Future<void> drag(double x, double fromY, double toY) async {}
  @override
  Future<void> click(double x, double y) async {
    if (x == GameFrame.acceptButton.$1 && y == GameFrame.acceptButton.$2) {
      expect(accepted, isNot(contains(selected)), reason: '포기가 된다');
      if (acceptWorks) accepted.add(selected!);
    } else if (x == GameFrame.questX) {
      final row = rows.indexWhere((r) => (r - y).abs() <= 3);
      expect(row, isNonNegative, reason: '적합한 줄만 누른다: $y');
      if (selectWorks) selected = row;
    } else {
      expect((x, y), GameFrame.exitButton);
      closed = true;
    }
  }
}

Future<_FakeDaily> _daily(
    {bool acceptWorks = true, bool selectWorks = true}) async {
  final f = File('$_dir/user_daily.png');
  final image = (await (await ui.instantiateImageCodec(f.readAsBytesSync()))
          .getNextFrame())
      .image;
  final data = await image.toByteData();
  return _FakeDaily(data!.buffer.asUint8List(), image.height,
      acceptWorks: acceptWorks, selectWorks: selectWorks);
}

/// 탭 16개짜리 이벤트 목록. 끌면 [slip] 배만큼 더 미끄러진다.
class _FakeList implements GameDevice {
  static const top = 139, view = 281, pitch = 43, count = 16;
  // 13·14 는 '단련의 길 Ⅰ·Ⅱ' 처럼 끝만 다르다.
  static final _ink = () {
    final r = math.Random(7);
    final all = [
      for (var t = 0; t < count; t++)
        [for (var i = 0; i < 88; i++) r.nextInt(5) < 2]
    ];
    all[14] = [
      for (var i = 0; i < 88; i++) i % 22 < 19 ? all[13][i] : all[14][i]
    ];
    return all;
  }();
  final Uint8List base;
  final int height;
  final double slip;
  final Set<int> dots;
  final Set<int> opened = {};
  int offset = 90, selected = 0;
  bool closed = false;
  _FakeList(this.base, this.height, this.slip, this.dots);

  @override
  Future<GameFrame> capture() async {
    if (closed) return _load('3sgze4_193');
    final px = Uint8List.fromList(base);
    for (var y = top; y < top + view; y++) {
      final row = y - top + offset;
      final tab = row ~/ pitch, inTab = row % pitch;
      for (var x = 178; x < 320; x++) {
        // 탭마다 다른 글자 무늬
        final ink = x >= 204 &&
            x < 290 &&
            inTab >= 14 &&
            inTab < 30 &&
            _ink[tab][(inTab - 14) ~/ 4 * 22 + (x - 204) ~/ 4];
        var v = ink ? 200 : 45;
        if (tab == selected) v = 255 - v;
        final red = dots.contains(tab) &&
            x >= 309 &&
            x < 314 &&
            inTab >= 2 &&
            inTab < 7;
        final i = (y * GameFrame.width + x) * 4;
        px[i] = red ? 210 : v;
        px[i + 1] = red ? 60 : v;
        px[i + 2] = red ? 50 : v;
      }
    }
    return GameFrame(px, height);
  }

  @override
  Future<void> key(int usbHid) async => fail('키를 누르면 안 된다');
  @override
  Future<void> drag(double x, double fromY, double toY) async => offset =
      (offset + ((fromY - toY) * slip).round()).clamp(0, count * pitch - view);
  @override
  Future<void> click(double x, double y) async {
    if (x == GameFrame.eventClose.$1) {
      closed = true;
    } else {
      selected = (y.round() - top + offset) ~/ pitch;
      opened.add(selected);
    }
  }
}

Future<String> _run(GameDevice d, GameTask t) =>
    GameTaskRunner(d, isStopped: () => false, delay: (_) async {}).run(t);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('모르는 화면에서는 아무것도 누르지 않고 멈춘다', () async {
    final game = _BlankGame();
    final tasks = GameTasks(delay: (_) async {});
    await tasks.start(
        [GameTarget('1', 'PC', game)], {GameTask.exchange, GameTask.event});
    expect(game.inputs, 0);
    expect(tasks.running.value, false);
    expect(
        tasks.items.map((i) => i.status), everyElement(GameTaskStatus.failed));
    expect(tasks.items[1].message, contains('앞 기능'));
  });

  test('찍힌 화면을 모두 맞게 알아본다', () async {
    for (final f in Directory(_dir!).listSync().whereType<File>()) {
      final name = f.uri.pathSegments.last;
      final g = await GameFrame.decode(f.readAsBytesSync());
      final kind = [
        if (g.isMain) 'main',
        if (g.isEvent) 'event',
        if (g.isExchange) 'exchange',
        if (g.isReward) 'reward',
        if (g.isHunt) 'hunt',
        if (g.isQuest) 'quest'
      ];
      // ignore: avoid_print
      print(
          '$name $kind dot=${g.hasEventDot} sell=${g.isExchange && g.isSellTab} '
          'settle=${g.isExchange ? g.canSettle : '-'} '
          'tabs=${g.isEvent ? g.tabsWithDot : '-'} sel=${g.isEvent ? g.selectedTab : '-'} '
          'pass=${g.isEvent ? g.passReward : '-'} mission=${g.isEvent ? g.missionReward : '-'}');
      expect(kind.length, 1, reason: name);
      expect(g.canEnter, name == 'user_hunt.png', reason: name);
      expect(g.hasHuntIcon, ['user_town.png', 'user_field.png'].contains(name),
          reason: name);
      expect(g.hasFindEmpty, g.isMain && name != 'user_town.png', reason: name);
      expect(g.isDailyTab, name == 'user_daily.png', reason: name);
      // 메뉴를 펼쳐도 위쪽 아이콘은 그대로라 평소 화면으로도 보인다.
      expect(g.hasQuestIcon, name == 'user_menu.png', reason: name);
      // 확인 창은 그 화면에서만 알아봐야 한다.
      expect(g.isSettleConfirm, name == 'user_confirm.png', reason: name);
    }
  }, skip: _skip);

  // 193 에서 실제로 찍힌 화면
  const frames = {
    'main': 'is668e_193',
    'list': 'z1i1ep_193',
    'sell': 'j9eyyz_193',
    'top': '65a6hh_193',
    'pass': 'bca0y5_193',
    'popup': '3y7gbb_193',
    'passed': '7ifgvi_193',
    'low': 'rp5s78_193',
    'mission': '5ygmzj_193',
    'popup2': 'zsvd5y_193z',
    'done': 'd70ifb_193',
    'closed': '3sgze4_193',
  };

  test('레드닷이 없으면 아무것도 누르지 않는다', () async {
    // main 은 이벤트에만, closed 는 둘 다 레드닷이 없다.
    for (final (state, task) in [
      ('main', GameTask.exchange),
      ('closed', GameTask.exchange),
      ('closed', GameTask.event),
    ]) {
      final game = _FakeGame(state, frames, {});
      expect(await _run(game, task), contains('레드닷이 없어'));
      expect(game.log, isEmpty);
    }
  }, skip: _skip);

  test('거래소: 정산이 밝으면 누르고 나가기로 나온다', () async {
    final game = _FakeGame('main', {
      ...frames,
      'main': 'synth_f7dot',
      'bright': 'synth_bright',
      'confirm': 'user_confirm'
    }, {
      'main:key64': 'list',
      'list:click368,66': 'bright',
      'bright:click681,498': 'confirm',
      'confirm:click482,354': 'sell',
      'sell:click935,30': 'closed',
    });
    expect(await _run(game, GameTask.exchange), '정산을 받았습니다');
    expect(game.state, 'closed');
    expect(game.log, contains('confirm:click482,354'));
  }, skip: _skip);

  test('거래소: 정산할 것이 남으면 다시 정산하고 나온다', () async {
    final shots = {
      ...frames,
      'main': 'synth_f7dot',
      'bright': 'synth_bright',
      'confirm': 'user_confirm',
      'bright2': 'synth_bright',
      'confirm2': 'user_confirm'
    };
    const moves = {
      'main:key64': 'list',
      'list:click368,66': 'bright',
      'bright:click681,498': 'confirm',
      'confirm:click482,354': 'bright2',
      'bright2:click681,498': 'confirm2',
      'confirm2:click482,354': 'sell',
      'sell:click935,30': 'closed',
    };
    final game = _FakeGame('main', shots, moves);
    expect(await _run(game, GameTask.exchange), '정산을 2번 받았습니다');
    expect(game.state, 'closed');

    // 버튼이 늦게 어두워진 것뿐이면 다시 누르지 않는다.
    final slow = _FakeGame('main', shots, {...moves, 'bright2:wait': 'sell'});
    expect(await _run(slow, GameTask.exchange), '정산을 받았습니다');
    expect(slow.log, isNot(contains('bright2:click681,498')));

    // 끝없이 남아 있으면 멈춘다.
    final endless =
        _FakeGame('main', shots, {...moves, 'confirm:click482,354': 'bright'});
    await expectLater(
        _run(endless, GameTask.exchange), throwsA(isA<GameTaskException>()));
    expect(endless.log.where((l) => l == 'bright:click681,498').length, 5);
  }, skip: _skip);

  test('거래소: 확인 창이 뜨지 않으면 판매 정산을 누르지 않는다', () async {
    final game = _FakeGame('main', {
      ...frames,
      'main': 'synth_f7dot',
      'bright': 'synth_bright'
    }, {
      'main:key64': 'list',
      'list:click368,66': 'bright',
    });
    await expectLater(
        _run(game, GameTask.exchange), throwsA(isA<GameTaskException>()));
    expect(game.log.last, 'bright:click681,498');
  }, skip: _skip);

  test('거래소: 받을 것이 없으면 정산을 누르지 않고 닫는다', () async {
    final game = _FakeGame('main', {
      ...frames,
      'main': 'synth_f7dot'
    }, {
      'main:key64': 'list',
      'list:click368,66': 'sell',
      'sell:click935,30': 'closed',
    });
    expect(await _run(game, GameTask.exchange), '정산할 것이 없습니다');
    expect(game.log, ['main:key64', 'list:click368,66', 'sell:click935,30']);
  }, skip: _skip);

  test('사냥터: 입장한 뒤 빈 곳 찾기까지 누른다', () async {
    final game = _FakeGame('town', {
      'town': 'user_town',
      'hunt': 'user_hunt',
      'field': 'user_field'
    }, {
      'town:click90,42': 'hunt',
      'hunt:click849,492': 'field',
    });
    expect(await _run(game, GameTask.hunt), contains('빈 곳 찾기를 눌렀습니다'));
    expect(game.log,
        ['town:click90,42', 'hunt:click849,492', 'field:click89,108']);

    // 이미 들어와 있으면 움직이지 않는다.
    final inside = _FakeGame('field', {'field': 'user_field'}, {});
    expect(await _run(inside, GameTask.hunt), contains('이미 사냥터'));
    expect(inside.log, isEmpty);
  }, skip: _skip);

  test('일일임무: 적합 중 높은 것부터 5개를 수락하고 나온다', () async {
    final game = await _daily();
    expect(await _run(game, GameTask.daily), '일일임무를 5개 수락했습니다');
    expect(game.accepted, [5, 4, 3, 2, 1]);
    expect(game.closed, true);
  }, skip: _skip);

  test('일일임무: 메뉴와 일일 탭을 차례로 연다', () async {
    final game = _FakeGame('main', {
      'main': 'user_main2',
      'menu': 'user_menu',
      'quest': 'user_quest'
    }, {
      'main:click933,30': 'menu',
      'menu:click751,348': 'quest',
    });
    await expectLater(
        _run(game, GameTask.daily), throwsA(isA<GameTaskException>()));
    expect(game.log,
        ['main:click933,30', 'menu:click751,348', 'quest:click244,66']);
  }, skip: _skip);

  test('일일임무: 고르기나 수락이 먹히지 않으면 멈춘다', () async {
    final a = await _daily(selectWorks: false);
    await expectLater(
        _run(a, GameTask.daily), throwsA(isA<GameTaskException>()));
    expect(a.accepted, isEmpty);
    final b = await _daily(acceptWorks: false);
    await expectLater(
        _run(b, GameTask.daily), throwsA(isA<GameTaskException>()));
    expect(b.closed, false);
    // 이미 몇 개 수락한 상태면 건드리지 않는다.
    final c = await _daily();
    c.accepted.addAll([5, 4]);
    await expectLater(
        _run(c, GameTask.daily), throwsA(isA<GameTaskException>()));
    expect(c.accepted.length, 2);
    c.accepted.addAll([3, 2, 1]);
    expect(await _run(c, GameTask.daily), contains('이미 5개'));
  }, skip: _skip);

  test('이벤트: 목록이 얼마나 미끄러져도 레드닷을 빠뜨리지 않는다', () async {
    final f = Directory(_dir!)
        .listSync()
        .whereType<File>()
        .firstWhere((f) => f.path.endsWith('65a6hh_193.png'));
    final image = (await (await ui.instantiateImageCodec(f.readAsBytesSync()))
            .getNextFrame())
        .image;
    final base = (await image.toByteData())!.buffer.asUint8List();
    for (final slip in [0.4, 0.7, 1.0, 1.3, 1.5, 1.8, 2.2, 3.0, 3.5]) {
      for (final dots in [
        {3, 7},
        {0, 5, 6, 10, 15},
        {12, 13, 14, 15},
        <int>{}
      ]) {
        final game = _FakeList(base, image.height, slip, dots);
        await _run(game, GameTask.event);
        expect(game.opened, dots, reason: '미끄러짐 $slip');
        expect(game.closed, true);
      }
    }
  }, skip: _skip);

  test('실제 화면에서 목록이 움직인 거리를 잰다', () async {
    final a = await _load('7ifgvi_193');
    expect((await _load('rp5s78_193')).listShiftFrom(a), closeTo(113, 2));
    expect(a.listShiftFrom(a), 0);
    // 겹치는 탭이 거의 없으면 모른다고 해야 한다.
    expect((await _load('zayr4h_193')).listShiftFrom(await _load('65a6hh_193')),
        isNull);
  }, skip: _skip);

  test('이벤트: 두 탭의 무료 보상만 받고 닫는다', () async {
    final game = _FakeGame('main', frames, {
      'main:key63': 'top',
      'top:click248,288': 'pass',
      'pass:click591,288': 'popup',
      'popup:wait': 'passed',
      'passed:down': 'low',
      'low:click248,330': 'mission',
      'mission:click732,264': 'popup2',
      'popup2:wait': 'done',
      'done:click769,120': 'closed',
    });
    final message = await _run(game, GameTask.event);
    // ignore: avoid_print
    print(game.log);
    expect(message, '보상을 2번 받았습니다');
    expect(game.state, 'closed');
    expect(game.log.where((l) => l.contains('click')), [
      'top:click248,288',
      'pass:click591,288',
      'low:click248,330',
      'mission:click732,264',
      'done:click769,120',
    ]);
  }, skip: _skip);

  testWidgets('기능을 골라야 실행할 수 있고 진행 중에는 칸을 눌러 멈춘다', (tester) async {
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
    final tasks = GameTasks(delay: (_) async {});
    final game = _BlankGame();
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(fontFamily: 'KR'),
      home: Scaffold(
        body: RepaintBoundary(
          key: const ValueKey('shot'),
          child: Stack(children: [
            Positioned.fill(child: GameTaskShield(tasks: tasks, id: '1')),
            Positioned(
              top: 6,
              right: 12,
              child: GameTaskPanel(
                  tasks: tasks,
                  targets: () => [
                        GameTarget('1', '193', game),
                        GameTarget('2', '219', game)
                      ],
                  onClose: () {}),
            ),
          ]),
        ),
      ),
    ));
    ElevatedButton button() => tester.widget(find.byType(ElevatedButton));
    expect(button().onPressed, isNull);
    await tester.tap(find.text('이벤트 기능'));
    await tester.tap(find.text('219'));
    await tester.pump();
    expect(button().onPressed, isNotNull);
    await tester.tap(find.text('실행'));
    await tester.pumpAndSettle();
    expect(tasks.items.length, 1);
    expect(find.textContaining('평소 게임 화면이 아니라'), findsOneWidget);
    // 여러 번 실행해도 창 높이는 그대로고 새 기록이 보인다.
    final before = tester.getSize(find.byType(GameTaskPanel));
    for (var i = 0; i < 6; i++) {
      await tester.tap(find.text('실행'));
      await tester.pumpAndSettle();
    }
    expect(tasks.logs.length, 14);
    expect(tasks.logs.last.level, GameTaskLogLevel.error);
    expect(tasks.logs.last.clock, matches(r'^\d\d:\d\d:\d\d$'));
    expect(tester.getSize(find.byType(GameTaskPanel)), before);
    final list = tester.state<ScrollableState>(find
        .descendant(
            of: find.byType(GameTaskLogView), matching: find.byType(Scrollable))
        .first);
    expect(list.position.maxScrollExtent, greaterThan(0));
    expect(list.position.pixels, list.position.maxScrollExtent);
    if (shot != null) {
      await tester.runAsync(() async {
        final r = tester.renderObject<RenderRepaintBoundary>(
            find.byKey(const ValueKey('shot')));
        final png = await (await r.toImage())
            .toByteData(format: ui.ImageByteFormat.png);
        File('$shot/panel.png').writeAsBytesSync(png!.buffer.asUint8List());
      });
    }
    for (var i = 0; i < 160; i++) {
      await tasks.start([GameTarget('1', 'PC', game)], {GameTask.event});
    }
    expect(tasks.logs.length, GameTasks.maxLogs);
    await tester.pumpAndSettle();
    tasks.currentId.value = '1';
    await tester.pump();
    expect(find.textContaining('화면을 누르면 멈춥니다'), findsOneWidget);
  });
}

import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'dart:ui' as ui;
import 'package:flutter_hbb/desktop/widgets/game_task_panel.dart';
import 'package:flutter_hbb/models/game_dungeon.dart';
import 'package:flutter_hbb/models/game_schedule.dart';
import 'package:flutter_hbb/models/game_tasks.dart';
import 'package:flutter_hbb/utils/game_screen.dart';
import 'package:flutter_test/flutter_test.dart';

/// 실제 게임 화면은 저장소에 넣지 않으므로 폴더를 알려 줄 때만 시험한다.
final _dir = Platform.environment['RV_GAME_FRAMES'];
final _skip = _dir == null ? 'RV_GAME_FRAMES 없음' : false;

/// 화면은 바뀌지 않으므로 한 번 읽은 것을 다시 쓴다.
final _loaded = <String, Future<GameFrame>>{};
Future<GameFrame> _load(String name) =>
    _loaded.putIfAbsent(name, () => _read(name));

Future<GameFrame> _read(String name) async {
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
  @override
  Future<void> wheel(double x, double y, int notches) async =>
      _act(notches > 0 ? 'wheeldown' : 'wheelup');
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
  @override
  Future<void> wheel(double x, double y, int notches) async => inputs++;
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
  Future<void> wheel(double x, double y, int notches) async =>
      fail('휠을 굴리면 안 된다');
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
  Future<void> wheel(double x, double y, int notches) async =>
      fail('휠을 굴리면 안 된다');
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

Future<String> _run(GameDevice d, GameTask t,
        [DungeonChoice dungeon = DungeonChoice.initial]) =>
    GameTaskRunner(d,
            isStopped: () => false, delay: (_) async {}, dungeon: dungeon)
        .run(t);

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
        if (g.isQuest) 'quest',
        if (g.isBoss) 'boss',
        if (g.isWorldMap) 'map',
        if (g.isAutoSettings) 'settings',
        if (g.isDungeonList) 'dungeon',
        if (g.isPresets) 'presets',
        if (g.isBossResult) 'result'
      ];
      // ignore: avoid_print
      print(
          '$name $kind dot=${g.hasEventDot} sell=${g.isExchange && g.isSellTab} '
          'settle=${g.isExchange ? g.canSettle : '-'} '
          'tabs=${g.isEvent ? g.tabsWithDot : '-'} sel=${g.isEvent ? g.selectedTab : '-'} '
          'pass=${g.isEvent ? g.passReward : '-'} mission=${g.isEvent ? g.missionReward : '-'}');
      expect(kind.length, 1, reason: name);
      expect(g.canEnter, name == 'user_hunt.png', reason: name);
      // 마을 화면에 보스 표시만 얹은 것도 마을이다.
      final town = name == 'user_town.png' || name.contains('bossicon');
      final zone = name.contains('bossarea') ||
          name == 'user_bossin.png' ||
          name == 'user_bossmoved.png';
      final menu = name.startsWith('user_menu');
      // 아이콘은 마을과 사냥터에 모두 있다.
      const fields = [
        'user_field.png',
        'user_field50.png',
        'user_field50b.png',
        'user_field51.png',
        'user_autoon.png',
        'user_menu2.png'
      ];
      expect(g.hasHuntIcon, town || fields.contains(name), reason: name);
      expect(g.hasFindEmpty, g.isMain && !town && !zone, reason: name);
      expect(g.isBossZone, zone, reason: name);
      expect(g.bossIcon != null, zone || name.contains('bossicon'),
          reason: name);
      expect(g.canMoveToBoss, name == 'user_boss.png', reason: name);
      expect(g.canShrink, name == 'user_worldmap.png', reason: name);
      // 비슷한 '공격 제외 대상' 줄에 속으면 안 된다.
      expect(
          g.autoRangeRow,
          ['user_autoset.png', 'synth_autoset_off.png'].contains(name)
              ? 360
              : isNull,
          reason: name);
      expect(
          g.isAutoRangeOn,
          switch (name) {
            'user_autoset.png' => true,
            'synth_autoset_off.png' => false,
            _ => isNull
          },
          reason: name);
      // 전투 중의 일시정지 모양도 켜진 것이다. 켜진 것을 끄면 안 된다.
      if (name.contains('bossarea_off') ||
          town ||
          ['user_field.png', 'user_dungeon.png'].contains(name)) {
        expect(g.isAutoOn, false, reason: name);
      } else if (!menu) {
        expect(g.isAutoOn, isNot(false), reason: name);
      }
      expect(g.isDailyTab, name == 'user_daily.png', reason: name);
      // 메뉴를 펼쳐도 위쪽 아이콘은 그대로라 평소 화면으로도 보인다.
      expect(g.hasQuestIcon, menu, reason: name);
      expect(g.hasDungeonIcon, menu, reason: name);
      // 옛 화면들은 주간 비경 안이라 남은 시간이 나온다.
      expect(g.isInDungeon, g.hasFindEmpty && !fields.contains(name),
          reason: name);
      expect(
          g.presetInUse,
          switch (name) {
            'user_preset.png' => 3,
            'synth_preseta.png' => 0,
            _ => null
          },
          reason: name);
      expect(g.isEnterConfirm, name == 'user_dgconfirm.png', reason: name);
      expect(
          [
            for (var i = 0; i < 6; i++)
              if (g.isDungeonPicked(i)) i
          ],
          switch (name) {
            'user_dg15.png' => [0],
            'user_dg610.png' ||
            'user_dg8.png' ||
            'user_dgconfirm.png' ||
            'synth_dgmissing.png' ||
            'synth_dgshift.png' =>
              [1],
            _ => isEmpty
          },
          reason: name);
      if (g.isDungeonList) {
        // 이벤트 비경이 없으면 목록이 한 칸 위로 밀린다.
        final top = name == 'synth_dgshift.png' ? 123 : 183;
        for (var i = 0; i < 6; i++) {
          if (name == 'synth_dgmissing.png' && i == 3) {
            expect(g.dungeonRow(i), isNull, reason: '없는 줄');
            continue;
          }
          expect(g.dungeonRow(i)?.$2, closeTo(top + i * 60.2, 2),
              reason: '$name $i');
        }
      }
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

  const huntFrames = {
    'town': 'user_town',
    'hunt': 'user_hunt',
    'field': 'user_field',
    'preA': 'synth_preseta',
    'preD': 'user_preset',
    'fieldD': 'user_field',
    'off': 'synth_autoset_off',
    'on': 'user_autoset',
    'done': 'user_field',
  };
  const huntMoves = {
    'town:click90,42': 'hunt',
    'hunt:click849,492': 'field',
    'field:click789,486': 'preA',
    'preA:click838,372': 'preD',
    'preD:click870,324': 'fieldD',
    'fieldD:click822,486': 'off',
    'off:click909,360': 'on',
    'on:click820,486': 'done',
  };
  const huntLog = [
    'town:click90,42',
    'hunt:click849,492',
    'field:click789,486',
    'preA:click838,372',
    'preD:click870,324',
    'fieldD:click822,486',
    'off:click909,360',
    'on:click820,486',
    'done:click89,108',
  ];

  test('사냥터: 빈 곳 찾기를 누르고 자율 수행 범위를 사용으로 둔다', () async {
    final game = _FakeGame('town', huntFrames, huntMoves);
    final message = await _run(game, GameTask.hunt);
    expect(message, contains('빈 곳 찾기를 눌렀습니다'));
    expect(message, contains('프리셋 D 로 바꿨습니다'));
    expect(message, contains('사용으로 바꿨습니다'));
    expect(game.log, huntLog);

    // 이미 들어와 있으면 움직이지 않고, 이미 사용이면 바꾸지 않는다.
    final inside = _FakeGame('field', huntFrames, {
      'field:click789,486': 'preD',
      'preD:click870,324': 'fieldD',
      'fieldD:click822,486': 'on',
      'on:click820,486': 'done'
    });
    expect(await _run(inside, GameTask.hunt),
        allOf(contains('이미 사냥터'), contains('이미 프리셋 D'), contains('이미 사용')));
    expect(inside.log, [...inside.moves.keys, 'done:click89,108'],
        reason: '빈 곳 찾기는 늘 누른다');

    // 고르면 창이 저절로 닫혀도 다시 열어 확인한다.
    final closing = _FakeGame('field', {
      ...huntFrames,
      'closed': 'user_field'
    }, {
      ...huntMoves,
      'preA:click838,372': 'closed',
      'closed:click789,486': 'preD',
    });
    await _run(closing, GameTask.hunt);
    expect(closing.state, 'done');

    // 프리셋이 바뀌지 않으면 설정으로 넘어가지 않는다.
    final same = _FakeGame(
        'field', huntFrames, {...huntMoves, 'preA:click838,372': 'preA'});
    await expectLater(
        _run(same, GameTask.hunt), throwsA(isA<GameTaskException>()));
    expect(same.log.last, 'preA:click838,372');

    // 바뀌지 않으면 확인을 누르지 않고 멈춘다.
    final stuck = _FakeGame(
        'field', huntFrames, {...huntMoves, 'off:click909,360': 'off'});
    await expectLater(
        _run(stuck, GameTask.hunt), throwsA(isA<GameTaskException>()));
    expect(stuck.log.last, 'off:click909,360');
  }, skip: _skip);

  const dungeonFrames = {
    'field': 'user_field50b',
    'menu': 'user_menu2',
    'list': 'user_dgevent',
    'low': 'user_dg15',
    'high': 'user_dg610',
    'eight': 'user_dg8',
    'confirm': 'user_dgconfirm',
    'inside': 'user_dungeon',
    'range': 'user_autoset',
    'preset': 'user_preset',
  };
  const dungeonMoves = {
    'field:click933,30': 'menu',
    'menu:click797,348': 'list',
    'list:click97,246': 'high',
    'high:click240,210': 'eight',
    'eight:click890,492': 'confirm',
    'confirm:click545,330': 'inside',
  };

  test('일일비경: 고른 단계에 들어가 빈 곳 찾기까지 누른다', () async {
    final game = _FakeGame('field', dungeonFrames, {
      ...dungeonMoves,
      'inside:click789,486': 'preset',
      'preset:click870,324': 'inside',
      'inside:click822,486': 'range',
      'range:click820,486': 'inside',
    });
    expect(await _run(game, GameTask.dungeon),
        allOf(startsWith('[강화] 8단계에 들어갔습니다'), endsWith('빈 곳 찾기를 눌렀습니다')));
    expect(game.log, [
      ...dungeonMoves.keys,
      'inside:click789,486',
      'preset:click870,324',
      'inside:click822,486',
      'range:click820,486',
      'inside:click89,108'
    ]);

    // 이미 비경 안이면 떠나지 않는다.
    final inside = _FakeGame('inside', dungeonFrames, {});
    expect(await _run(inside, GameTask.dungeon), contains('이미 비경'));
    expect(inside.log, isEmpty);

    // 처음 골라진 단계는 다시 누르지 않는다.
    final first = _FakeGame('low', dungeonFrames, {});
    await expectLater(
        _run(first, GameTask.dungeon,
            const DungeonChoice(DungeonKind.enhance, 1)),
        throwsA(isA<GameTaskException>()));
    expect(first.log, ['low:click890,492']);
  }, skip: _skip);

  test('일일비경: 들어갈 수 없거나 골라지지 않으면 입장을 누르지 않는다', () async {
    final weak = _FakeGame('high', {
      ...dungeonFrames,
      'closed': 'user_field50b'
    }, {
      'high:click935,30': 'closed',
    });
    expect(
        await _run(weak, GameTask.dungeon,
            const DungeonChoice(DungeonKind.enhance, 10)),
        contains('전투력이 모자라'));
    expect(weak.log, ['high:click935,30']);

    // 지원을 골랐는데 강화가 열린 채면 멈춘다.
    final stuck = _FakeGame('high', dungeonFrames, {});
    await expectLater(
        _run(stuck, GameTask.dungeon,
            const DungeonChoice(DungeonKind.support, 7)),
        throwsA(isA<GameTaskException>()));
    expect(stuck.log, ['high:click97,366']);

    final same = _FakeGame('high', dungeonFrames, {});
    await expectLater(
        _run(same, GameTask.dungeon), throwsA(isA<GameTaskException>()));
    expect(same.log, ['high:click240,210']);
  }, skip: _skip);

  test('일일비경: 고른 것을 저장하고 전투력을 보여 준다', () async {
    var saved = '';
    DungeonSetting open() =>
        DungeonSetting(() => saved, (v) async => saved = v)..refresh();
    final setting = open();
    expect(setting.choice.value.label, '[강화] 8단계');
    expect(setting.choice.value.levelLabel(2), '8단계 전투력 490,000');
    expect(setting.choice.value.levelLabel(4), '10단계 전투력 695,000');
    await setting.set(setting.choice.value.withRow(0));
    expect(setting.choice.value.levelLabel(0), '1단계 전투력 38,500');
    expect(open().choice.value.label, '[강화] 3단계');
    await setting.set(setting.choice.value.withRow(5).withSlot(4));
    expect(open().choice.value.label, '[엽전] 10단계');
    expect(setting.choice.value.row, 5);
    expect(setting.choice.value.levelLabel(4), '10단계 전투력 695,000');
    expect(const DungeonChoice(DungeonKind.support, 7).levelLabel(1),
        '7단계 전투력 385,000');
    for (final broken in ['x:3', 'coin:11', 'coin', ':']) {
      expect(DungeonChoice.decode(broken).label, '[강화] 8단계');
    }
  });

  const bossFrames = {
    'town': 'synth_bossicon',
    'boss': 'user_boss',
    'map': 'user_worldmap',
    'zone': 'synth_bossarea_off',
    'preD': 'user_preset',
    'preA': 'synth_preseta',
    'zoneA': 'synth_bossarea_off',
    'top': 'synth_autoset_top',
    'range': 'user_autoset',
    'off': 'synth_autoset_off',
    'zone2': 'synth_bossarea_off',
    'auto': 'user_bossin',
    'moved': 'user_bossmoved',
  };
  const bossMoves = {
    'town:click27,426': 'boss',
    'boss:click840,486': 'map',
    'map:click835,486': 'zone',
    'zone:click789,486': 'preD',
    'preD:click746,348': 'preA',
    'preA:click870,324': 'zoneA',
    'zoneA:click822,486': 'top',
    'top:wheeldown': 'range',
    'range:click853,360': 'off',
    'off:click820,486': 'zone2',
    'zone2:click854,486': 'auto',
    'auto:click80,396': 'moved',
  };

  test('보스존: 이동해 범위를 끄고 AUTO를 켠다', () async {
    final game = _FakeGame('town', bossFrames, bossMoves);
    final message = await _run(game, GameTask.boss);
    expect(message, contains('보스존으로 이동했습니다'));
    expect(message, contains('프리셋 A 로 바꿨습니다'));
    expect(message, contains('AUTO를 켰습니다'));
    expect(message, contains('8시 방향으로 옮겼습니다'));
    expect(game.log, bossMoves.keys);
    expect(game.state, 'moved');

    // 먼 곳으로 못 가면 가까운 곳을 누르고, 그래도 안 되면 남기고 끝낸다.
    final near = _FakeGame('town', bossFrames, {
      ...bossMoves,
      'auto:click80,396': 'auto',
      'auto:click200,360': 'moved',
    });
    expect(await _run(near, GameTask.boss), contains('8시 방향으로 옮겼습니다'));
    final wall = _FakeGame(
        'town', bossFrames, {...bossMoves, 'auto:click80,396': 'auto'});
    expect(await _run(wall, GameTask.boss), contains('옮기지 못했습니다'));
    expect(wall.log.skip(wall.log.length - 3),
        ['auto:click80,396', 'auto:click200,360', 'auto:click280,330']);

    // 다른 표시가 아래에 있어 보스 표시가 위로 밀려도 찾는다.
    final high = _FakeGame(
        'town', {...bossFrames, 'town': 'synth_bossicon2'}, bossMoves);
    await expectLater(
        _run(high, GameTask.boss), throwsA(isA<GameTaskException>()));
    expect(high.log, ['town:click27,390']);
  }, skip: _skip);

  test('보스존: 이미 된 것은 다시 누르지 않는다', () async {
    final game = _FakeGame('zone', {
      ...bossFrames,
      'zone': 'user_bossarea',
      'top': 'synth_autoset_off',
      'zone2': 'user_bossarea'
    }, {
      'zone:click789,486': 'preA',
      'preA:click870,324': 'zoneA',
      'zoneA:click822,486': 'top',
      'top:click820,486': 'zone2',
    });
    final message = await _run(game, GameTask.boss);
    expect(message, contains('AUTO는 이미 켜져'));
    expect(game.log, game.moves.keys);
  }, skip: _skip);

  test('보스존: 표시가 없거나 화면이 다르면 더 누르지 않는다', () async {
    final none = _FakeGame('town', {'town': 'user_town'}, {});
    expect(await _run(none, GameTask.boss), contains('보스 표시가 없어'));
    expect(none.log, isEmpty);

    // 도착하지 않으면 설정을 건드리지 않는다.
    final stuck = _FakeGame(
        'town', bossFrames, {...bossMoves, 'map:click835,486': 'map'});
    await expectLater(
        _run(stuck, GameTask.boss), throwsA(isA<GameTaskException>()));
    expect(stuck.log.last, 'map:click835,486');

    // 줄을 찾지 못하면 위아래로 찾아보기만 하고 멈춘다.
    final lost =
        _FakeGame('zone', bossFrames, {...bossMoves, 'top:wheeldown': 'top'});
    await expectLater(
        _run(lost, GameTask.boss), throwsA(isA<GameTaskException>()));
    expect(
        lost.log.where((l) => l.contains('click')).last, 'zoneA:click822,486');
    expect(lost.log, contains('top:wheelup'));
  }, skip: _skip);

  /// 저장하지 않는 스케줄. [on] 만 체크해 켜 둔다.
  Future<GameSchedule> schedule(Map<GameTask, int> on) async {
    var saved = '';
    final early = DateTime(2026, 12, 31);
    final schedule = GameSchedule(() => saved, (v) async => saved = v);
    for (final task in GameSchedule.tasks) {
      await schedule.setPlan(task,
          on: on.containsKey(task), minute: on[task], now: early);
    }
    await schedule.setEnabled(true, now: early);
    return schedule;
  }

  test('스케줄: 비경이 끝나 마을에 있으면 사냥터로 보낸다', () async {
    final game = _FakeGame('start', {
      ...dungeonFrames,
      ...huntFrames,
      'start': 'user_field50b',
    }, {
      ...dungeonMoves,
      ...huntMoves,
      'start:click933,30': 'menu',
      'inside:click789,486': 'preset',
      'preset:click870,324': 'inside',
      'inside:click822,486': 'range',
      'range:click820,486': 'inside',
    });
    final plan = await schedule({GameTask.dungeon: 9 * 60});
    final tasks = GameTasks(delay: (_) async {});
    Future<void> at(int minute) => plan.tick(tasks,
        DateTime(2027, 1, 1, 9, minute), () => [GameTarget('1', 'A', game)]);
    await at(0);
    expect(game.state, 'inside');
    game.log.clear();
    for (var i = 1; i < 5; i++) {
      await at(i);
    }
    expect(game.log, isEmpty, reason: '아직 비경 안이다');
    // 모르는 창이 떠 있으면 누르지 않고 기다린다.
    game.state = 'hunt';
    for (var i = 5; i < 20; i++) {
      await at(i);
    }
    expect(game.log, isEmpty);
    expect(tasks.logs.where((l) => l.text.contains('기다립니다')), hasLength(1));
    game.state = 'town';
    await at(20);
    expect(game.log, huntLog);
    // 한 번 보낸 뒤에는 마을에 있어도 다시 보내지 않는다.
    game.state = 'town';
    await at(30);
    expect(game.log, huntLog);
  }, skip: _skip);

  test('스케줄: 보스 중에는 레드닷을 보지 않고, 끝나면 사냥터로 보낸다', () async {
    final game = _FakeGame('town', bossFrames, bossMoves);
    final plan =
        await schedule({GameTask.boss: 20 * 60 + 52, GameTask.exchange: 0});
    final tasks = GameTasks(delay: (_) async {});
    Future<List<GameTask>> at(int hour, int minute, _FakeGame game) async {
      final before = tasks.logs.length;
      await plan.tick(tasks, DateTime(2027, 1, 1, hour, minute),
          () => [GameTarget('1', 'A', game)]);
      return tasks.logs.length == before
          ? []
          : [for (final i in tasks.items) i.task];
    }

    expect(await at(20, 52, game), [GameTask.boss]);
    expect(game.state, 'moved');
    expect(await at(21, 0, game), isEmpty, reason: '보스존에서는 창을 열지 않는다');
    final back = _FakeGame('town', huntFrames, huntMoves);
    expect(await at(21, 5, back), [GameTask.hunt]);
    expect(back.log, huntLog);
    expect(await at(21, 6, back), [GameTask.exchange]);
    expect(await at(21, 7, back), isEmpty);
    expect(await at(22, 0, back), [GameTask.exchange]);
  }, skip: _skip);

  test('스케줄: 보스가 끝나는 21:06 에 화면을 눌러 나와 사냥터로 보낸다', () async {
    Future<(_FakeGame, GameTasks)> play(
        Map<String, String> end, List<int> minutes,
        [void Function(_FakeGame game, int minute)? before]) async {
      final game = _FakeGame('town', {
        ...bossFrames,
        ...huntFrames,
        'town': 'synth_bossicon',
        'end': 'user_bossresult'
      }, {
        ...bossMoves,
        ...huntMoves,
        ...end
      });
      final plan = await schedule({GameTask.boss: 20 * 60 + 52});
      final tasks = GameTasks(delay: (_) async {});
      await plan.tick(tasks, DateTime(2027, 1, 1, 20, 52),
          () => [GameTarget('1', 'A', game)]);
      expect(game.state, 'moved');
      game.log.clear();
      for (final minute in minutes) {
        before?.call(game, minute);
        await plan.tick(tasks, DateTime(2027, 1, 1, 21, minute),
            () => [GameTarget('1', 'A', game)]);
      }
      return (game, tasks);
    }

    const click = 'click479,372';
    const left = 'click400,372', right = 'click560,372';
    const leave = {
      'moved:$click': 'end',
      'end:$click': 'town',
      'end:$left': 'town'
    };
    // 가운데, 왼쪽, 오른쪽을 번갈아 누른다.
    final sixty = [
      for (var i = 0; i < 20; i++)
        for (final at in [click, left, right]) 'moved:$at'
    ];
    final (early, _) = await play(leave, [0, 3, 5]);
    expect(early.log, isEmpty, reason: '아직 보스 시간이다');
    final (game, _) = await play(leave, [5, 6, 7, 8]);
    expect(game.log, ['moved:$click', 'end:$left', ...huntLog]);

    // 나가지지 않으면 1분마다 여섯 번씩, 열 번까지 다시 누른다.
    final tries = [for (var m = 6; m < 18; m++) m];
    final (stuck, tasks) = await play({}, tries);
    expect(stuck.log, sixty);
    expect(tasks.items.single.message, contains('마을로 나오지 않아'));

    // 그 뒤에 저절로 마을로 가면 사냥터로 보낸다.
    final (late, _) = await play({}, [...tries, 20], (game, minute) {
      if (minute == 20) game.state = 'town';
    });
    expect(late.log, [...sixty, ...huntLog]);

    // 결과가 일찍 뜨면 21:06 을 기다리지 않는다.
    final (soon, _) = await play(leave, [2, 3], (game, minute) {
      if (minute == 3) game.state = 'end';
    });
    expect(soon.log, ['end:$click', ...huntLog]);

    // 아는 창이 열려 있으면 누르지 않는다.
    final window = _FakeGame('hunt', huntFrames, huntMoves);
    await expectLater(
        GameTaskRunner(window,
                isStopped: () => false, delay: (_) async {}, leaveBoss: true)
            .run(GameTask.hunt),
        throwsA(isA<GameTaskException>()));
    expect(window.log, isEmpty);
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
    // 창이 높으면 모두 보이고, 일일비경의 종류와 단계를 고를 수 있다.
    tester.view.physicalSize = const Size(800, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpAndSettle();
    expect(find.text('8단계 전투력 490,000').hitTestable(), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('dungeon-row')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('[강화] 1-5단계').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('dungeon-level')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('5단계 전투력 280,000').last);
    await tester.pumpAndSettle();
    expect(tasks.dungeon.choice.value.label, '[강화] 5단계');
    await tasks.dungeon.set(const DungeonChoice(DungeonKind.enhance, 10));
    await tester.pumpAndSettle();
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

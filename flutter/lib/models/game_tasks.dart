import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/utils/game_screen.dart';
import 'package:get/get.dart';
import 'package:path/path.dart' as p;

enum GameTask {
  exchange('거래소', '레드닷이 있으면 열어 판매 대금을 정산합니다'),
  event('이벤트', '레드닷이 있으면 열어 무료 보상을 받습니다'),
  daily('일일임무', '수락 전투력이 높은 순으로 적합한 임무를 5개 수락합니다'),
  hunt('사냥터 보내기', '사냥터에 입장해 빈 곳 찾기를 누릅니다');

  final String label;
  final String description;
  const GameTask(this.label, this.description);
}

/// 게임 PC 한 대. 자리는 [GameFrame] 기준이다.
abstract class GameDevice {
  Future<GameFrame> capture();
  Future<void> key(int usbHid);
  Future<void> click(double x, double y);
  Future<void> drag(double x, double fromY, double toY);
}

/// 더 진행하면 안 되는 상황. [message] 를 그대로 보여 준다.
class GameTaskException implements Exception {
  final String message;
  const GameTaskException(this.message);
  @override
  String toString() => message;
}

class GameTaskStopped extends GameTaskException {
  const GameTaskStopped() : super('중지했습니다');
}

const int _kHidF6 = 0x3F;
const int _kHidF7 = 0x40;

/// 한 대에서 기능을 처음부터 끝까지 한 번 한다.
///
/// 누르기 전마다 화면을 다시 받아 확인하고, 예상과 다르면 더 누르지 않는다.
class GameTaskRunner {
  final GameDevice device;
  final bool Function() isStopped;
  final Future<void> Function(Duration) _delay;

  /// 누르기 직전마다 무엇을 하는지 알린다.
  final void Function(String step)? onStep;

  GameTaskRunner(this.device,
      {required this.isStopped,
      Future<void> Function(Duration)? delay,
      this.onStep})
      : _delay = delay ?? Future.delayed;

  Future<String> run(GameTask task) => switch (task) {
        GameTask.exchange => _exchange(),
        GameTask.event => _event(),
        GameTask.daily => _daily(),
        GameTask.hunt => _hunt(),
      };

  void _check() {
    if (isStopped()) throw const GameTaskStopped();
  }

  Future<GameFrame> _look([int waitMs = 0]) async {
    _check();
    if (waitMs > 0) await _delay(Duration(milliseconds: waitMs));
    _check();
    final frame = await device.capture();
    _check();
    return frame;
  }

  Future<void> _click((double, double) at) async {
    _check();
    await device.click(at.$1, at.$2);
  }

  /// [ok] 인 화면이 나올 때까지 기다린다.
  Future<GameFrame> _until(bool Function(GameFrame) ok, String otherwise,
      {int tries = 6}) async {
    for (var i = 0; i < tries; i++) {
      final frame = await _look(1000);
      if (ok(frame)) return frame;
    }
    throw GameTaskException(otherwise);
  }

  static const _maxSettles = 5;

  Future<String> _exchange() async {
    var frame = await _look();
    if (!frame.isExchange) {
      if (!frame.isMain) {
        throw const GameTaskException('평소 게임 화면이 아니라 시작하지 않았습니다');
      }
      if (!frame.hasExchangeDot) return '레드닷이 없어 실행하지 않았습니다';
      onStep?.call('F7로 거래소를 엽니다');
      await device.key(_kHidF7);
      frame = await _until((f) => f.isExchange, '거래소가 열리지 않아 멈췄습니다');
    }
    if (frame.isSettleConfirm) {
      throw const GameTaskException('판매 정산 확인 창이 이미 열려 있어 시작하지 않았습니다');
    }
    if (!frame.isSellTab) {
      onStep?.call('판매 등록을 누릅니다');
      await _click(GameFrame.sellTab);
      frame = await _until((f) => f.isSellTab, '판매 등록 화면으로 넘어가지 않아 멈췄습니다');
    }
    if (frame.canSettle == null) {
      throw const GameTaskException('모두 정산 버튼을 찾지 못해 멈췄습니다');
    }
    var count = 0;
    // 정산하는 사이 또 팔렸으면 버튼이 다시 밝다. 어두워질 때까지 한다.
    while (frame.canSettle == true) {
      if (count == _maxSettles) {
        throw const GameTaskException('여러 번 정산해도 남아 있어 멈췄습니다. 화면을 확인해 주세요');
      }
      onStep?.call(count == 0 ? '모두 정산을 누릅니다' : '정산할 것이 남아 다시 누릅니다');
      await _click(GameFrame.settleButton);
      await _until((f) => f.isSettleConfirm, '판매 정산 확인 창이 뜨지 않아 멈췄습니다');
      onStep?.call('판매 정산을 누릅니다');
      await _click(GameFrame.confirmButton);
      frame = await _until((f) => f.isSellTab && f.canSettle != null,
          '판매 정산을 눌렀지만 끝났는지 알 수 없습니다. 화면을 확인해 주세요',
          tries: 10);
      count++;
      // 버튼이 늦게 어두워질 수 있으니 잠시 지켜본 뒤 남았다고 본다.
      for (var i = 0; i < 3 && frame.canSettle != false; i++) {
        frame = await _until((f) => f.isSellTab && f.canSettle != null,
            '정산한 뒤 처음 보는 화면이 나와 멈췄습니다');
      }
    }
    onStep?.call(count > 0 ? '거래소에서 나갑니다' : '정산할 것이 없어 나갑니다');
    await _click(GameFrame.exitButton);
    await _until((f) => f.isMain, '거래소가 닫히지 않았습니다. 화면을 확인해 주세요');
    return count == 0
        ? '정산할 것이 없습니다'
        : count == 1
            ? '정산을 받았습니다'
            : '정산을 $count번 받았습니다';
  }

  Future<String> _daily() async {
    var frame = await _look();
    if (!frame.isQuest) {
      if (!frame.hasQuestIcon) {
        if (!frame.isMain) {
          throw const GameTaskException('평소 게임 화면이 아니라 시작하지 않았습니다');
        }
        onStep?.call('메뉴를 엽니다');
        await _click(GameFrame.menuButton);
        await _until((f) => f.hasQuestIcon, '메뉴에서 임무를 찾지 못해 멈췄습니다');
      }
      onStep?.call('임무를 누릅니다');
      await _click(GameFrame.questIcon);
      frame = await _until((f) => f.isQuest, '임무 창이 열리지 않아 멈췄습니다');
    }
    if (!frame.isDailyTab) {
      onStep?.call('일일 탭을 누릅니다');
      await _click(GameFrame.dailyTab);
      await _until((f) => f.isDailyTab, '일일 탭으로 넘어가지 않아 멈췄습니다');
      // 목록이 다 그려진 뒤에 읽는다.
      frame = await _look(1000);
    }
    final String result;
    if (frame.isQuestCountFull) {
      result = '오늘 임무를 이미 5개 수락했습니다';
    } else if (!frame.isQuestCountZero) {
      // 이미 수락한 임무를 다시 누르면 포기가 될 수 있다.
      throw const GameTaskException('이미 수락한 임무가 있어 멈췄습니다. 남은 것은 직접 수락해 주세요');
    } else {
      final count = await _acceptQuests(frame);
      result = count == 0 ? '수락할 수 있는 임무가 없습니다' : '일일임무를 $count개 수락했습니다';
    }
    onStep?.call('임무 창에서 나갑니다');
    await _click(GameFrame.exitButton);
    await _until((f) => f.isMain, '임무 창이 닫히지 않았습니다. 화면을 확인해 주세요');
    return result;
  }

  /// 아래로 갈수록 수락 전투력이 높다. 적합한 줄 중 맨 아래부터 하나씩 수락한다.
  Future<int> _acceptQuests(GameFrame frame) async {
    final accepted = <GameFrame>[];
    while (accepted.length < 5) {
      final before = frame;
      final picked = await _pickQuest(frame, accepted);
      if (picked == null) break;
      if (!picked.isSameQuestCount(before)) {
        throw const GameTaskException('수락한 개수가 저절로 바뀌어 멈췄습니다');
      }
      onStep?.call('${accepted.length + 1}번째 임무를 수락합니다');
      await _click(GameFrame.acceptButton);
      frame = await _until((f) => f.isDailyTab && !f.isSameQuestCount(picked),
          '수락을 눌렀지만 개수가 늘지 않아 멈췄습니다. 화면을 확인해 주세요');
      // 전에 나왔던 숫자로 돌아가면 수락이 아니라 포기된 것이다.
      if (accepted.any(frame.isSameQuestCount)) {
        throw const GameTaskException('수락한 개수가 줄어 멈췄습니다. 화면을 확인해 주세요');
      }
      accepted.add(picked);
      if (frame.isQuestCountFull) break;
      frame = await _look(800);
    }
    return accepted.length;
  }

  /// 아직 수락하지 않은 가장 어려운 적합 임무를 고른 화면. 없으면 null.
  Future<GameFrame?> _pickQuest(
      GameFrame frame, List<GameFrame> accepted) async {
    // 적합과 도전의 경계가 보일 때까지 내린다. 끝까지 적합이면 맨 아래가 경계다.
    for (var i = 0; i < 20; i++) {
      final rows = frame.suitableQuests;
      if (frame.hasHarderQuestBelow(rows.isEmpty ? 128 : rows.last)) break;
      final next = await _scrollQuests(up: false);
      final end = next.isSameQuestList(frame);
      frame = next;
      if (end) break;
    }
    var shown = frame;
    for (var i = 0; i < 20; i++) {
      for (final y in frame.suitableQuests.reversed) {
        await _click((GameFrame.questX, y.toDouble()));
        final picked = await _look(700);
        if (!picked.isDailyTab) {
          throw const GameTaskException('임무를 고르다 처음 보는 화면이 나와 멈췄습니다');
        }
        // 설명에 열린 임무로 확인하므로 같은 임무를 두 번 수락하지 않는다.
        if (!accepted.any(picked.isSameQuest)) {
          // 누른 것이 먹히지 않았으면 원래 열려 있던 엉뚱한 임무를 수락하게 된다.
          if (picked.isSameQuest(shown)) {
            throw const GameTaskException('임무가 골라지지 않아 멈췄습니다');
          }
          return picked;
        }
        shown = picked;
      }
      final next = await _scrollQuests(up: true);
      if (next.isSameQuestList(frame)) return null;
      frame = next;
    }
    return null;
  }

  Future<GameFrame> _scrollQuests({required bool up}) async {
    _check();
    await device.drag(GameFrame.questX, up ? 200 : 400, up ? 400 : 200);
    final frame = await _look(1200);
    if (!frame.isDailyTab) {
      throw const GameTaskException('임무 창이 닫혀 멈췄습니다');
    }
    return frame;
  }

  Future<String> _hunt() async {
    var frame = await _look();
    if (!frame.isHunt) {
      if (!frame.isMain) {
        throw const GameTaskException('평소 게임 화면이 아니라 시작하지 않았습니다');
      }
      if (frame.hasFindEmpty) return '이미 사냥터에 있어 이동하지 않았습니다';
      if (!frame.hasHuntIcon) {
        throw const GameTaskException('미니맵에서 사냥터 아이콘을 찾지 못했습니다');
      }
      onStep?.call('사냥터 아이콘을 누릅니다');
      await _click(GameFrame.huntIcon);
      frame = await _until((f) => f.isHunt, '사냥터 창이 열리지 않아 멈췄습니다');
    }
    // 사냥터 단계는 게임이 골라 둔 것을 그대로 쓴다.
    if (!frame.canEnter) {
      frame = await _until((f) => f.canEnter, '입장 버튼을 누를 수 없어 멈췄습니다');
    }
    onStep?.call('입장을 누릅니다');
    await _click(GameFrame.enterButton);
    // 이동하는 동안 로딩 화면이 나오므로 넉넉히 기다린다.
    await _until((f) => f.hasFindEmpty, '사냥터에 들어갔는지 알 수 없어 멈췄습니다', tries: 30);
    onStep?.call('빈 곳 찾기를 누릅니다');
    await _click(GameFrame.findEmptyButton);
    return '사냥터에 들어가 빈 곳 찾기를 눌렀습니다';
  }

  Future<String> _event() async {
    var frame = await _look();
    if (!frame.isEvent) {
      if (!frame.isMain) {
        throw const GameTaskException('평소 게임 화면이 아니라 시작하지 않았습니다');
      }
      if (!frame.hasEventDot) return '레드닷이 없어 실행하지 않았습니다';
      onStep?.call('F6으로 이벤트 창을 엽니다');
      await device.key(_kHidF6);
      frame = await _until((f) => f.isEvent, '이벤트 창이 열리지 않아 멈췄습니다');
    }
    frame = await _tabsToTop(frame);

    // 화면의 세로 자리 + offset = 목록에서의 자리. 이름이 비슷한 탭이 있어
    // 이미 본 탭은 자리로 구분한다.
    var offset = 0;
    final skipped = <int>[];
    var received = 0;
    for (var step = 0; step < 60; step++) {
      final tab = frame.tabsWithDot.firstWhereOrNull(
          (y) => !skipped.any((at) => (y + offset - at).abs() < 20));
      if (tab == null) {
        onStep?.call('보이는 탭을 확인했습니다. 목록을 조금 내립니다');
        final next = await _nextTabs(frame);
        if (next == null) break;
        frame = next.$1;
        offset += next.$2;
        continue;
      }
      final at = tab + offset;
      onStep?.call('레드닷이 붙은 탭을 엽니다');
      await _click((GameFrame.tabX.toDouble(), tab.toDouble()));
      frame = await _until((f) {
        final selected = f.selectedTab;
        return f.isEvent && selected != null && (selected - tab).abs() < 16;
      }, '이벤트 탭이 열리지 않아 멈췄습니다');
      final (after, count) = await _receive(frame);
      // 탭을 열거나 보상을 받으면 목록이 조금 움직일 수 있다.
      offset = at - (after.selectedTab ?? frame.selectedTab ?? tab);
      frame = after;
      received += count;
      // 처음 보는 화면이거나 받고도 점이 남으면 다시 들어가지 않는다.
      if (frame.tabsWithDot.any((y) => (y + offset - at).abs() < 20)) {
        skipped.add(at);
      }
    }
    onStep?.call('이벤트 창을 닫습니다');
    await _click(GameFrame.eventClose);
    await _until((f) => f.isMain, '이벤트 창이 닫히지 않았습니다. 화면을 확인해 주세요');
    return [
      received > 0 ? '보상을 $received번 받았습니다' : '받은 것이 없습니다',
      if (skipped.isNotEmpty) '직접 확인할 탭이 ${skipped.length}개 있습니다',
    ].join(' · ');
  }

  /// 열린 탭에서 받을 수 있는 무료 보상을 누른다.
  Future<(GameFrame, int)> _receive(GameFrame frame) async {
    var count = 0;
    (double, double)? last;
    while (count < 10) {
      final target = frame.passReward ?? frame.missionReward;
      // 같은 자리가 그대로면 받아지지 않은 것이다.
      if (target == null || target == last) {
        if (target != null) count--;
        break;
      }
      onStep?.call('무료 보상을 누릅니다');
      await _click(target);
      last = target;
      count++;
      // '보상받기' 안내는 몇 초 뒤 저절로 닫힌다.
      frame = await _until((f) => f.isEvent, '보상을 누른 뒤 처음 보는 화면이 나와 멈췄습니다',
          tries: 10);
    }
    return (frame, count);
  }

  Future<GameFrame> _dragTabs(double from, double to) async {
    _check();
    await device.drag(GameFrame.tabX.toDouble(), from, to);
    final frame = await _look(1000);
    if (!frame.isEvent) {
      throw const GameTaskException('이벤트 창이 닫혀 멈췄습니다');
    }
    return frame;
  }

  /// 탭 세 칸쯤 내린 화면과 내려온 거리. 더 내려가지 않으면 null.
  ///
  /// 앞 화면과 겹치는 탭이 없을 만큼 밀렸으면 그 사이의 레드닷을 놓치므로,
  /// 겹칠 때까지 되돌아온다.
  Future<(GameFrame, int)?> _nextTabs(GameFrame before) async {
    var frame = await _dragTabs(380, 250);
    if (frame.isSameList(before)) {
      // 끌기가 한 번 먹히지 않은 것일 수 있어 다시 해 본다.
      frame = await _dragTabs(380, 250);
      if (frame.isSameList(before)) return null;
    }
    for (var i = 0; i < 10; i++) {
      final shift = frame.listShiftFrom(before);
      if (shift != null) return (frame, shift);
      onStep?.call('목록이 많이 내려가 조금 올립니다');
      frame = await _dragTabs(250, 300);
    }
    throw const GameTaskException('이벤트 목록을 차례로 확인하지 못해 멈췄습니다');
  }

  Future<GameFrame> _tabsToTop(GameFrame frame) async {
    var same = 0;
    for (var i = 0; i < 12 && same < 2; i++) {
      final next = await _dragTabs(178, 409);
      same = next.isSameList(frame) ? same + 1 : 0;
      frame = next;
    }
    return frame;
  }
}

/// 연결된 원격 PC.
class RemoteGameDevice implements GameDevice {
  final FFI ffi;
  RemoteGameDevice(this.ffi);

  void _ensureUsable() {
    if (ffi.closed || ffi.ffiModel.pi.isSet.isFalse) {
      throw const GameTaskException('연결이 끊겨 멈췄습니다');
    }
    if (!ffi.ffiModel.keyboard || ffi.ffiModel.viewOnly) {
      throw const GameTaskException('보기 전용이라 조종할 수 없습니다');
    }
  }

  @override
  Future<GameFrame> capture() async {
    _ensureUsable();
    final display = ffi.ffiModel.pi.currentDisplay;
    if (display == kAllDisplayValue) {
      throw const GameTaskException('모니터를 하나만 골라 주세요');
    }
    if (ffi.ffiModel.screenshotWaiter != null) {
      throw const GameTaskException('다른 캡처가 진행 중입니다');
    }
    final waiter = ffi.ffiModel.screenshotWaiter = Completer<String>();
    final File file;
    try {
      await bind.sessionTakeScreenshot(
          sessionId: ffi.sessionId, display: display);
      final error = await waiter.future.timeout(const Duration(seconds: 15));
      if (error.isNotEmpty) {
        throw const GameTaskException('이 PC의 화면을 읽지 못했습니다');
      }
      file = File(p.join(Directory.systemTemp.path,
          'remoteview_${ffi.sessionId}_${DateTime.now().microsecondsSinceEpoch}.png'));
      final saved = await bind.sessionHandleScreenshot(
          sessionId: ffi.sessionId, action: '0:${file.path}');
      if (saved.isNotEmpty) {
        throw const GameTaskException('이 PC의 화면을 읽지 못했습니다');
      }
    } on TimeoutException {
      throw const GameTaskException('이 PC에서 화면이 오지 않습니다');
    } finally {
      ffi.ffiModel.screenshotWaiter = null;
    }
    try {
      return await GameFrame.decode(await file.readAsBytes());
    } finally {
      try {
        await file.delete();
      } catch (e) {
        debugPrint('Failed to delete the captured screen: $e');
      }
    }
  }

  @override
  Future<void> key(int usbHid) async {
    _ensureUsable();
    ffi.inputModel.newKeyboardMode('', usbHid, true, false);
    await Future.delayed(const Duration(milliseconds: 80));
    ffi.inputModel.newKeyboardMode('', usbHid, false, false);
  }

  Future<void> _mouse(String type,
      {double x = 0, double y = 0, bool left = true}) {
    _ensureUsable();
    var px = 0, py = 0;
    if (type == kMouseEventTypeDefault) {
      final rect = ffi.ffiModel.rect;
      if (rect == null || rect.isEmpty) {
        throw const GameTaskException('화면 크기를 알 수 없습니다');
      }
      // 화면의 가로·세로 비율은 캡처와 같으므로 폭 하나로 환산한다.
      final scale = rect.width / GameFrame.width;
      px = (rect.left + x * scale).round();
      py = (rect.top + y * scale).round();
    }
    return bind.sessionSendMouse(
        sessionId: ffi.sessionId,
        msg: json.encode({
          'type': type,
          'x': '$px',
          'y': '$py',
          'buttons': left ? 'left' : '',
        }));
  }

  Future<void> _pause(int ms) => Future.delayed(Duration(milliseconds: ms));

  @override
  Future<void> click(double x, double y) async {
    await _mouse(kMouseEventTypeDefault, x: x, y: y, left: false);
    await _pause(120);
    await _mouse(kMouseEventTypeDown);
    await _pause(80);
    await _mouse(kMouseEventTypeUp);
  }

  @override
  Future<void> drag(double x, double fromY, double toY) async {
    await _mouse(kMouseEventTypeDefault, x: x, y: fromY, left: false);
    await _pause(120);
    await _mouse(kMouseEventTypeDown);
    try {
      const steps = 12;
      for (var i = 1; i <= steps; i++) {
        await _pause(20);
        await _mouse(kMouseEventTypeDefault,
            x: x, y: fromY + (toY - fromY) * i / steps);
      }
      // 멈춘 채로 잠시 있다가 떼야 목록이 미끄러지지 않는다.
      for (var i = 0; i < 6; i++) {
        await _pause(50);
        await _mouse(kMouseEventTypeDefault, x: x, y: toY);
      }
    } finally {
      await _mouse(kMouseEventTypeUp);
    }
  }
}

class GameTarget {
  final String id;
  final String name;
  final GameDevice device;
  const GameTarget(this.id, this.name, this.device);
}

enum GameTaskStatus { waiting, running, done, failed }

class GameTaskItem {
  final GameTarget target;
  final GameTask task;
  final GameTaskStatus status;
  final String message;
  const GameTaskItem(this.target, this.task,
      [this.status = GameTaskStatus.waiting, this.message = '기다리는 중']);

  GameTaskItem to(GameTaskStatus status, String message) =>
      GameTaskItem(target, task, status, message);
}

enum GameTaskLogLevel { step, done, error }

class GameTaskLog {
  final DateTime time;
  final GameTaskLogLevel level;
  final String text;
  const GameTaskLog(this.time, this.level, this.text);

  String get clock => [time.hour, time.minute, time.second]
      .map((v) => '$v'.padLeft(2, '0'))
      .join(':');
}

/// 고른 기능을 PC 마다 차례로 한 번씩 한다.
class GameTasks {
  final RxBool running = false.obs;
  final RxList<GameTaskItem> items = <GameTaskItem>[].obs;

  /// 지난 실행까지 쌓이는 기록. 오래된 것부터 [maxLogs] 줄만 남긴다.
  final RxList<GameTaskLog> logs = <GameTaskLog>[].obs;
  static const maxLogs = 300;
  final Future<void> Function(Duration)? delay;
  bool _stop = false;

  /// 지금 진행 중인 PC. 멀티뷰가 그 칸의 마우스를 막는 데 쓴다.
  final Rxn<String> currentId = Rxn<String>();

  GameTasks({this.delay});

  void stop() => _stop = true;

  void _log(GameTaskItem item, GameTaskLogLevel level, String message) {
    if (logs.length >= maxLogs) logs.removeAt(0);
    logs.add(GameTaskLog(DateTime.now(), level,
        '${item.target.name} · ${item.task.label}: $message'));
  }

  void _finish(int i, GameTaskStatus status, String message, [Object? error]) {
    items[i] = items[i].to(status, message);
    _log(
        items[i],
        status == GameTaskStatus.done
            ? GameTaskLogLevel.done
            : GameTaskLogLevel.error,
        error == null ? message : '$message ($error)');
  }

  Future<void> start(List<GameTarget> targets, Set<GameTask> tasks) async {
    if (running.value || targets.isEmpty || tasks.isEmpty) return;
    running.value = true;
    _stop = false;
    items.value = [
      for (final target in targets)
        for (final task in GameTask.values)
          if (tasks.contains(task)) GameTaskItem(target, task)
    ];
    final broken = <String>{};
    try {
      for (var i = 0; i < items.length; i++) {
        final item = items[i];
        if (_stop) {
          _finish(i, GameTaskStatus.failed, '중지했습니다');
          continue;
        }
        // 앞 기능이 도중에 멈춘 PC 는 화면을 알 수 없으므로 건드리지 않는다.
        if (broken.contains(item.target.id)) {
          _finish(i, GameTaskStatus.failed, '앞 기능이 멈춰 하지 않았습니다');
          continue;
        }
        currentId.value = item.target.id;
        items[i] = item.to(GameTaskStatus.running, '진행 중');
        _log(item, GameTaskLogLevel.step, '화면을 확인합니다');
        try {
          final message = await GameTaskRunner(item.target.device,
                  isStopped: () => _stop,
                  delay: delay,
                  onStep: (step) => _log(item, GameTaskLogLevel.step, step))
              .run(item.task);
          _finish(i, GameTaskStatus.done, message);
        } on GameTaskException catch (e) {
          broken.add(item.target.id);
          _finish(i, GameTaskStatus.failed, e.message);
        } catch (e) {
          debugPrint('Game task failed: $e');
          broken.add(item.target.id);
          _finish(i, GameTaskStatus.failed, '오류가 나서 멈췄습니다', e);
        }
      }
    } finally {
      currentId.value = null;
      running.value = false;
    }
  }
}

final gameTasks = GameTasks();

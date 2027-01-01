import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

/// 게임 PC 화면 한 장. 해상도가 달라도 폭을 [width] 로 맞춰 같은 자리로 본다.
///
/// 게임 창이 최대화돼 있다고 본다. 아니면 어느 화면인지 알아보지 못하므로
/// 아무것도 누르지 않고 멈춘다.
class GameFrame {
  static const int width = 958;

  final int height;
  final Uint8List _rgba;

  GameFrame(this._rgba, this.height)
      : assert(_rgba.length == width * height * 4);

  static Future<GameFrame> decode(Uint8List png) async {
    final codec = await ui.instantiateImageCodec(png, targetWidth: width);
    final image = (await codec.getNextFrame()).image;
    try {
      final data = await image.toByteData();
      return GameFrame(data!.buffer.asUint8List(), image.height);
    } finally {
      image.dispose();
      codec.dispose();
    }
  }

  (int, int, int) _rgb(int x, int y) {
    final i = (y * width + x) * 4;
    return (_rgba[i], _rgba[i + 1], _rgba[i + 2]);
  }

  int _lum(int x, int y) {
    final (r, g, b) = _rgb(x, y);
    return (77 * r + 150 * g + 29 * b) >> 8;
  }

  /// 흰 그림만 남긴 밝기. 배경이 움직여도 아이콘 모양은 그대로다.
  int _white(int x, int y) {
    final (r, g, b) = _rgb(x, y);
    final low = math.min(r, math.min(g, b));
    final high = math.max(r, math.max(g, b));
    return high - low < 60 ? (low - 90).clamp(0, 130) : 0;
  }

  /// 크림색 그림만 남긴 밝기. 눈처럼 흰 배경과 섞이지 않는다.
  int _cream(int x, int y) {
    final (r, _, b) = _rgb(x, y);
    return r > 150 ? ((r - b) * 2).clamp(0, 255) : 0;
  }

  bool _isRed(int x, int y) {
    final (r, g, b) = _rgb(x, y);
    // 주황색 '이벤트 종료' 표시는 초록이 파랑보다 훨씬 커서 걸러진다.
    return r > 140 && r - g > 70 && r - b > 70 && (g - b).abs() < 45;
  }

  int _redCount(int x0, int y0, int x1, int y1) {
    var n = 0;
    for (var y = y0; y < y1; y++) {
      for (var x = x0; x < x1; x++) {
        if (_isRed(x, y)) n++;
      }
    }
    return n;
  }

  double _meanLum(int cx, int cy, int rx, int ry) {
    var sum = 0;
    for (var y = cy - ry; y <= cy + ry; y++) {
      for (var x = cx - rx; x <= cx + rx; x++) {
        sum += _lum(x, y);
      }
    }
    return sum / ((2 * rx + 1) * (2 * ry + 1));
  }

  (int, int, int) _median(int x0, int y0, int x1, int y1) {
    final r = <int>[], g = <int>[], b = <int>[];
    for (var y = y0; y < y1; y++) {
      for (var x = x0; x < x1; x++) {
        final p = _rgb(x, y);
        r.add(p.$1);
        g.add(p.$2);
        b.add(p.$3);
      }
    }
    int mid(List<int> v) => (v..sort())[v.length ~/ 2];
    return (mid(r), mid(g), mid(b));
  }

  /// 화면이 너무 납작하면 자리를 믿을 수 없다.
  bool get _usable => height >= 500;

  // ---- 어느 화면인지 ----

  late final bool isEvent = _usable && _event.score(_lum) > 0.7;
  late final bool isExchange = _usable && _exchange.score(_lum) > 0.7;
  late final bool isReward = _usable && _reward.score(_lum) > 0.7;

  late final bool isHunt = _usable && _hunt.score(_lum) > 0.7;

  late final bool isQuest = _usable && _quest.score(_lum) > 0.7;

  late final bool isBoss = _usable && _boss.score(_lum) > 0.7;

  late final bool isWorldMap = _usable && _worldMap.score(_lum) > 0.7;

  /// 비경 탐험 창. 입장 확인 창이 떠 있어도 그렇다.
  late final bool isDungeonList = _usable && _dungeonList.score(_lum) > 0.7;

  /// 톱니바퀴를 누르면 오른쪽에 뜨는 설정 창. 위쪽 아이콘은 가리지 않는다.
  late final bool isAutoSettings = _usable && _autoSettings.score(_lum) > 0.7;

  /// 오른쪽 아래에 뜨는 작은 프리셋 창.
  late final bool isPresets = _usable && _presets.score(_lum) > 0.7;

  /// 보스가 끝난 뒤의 '토벌 결과'. 아무 데나 누르면 마을로 간다.
  late final bool isBossResult = _usable && _bossResult.score(_white) > 0.7;

  /// 모두 정산을 누른 뒤의 확인 창. 제목과 청록색 버튼이 모두 맞아야 한다.
  late final bool isSettleConfirm =
      isExchange && _hasConfirmButton && _confirm.score(_lum) > 0.8;

  bool get _hasConfirmButton {
    final (r, g, b) = _median(432, 346, 532, 366);
    return b - r > 40 && g - r > 30;
  }

  /// 창이 열려 있지 않은 평소 게임 화면.
  late final bool isMain = _usable &&
      !hasWindow &&
      !isReward &&
      !isBossResult &&
      _icon.score(_white) > 0.5;

  /// 버튼이 있는, 아는 창이 열려 있는지. 아무 데나 누르면 안 된다.
  late final bool hasWindow = isEvent ||
      isExchange ||
      isHunt ||
      isQuest ||
      isBoss ||
      isWorldMap ||
      isAutoSettings ||
      isDungeonList ||
      isPresets;

  /// F6 아이콘의 레드닷.
  bool get hasEventDot => _redCount(759, 14, 772, 29) >= 4;

  /// F7 아이콘의 레드닷. 아이콘 간격만큼 옆이다.
  bool get hasExchangeDot => _redCount(795, 14, 808, 29) >= 4;

  // ---- 사냥터 ----

  static const huntIcon = (90.0, 41.0);
  static const enterButton = (849.0, 490.0);
  static const findEmptyButton = (89.0, 108.0);

  bool get hasHuntIcon => isMain && _huntIcon.score(_cream) > 0.35;

  /// '빈 곳 찾기' 는 사냥터 안에서만 보인다.
  bool get hasFindEmpty => isMain && _findEmpty.score(_white) > 0.6;

  /// 노란 입장 버튼이 눌러지는 상태인지.
  bool get canEnter {
    final (r, g, b) = _median(770, 478, 930, 500);
    return isHunt && r > 200 && g > 180 && r - b > 60;
  }

  /// 사냥터 보내기를 할 수 있는 마을이나 사냥터. 비경과 보스존에서는 false 다.
  bool get isOutside => hasHuntIcon && !isInDungeon;

  // ---- 프리셋 ----

  static const presetButton = (789.0, 486.0);
  static const presetClose = (870.0, 321.0);

  /// [index] 번째(A 가 0) 프리셋을 누를 자리. 두 칸씩 다섯 줄이다.
  static (double, double) preset(int index) =>
      (746 + index % 2 * 92, _presetY(index));

  static double _presetY(int index) => 345.5 + index ~/ 2 * 25.6;

  /// 주황색 E 가 붙은, 지금 쓰는 프리셋. 하나로 정해지지 않으면 null.
  int? get presetInUse {
    if (!isPresets) return null;
    final used = <int>[];
    for (var i = 0; i < 10; i++) {
      final cx = 713 + i % 2 * 88, cy = _presetY(i).round();
      var n = 0;
      for (var y = cy - 4; y <= cy + 4; y++) {
        for (var x = cx - 5; x <= cx + 5; x++) {
          final (r, g, b) = _rgb(x, y);
          if (r - b > 45 && r - g > 20) n++;
        }
      }
      if (n >= 15) used.add(i);
    }
    return used.length == 1 ? used.first : null;
  }

  // ---- 일일비경 ----

  static const dungeonIcon = (797.0, 350.0);
  static const dungeonDailyTab = (65.0, 67.0);
  static const dungeonEnterButton = (890.0, 491.0);
  static const dungeonConfirmButton = (545.0, 331.0);

  /// 펼친 메뉴에 비경 탐험이 보이는지.
  bool get hasDungeonIcon => _usable && _dungeonIcon.score(_white) > 0.7;

  bool get isDungeonDailyTab =>
      isDungeonList &&
      _meanLum(30, 67, 6, 4) > 90 &&
      _meanLum(133, 67, 6, 4) < 60;

  /// [row] 번째 비경([강화] 1-5, 6-10, [지원] … 순서)을 누를 자리.
  ///
  /// 이벤트 비경이 있고 없음에 따라 밀리므로 글자로 찾는다.
  (double, double)? dungeonRow(int row) {
    final y = _dungeonRowY(row);
    return y == null ? null : (97, y + 14.0);
  }

  /// 왼쪽 목록의 글자를 살짝 흐린 것. 반 픽셀 어긋나도 모양이 비슷하게 남는다.
  late final _softRows = _soften(110, 500, _white);
  int _softRow(int x, int y) => _softRows[y * 110 + x];

  late final _rowY = <int, int?>{};
  int? _dungeonRowY(int row) =>
      _rowY.putIfAbsent(row, () => _findDungeonRow(row));

  int? _findDungeonRow(int row) {
    if (!isDungeonList) return null;
    final mark = _dungeonRows[row];
    final (score, x, y) = mark.find(_softRow, 20, 26, 98, 480);
    if (score < 0.6) return null;
    // 없는 줄을 찾으면 비슷한 줄이 나오는데, 그 줄의 글자와 더 닮았다.
    for (final other in _dungeonRows) {
      if (other == mark) continue;
      if (other.find(_softRow, x - 2, x + 2, y - 2, y + 2).$1 > score - 0.015) {
        return null;
      }
    }
    return y + mark.h ~/ 2;
  }

  /// 그 비경이 골라져(금색) 있고 오른쪽 단계 목록도 그것으로 바뀌었는지.
  bool isDungeonPicked(int row) {
    final y = _dungeonRowY(row);
    if (y == null || y + 38 >= height) return false;
    final (r, _, b) = _median(28, y + 24, 70, y + 36);
    if (r - b < 35) return false;
    final low = _stage1.score(_white), high = _stage6.score(_white);
    return row.isEven
        ? low > 0.6 && low > high + 0.04
        : high > 0.6 && high > low + 0.04;
  }

  static double _stageY(int slot) => 137 + slot * 35.4;

  /// 위에서 [slot] 번째(0~4) 단계를 누를 자리.
  static (double, double) stage(int slot) => (240, _stageY(slot));

  /// 전투력이 초록이면 들어갈 수 있어 true, 빨강이면 false.
  bool? canEnterStage(int slot) {
    final y = _stageY(slot).round() + 6;
    var green = 0, red = 0;
    for (var i = y - 5; i <= y + 5; i++) {
      for (var x = 192; x < 256; x++) {
        final (r, g, b) = _rgb(x, i);
        if (g - r > 35 && g - b > 20) green++;
        if (r - g > 60 && r - b > 50) red++;
      }
    }
    if (green >= 40 && red < 10) return true;
    if (red >= 40 && green < 10) return false;
    return null;
  }

  /// 흰 테두리가 둘린 단계. 하나로 정해지지 않으면 null.
  int? get pickedStage {
    final on = [
      for (var slot = 0; slot < 5; slot++)
        if (_edgeLum(_stageY(slot).round()) > 130) slot
    ];
    return on.length == 1 ? on.first : null;
  }

  double _edgeLum(int y) =>
      [for (var x = 184; x <= 189; x++) _meanLum(x, y, 0, 8)].reduce(math.max);

  bool get canEnterDungeon {
    final (r, g, b) = _median(848, 480, 932, 502);
    return isDungeonList && r > 200 && g > 170 && r - b > 60;
  }

  /// '입장 확인' 창. 오른쪽 노란 버튼이 입장이다.
  bool get isEnterConfirm {
    if (!isDungeonList || _enterConfirm.score(_lum) < 0.8) return false;
    final (r, g, b) = _median(505, 322, 575, 340);
    return r > 200 && g > 170 && r - b > 60;
  }

  /// 비경 안이면 나가기 글자 대신 남은 시간이 나온다. 주간 비경도 그렇다.
  bool get isInDungeon {
    if (!hasFindEmpty) return false;
    final timer = _timerZero.find(_white, 3, 9, 110, 116).$1;
    return timer > 0.62 && timer > _leaveLabel.score(_white) + 0.08;
  }

  // ---- 보스존 ----

  static const bossMoveButton = (840.0, 487.0);
  static const shrinkButton = (835.0, 486.0);
  static const settingsButton = (822.0, 486.0);
  static const autoButton = (854.0, 485.0);
  static const settingsConfirm = (820.0, 486.0);
  static const rangeOffX = 853.0;
  static const rangeOnX = 909.0;

  /// 보스가 끝난 뒤 번갈아 누르는 가운데와 그 좌우. 순위표 아래라 버튼이 없다.
  static const bossEnd = [(479.0, 372.0), (400.0, 372.0), (560.0, 372.0)];

  /// 보스존에서 옮겨 갈 8시 방향. 먼 곳이 막혀 있으면 가까운 곳을 누른다.
  static const bossSpots = [(80.0, 396.0), (200.0, 358.0), (280.0, 332.0)];

  /// 캐릭터가 움직여 배경이 [other] 와 달라졌는지.
  bool hasMovedFrom(GameFrame other) {
    var n = 0, all = 0;
    for (var y = 65; y < 180; y += 10) {
      for (var x = 205; x < 700; x += 10) {
        all++;
        final gap = _meanLum(x, y, 4, 4) - other._meanLum(x, y, 4, 4);
        if (gap.abs() > 10) n++;
      }
    }
    return n > all * 0.35;
  }

  /// 설정 목록에서 마우스 휠을 굴릴 자리.
  static const settingsList = (800.0, 280.0);

  /// 왼쪽 아래의 필드 보스 표시. 다른 표시와 함께 쌓이므로 세로로 찾는다.
  (double, double)? get bossIcon {
    if (!isMain) return null;
    final (score, x, y) = _bossIcon.find(_white, 12, 20, 330, 440);
    if (score < 0.7) return null;
    // 뿔 둘레의 붉은 빛이 없으면 모양만 비슷한 것이다.
    final (r, _, b) = _median(x - 2, y - 2, x + _bossIcon.w + 2, y + 6);
    if (r - b < 20) return null;
    return (x + _bossIcon.w / 2, y + _bossIcon.h / 2);
  }

  /// 필드 보스 탭이 골라져 있고 청록색 '세계지도 이동' 을 누를 수 있는지.
  bool get canMoveToBoss {
    if (!isBoss || _meanLum(34, 67, 5, 4) < 90) return false;
    final (r, g, b) = _median(752, 478, 790, 497);
    return b - r > 40 && g - r > 25;
  }

  /// 초록 '축지술' 을 누를 수 있는지. 옆의 '축지부 사용'(아이템)은 청록색이다.
  bool get canShrink {
    if (!isWorldMap) return false;
    final (r, g, b) = _median(808, 478, 862, 495);
    return g - r > 25 && g - b > 25;
  }

  /// 나가기는 있는데 사냥터의 빈 곳 찾기도, 마을의 사냥터 아이콘도 없는 곳.
  bool get isBossZone =>
      isMain && _leave.score(_white) > 0.6 && !hasFindEmpty && !hasHuntIcon;

  /// 설정 목록에서 '자율 수행 범위' 줄의 세로 가운데. 안 보이면 null.
  late final int? autoRangeRow = () {
    if (!isAutoSettings) return null;
    // 아래의 거리 막대까지 보이는 자리에서만 찾는다.
    final (score, x, y) = _autoRange.find(_lum, 710, 718, 90, 413);
    if (score < 0.75) return null;
    // '공격 제외 대상' 처럼 비슷해 보이는 줄에 더 가까우면 아니다.
    final rival = [
      for (final other in [_attackExcept, _keepAttack])
        other.find(_lum, x - 2, x + 2, y - 2, y + 2).$1
    ].reduce(math.max);
    return score > rival + 0.08 ? y + _autoRange.h ~/ 2 : null;
  }();

  /// 자율 수행 범위가 '사용' 이면 true, '사용 안 함' 이면 false.
  bool? get isAutoRangeOn {
    final y = autoRangeRow;
    if (y == null) return null;
    // 고른 쪽만 바탕이 밝다. 글자를 피해 양 끝을 본다.
    final off = _meanLum(830, y, 2, 3), on = _meanLum(930, y, 2, 3);
    if ((on - off).abs() < 15) return null;
    if (on < off) return false;
    // '사용' 이면 바로 아래에 거리를 정하는 - 와 + 가 있다.
    final slider = [
      for (final x in const [766, 922]) _meanLum(x, y + 31, 3, 1)
    ];
    return slider.every((v) => v > 90) ? true : null;
  }

  bool isSameSettings(GameFrame other) => !_differs(other, 700, 90, 936, 455);

  /// 설정 창의 청록색 확인 버튼.
  bool get canConfirmSettings {
    final (r, g, b) = _median(778, 478, 803, 494);
    return isAutoSettings && b - r > 40 && g - r > 25;
  }

  /// AUTO 가 주황(전투 중에는 일시정지 모양)이면 true, 흰색이면 false.
  bool? get isAutoOn {
    if (!isMain) return null;
    var n = 0, warm = 0;
    for (var y = 474; y < 496; y++) {
      for (var x = 844; x < 865; x++) {
        final (r, _, b) = _rgb(x, y);
        if (r < 120) continue;
        n++;
        warm += r - b;
      }
    }
    if (n < 25) return null;
    final mean = warm / n;
    return mean > 30
        ? true
        : mean < 15
            ? false
            : null;
  }

  // ---- 일일임무 ----

  static const menuButton = (933.0, 32.0);
  static const questIcon = (751.0, 350.0);
  static const dailyTab = (244.0, 67.0);

  /// 두 버튼 중 왼쪽의 수락. 오른쪽(즉시 완료)과 멀리 떨어진 자리를 누른다.
  static const acceptButton = (745.0, 488.0);
  static const questX = 300.0;
  static const _questTop = 128;
  static const _questBottom = 458;

  /// 펼친 메뉴에 임무가 보이는지.
  bool get hasQuestIcon => _usable && _questIcon.score(_white) > 0.7;

  bool get isDailyTab {
    final v = [
      for (final x in const [66, 155, 244, 333, 422]) _meanLum(x - 34, 67, 6, 4)
    ];
    return isQuest &&
        v[2] > 90 &&
        [v[0], v[1], v[3], v[4]].every((other) => other < 60);
  }

  int _badge(int y, bool Function(int r, int g, int b) match) {
    var n = 0;
    for (var x = 634; x < 657; x++) {
      final (r, g, b) = _rgb(x, y);
      if (match(r, g, b)) n++;
    }
    return n;
  }

  /// 초록 '적합' 이 붙은 줄의 세로 가운데. 위에서 아래로.
  List<int> get suitableQuests {
    final out = <int>[];
    int? from;
    for (var y = _questTop - 8; y <= _questBottom + 8; y++) {
      final on = _badge(y, (r, g, b) => g - r > 30 && g - b > 30) >= 8;
      if (on) {
        from ??= y;
      } else if (from != null) {
        final center = (from + y - 1) ~/ 2;
        if (y - from >= 7 && center > _questTop && center < _questBottom) {
          out.add(center);
        }
        from = null;
      }
    }
    return out;
  }

  /// [y] 아래에 주황·빨강(도전·위험) 줄이 보이는지.
  bool hasHarderQuestBelow(int y) {
    for (var top = y; top < _questBottom; top++) {
      var n = 0;
      for (var i = top; i < top + 12 && i < height; i++) {
        n += _badge(i, (r, g, b) => r - g > 40 && r - b > 40);
      }
      if (n >= 40) return true;
    }
    return false;
  }

  bool _differs(GameFrame other, int x0, int y0, int x1, int y1) {
    var n = 0;
    for (var y = y0; y < y1; y++) {
      for (var x = x0; x < x1; x++) {
        if ((_lum(x, y) - other._lum(x, y)).abs() > 40 && ++n >= 4) return true;
      }
    }
    return false;
  }

  /// 오른쪽 설명에 [other] 와 같은 임무가 열려 있는지.
  bool isSameQuest(GameFrame other) => !_differs(other, 742, 97, 925, 150);

  bool isSameQuestList(GameFrame other) =>
      !_differs(other, 126, _questTop, 212, _questBottom);

  /// '수락한 임무 : n / 5' 의 n 이 그대로인지.
  bool isSameQuestCount(GameFrame other) => !_differs(other, _countX - 2,
      _countY - 1, _countX + _countW + 2, _countY + _countH + 1);

  static const _countX = 357, _countY = 483, _countW = 8, _countH = 13;
  static const _limitX = 372;

  double _countLike(Uint8List digit) {
    var best = -1.0;
    for (var dy = -2; dy <= 2; dy++) {
      for (var dx = -3; dx <= 3; dx++) {
        best = math.max(best, _ncc(digit, _digit(_countX + dx, _countY + dy)));
      }
    }
    return best;
  }

  Uint8List _digit(int x0, int y0) => Uint8List.fromList([
        for (var y = y0; y < y0 + _countH; y++)
          for (var x = x0; x < x0 + _countW; x++) _lum(x, y)
      ]);

  /// 하나도 수락하지 않았는지.
  bool get isQuestCountZero =>
      _countLike(_zeroDigit) > 0.85 && !isQuestCountFull;

  /// 5개를 모두 수락했는지. 바로 옆 '/ 5' 의 5 와 같은 글자인지 본다.
  bool get isQuestCountFull => _countLike(_digit(_limitX, _countY)) > 0.85;

  // ---- 거래소 ----

  static const _exchangeTabX = [90, 230, 368, 508];
  static const sellTab = (368.0, 67.0);
  static const settleButton = (681.0, 495.0);

  /// 확인 창의 '판매 정산' 버튼.
  static const confirmButton = (482.0, 356.0);

  /// 거래소·임무 창의 오른쪽 위 나가기 버튼.
  static const exitButton = (935.0, 32.0);

  /// 판매 등록 탭이 골라져 있는지. 고른 탭만 밝다.
  bool get isSellTab {
    final v = [for (final x in _exchangeTabX) _meanLum(x - 48, 67, 6, 4)];
    return isExchange &&
        !isSettleConfirm &&
        v[2] > 90 &&
        [v[0], v[1], v[3]].every((other) => other < 60);
  }

  /// '모두 정산' 이 밝으면 true, 어두우면 false, 그 버튼이 아니면 null.
  bool? get canSettle {
    final (r, g, b) = _median(653, 485, 710, 506);
    if (g - r < 15 || g - b < 30) return null;
    return g >= 142;
  }

  // ---- 이벤트 ----

  static const eventClose = (769.0, 119.0);
  static const tabX = 248;
  static const _listTop = 139;
  static const _listBottom = 420;

  /// 왼쪽 목록에서 레드닷이 붙은 탭의 세로 가운데.
  List<int> get tabsWithDot {
    final out = <int>[];
    for (var y = _listTop; y < _listBottom; y++) {
      if (_redCount(307, y, 317, y + 5) < 7) continue;
      // 점 하나가 여러 줄에서 잡히므로 가까운 것은 하나로 본다.
      final center = y + 2 + 17;
      if (center > _listBottom - 12) continue;
      if (out.isEmpty || center - out.last > 12) out.add(center);
    }
    return out;
  }

  /// 지금 골라진(흰) 탭의 세로 가운데.
  int? get selectedTab {
    int? from;
    var to = 0;
    for (var y = _listTop; y < _listBottom; y++) {
      if (_meanLum(187, y, 2, 0) < 170) continue;
      from ??= y;
      to = y;
    }
    if (from == null || to - from < 24 || to - from > 50) return null;
    return (from + to) ~/ 2;
  }

  /// 목록이 움직이지 않았는지.
  bool isSameList(GameFrame other) {
    var sum = 0, n = 0;
    for (var y = _listTop + 4; y < _listBottom - 4; y += 2) {
      for (var x = 202; x < 296; x += 2) {
        sum += (_lum(x, y) - other._lum(x, y)).abs();
        n++;
      }
    }
    return sum / n < 5;
  }

  /// [before] 에서 목록이 아래로 얼마나 내려왔는지(위로 갔으면 음수).
  ///
  /// 겹치는 탭으로 재므로, 겹치는 데가 부족할 만큼 많이 움직였으면 null 이다.
  int? listShiftFrom(GameFrame before) {
    const top = _listTop + 4, bottom = _listBottom - 4;
    var best = -1.0, shift = 0;
    // 비슷한 이름에 속지 않도록 탭이 두 칸 이상 겹치는 범위만 본다.
    for (var s = -180; s <= 180; s++) {
      final a = <int>[], b = <int>[];
      for (var y = math.max(top, top - s);
          y < math.min(bottom, bottom - s);
          y += 2) {
        for (var x = 202; x < 296; x += 2) {
          a.add(before._lum(x, y + s));
          b.add(_lum(x, y));
        }
      }
      final score = _ncc(a, b);
      if (score > best) {
        best = score;
        shift = s;
      }
    }
    return best > 0.88 ? shift : null;
  }

  static const _passX = [457, 524, 591, 659, 726];

  /// 패스 화면에서 받을 수 있는 기본(무료) 보상 칸.
  ///
  /// '보상' 에 레드닷이 있을 때만 본다. 받은 칸은 어둡고, 보상은 낮은 레벨부터
  /// 열리므로 어둡지 않은 첫 칸이 받을 칸이다. 아래 줄(프리미엄)과 구매 버튼은
  /// 보지 않는다.
  (double, double)? get passReward {
    // 패스 화면의 금색 줄이 없으면 다른 탭이다.
    final (r, g, b) = _median(340, 237, 700, 240);
    if ((r - 127).abs() > 15 || (g - 111).abs() > 15 || (b - 55).abs() > 15) {
      return null;
    }
    if (_redCount(378, 205, 392, 220) < 5) return null;
    for (final x in _passX) {
      if (_meanLum(x, 288, 15, 15) > 65) return (x.toDouble(), 288);
    }
    return null;
  }

  /// 달성한 미션(초록 줄)에 레드닷이 붙은 보상.
  (double, double)? get missionReward {
    // 미션 화면의 푸른 줄이 없으면 다른 탭이다.
    final (lr, lg, lb) = _median(340, 237, 700, 240);
    if (lb - lr < 35 || lg - lr < 15) return null;
    for (var y = 225; y < 400; y++) {
      if (_redCount(741, y, 750, y + 5) < 5) continue;
      final (r, g, b) = _median(331, y + 7, 335, y + 20);
      if (g - b >= 18 && g - r >= 8) return (732, y + 2 + 14);
    }
    return null;
  }
}

/// 둘레 3x3 의 평균.
Uint8List _soften(int w, int h, int Function(int x, int y) at) {
  final out = Uint8List(w * h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      var sum = 0, n = 0;
      for (var j = math.max(0, y - 1); j <= math.min(h - 1, y + 1); j++) {
        for (var i = math.max(0, x - 1); i <= math.min(w - 1, x + 1); i++) {
          sum += at(i, j);
          n++;
        }
      }
      out[y * w + x] = sum ~/ n;
    }
  }
  return out;
}

double _ncc(List<int> a, List<int> b) {
  final n = a.length;
  var sa = 0.0, sb = 0.0;
  for (var i = 0; i < n; i++) {
    sa += a[i];
    sb += b[i];
  }
  final ma = sa / n, mb = sb / n;
  var ab = 0.0, aa = 0.0, bb = 0.0;
  for (var i = 0; i < n; i++) {
    final x = a[i] - ma, y = b[i] - mb;
    ab += x * y;
    aa += x * x;
    bb += y * y;
  }
  return aa == 0 || bb == 0 ? 0 : ab / math.sqrt(aa * bb);
}

/// 화면을 알아보는 작은 본보기와 그것이 있어야 할 자리.
class _Mark {
  final int x, y, w, h;
  final Uint8List _pixels;

  _Mark(this.x, this.y, this.w, this.h, String base64)
      : _pixels = base64Decode(base64);

  _Mark._(this.x, this.y, this.w, this.h, this._pixels);

  _Mark get soft =>
      _Mark._(x, y, w, h, _soften(w, h, (i, j) => _pixels[j * w + i]));

  double score(int Function(int x, int y) at) {
    var best = -1.0;
    for (var dy = -5; dy <= 5; dy++) {
      for (var dx = -5; dx <= 5; dx++) {
        final patch = [
          for (var j = 0; j < h; j++)
            for (var i = 0; i < w; i++) at(x + dx + i, y + dy + j)
        ];
        best = math.max(best, _ncc(_pixels, patch));
      }
    }
    return best;
  }

  /// 왼쪽 위가 주어진 범위 안에 있는 가장 비슷한 자리와 점수.
  (double, int, int) find(
      int Function(int x, int y) at, int x0, int x1, int y0, int y1) {
    var best = (-1.0, x0, y0);
    for (var top = y0; top <= y1; top++) {
      for (var left = x0; left <= x1; left++) {
        final score = _ncc(_pixels, [
          for (var j = 0; j < h; j++)
            for (var i = 0; i < w; i++) at(left + i, top + j)
        ]);
        if (score > best.$1) best = (score, left, top);
      }
    }
    return best;
  }
}

/// 이벤트 창 제목.
final _event = _Mark(
    458,
    110,
    42,
    18,
    'NDQ0NDQ0NTU1NTU1NTU1NTU1NTU1NTU2NjY2NjY2NjY2NjY2NjY2NjY1NDM0NTQ0NTc3Nz'
    'c0Nzk2NTc2NjY2Nzg5Ojk1ODo4ODg4OTk3NzY1NDY5Njk3LTc3OjM5Mi9ALC05NzY5LzU8'
    'KzAsJzA9MSczMzUwKio1MDE9QjUjMTE5OUE+NlKMfDwnXqxyL36DOGqFZJ6FiIs0XHlqcG'
    '1ub3VySCwxKztHOzM6PTgqkurZ6K0yYeGJM8G0L5C5dr6Rt88fiO3Q5N7f4uPHdDg7PC0+'
    'OTc+PzJZ0LNGmu9qU+OSKbz3uevXoOKUqM40lddrUUg9PE5TKyYwPjgvMzZBPSqL7X0UU9'
    '2XYOOMJrrils7d1uyFr8gzi+3JxsDHysilVTc6OzM7NzhBPh6O22M1RrulauKFL86+MpvU'
    'ntWZtcYxn+aVk5WZmJR+Qi9DMSgwLjk/Ry2U2V83T8utbOOSK7P/1vLBcMKSsMspktmLeG'
    '1ydXx4TTQ+QEUyOkg6QCuP6HUySMucYuOLMnSoo4x2c9Scpdg7if/o4vDm5+zaiz4vPj4t'
    'P0VEPT5kyJ0igu+FYNaXL2jGhC1AWYx1nqJMR0JPU09XU09STD44Pjs0QEBEPUFJr/DE47'
    'tAWtuQHGnitWtwbYh8h2xdo7evsbmxrbGvjVM4QT45QT5CQTxCWIKmomAwcNiPL3HY4NXi'
    '2t/c5K98pMi8s7u2u8XCl1Q3QkI7Rj5DSEJAQj89QD5FUVNRP0RlYmZsZF1kcV1FRE5NRk'
    'xRUE1OTEY/QUU9S0NDSUdERkA/PDtLSDdAPz08Nj0/OTtBMzdKRkVDQ0ZBOjc7QEJAQ0ZB'
    'TUVERUNGRkRPTz8+QExMQ01KREdGQ0JKR0VEODpCRUM/QEdMSUA/RURFSkRGR0BDTkY7SF'
    'BFQUdEREdFQT9GR0NCREJCS0xEPkBFSEVAP0BEREJFRUNNUERJSEdJSkM9Uko7SUJHR0FL'
    'RklBREdCR0BISEJDQ0NCQUNJRT5G');

/// 거래소 창 제목.
final _exchange = _Mark(
    60,
    24,
    46,
    19,
    'GRMNFSUqHBYVFRwfFRIiHyIlFwsRHSEkIiAeHCAeFRYcGhcjHgwRKyQcIR4iIxsbGw4TIR'
    'YWHRoQFCEmGgMIHSIaHiQbDhUTBBQiGxAWISYfFQscLRwOFRoQFR0iLTZmi4R4e4RoJRpE'
    'ZFIfIVyHjIl9WixZbzxYYEEgGx0bFRghYXshECEiIyIdHiw5i72ooa7NqDQdYZ2LNypyqr'
    'S5t49Ok7BfipJcKB0bFREdQp+yKhIiHiojHBUdJEZXS05ttasqEWWrkCcHOVdTcp6PSo6e'
    'O3+VVRscHRwaH1y3sjELFBEWEhocHBocGRMXPJ6xLxJfo4slBCQjDD+SlUaWqzeIo1kYHB'
    '4YHTiJyKtPHh8hExwfGx8XEhIPCyqYvDwkcayNIg0tFhVGhoxFnbpFi6RhHQgMGDhzuc2w'
    'l2s2FRYeHxwiFxcjJBozn9uOf6i8jx4eZG6Ana+UTpXIjLGiVyAjMkp8tZpaVZOziFA+Hh'
    'scHhcZIB8gTqPRt6u+w5EeJpTKurq5hEmFyr/KoEonaomTrKhOAgxMlrmpdSUQERcXHBEH'
    'JHije0c8g8KZICGOs2JETzIqibiEmJZXNICnpIZBPXB3NCpllHkoBBAWHRkOG0+gpFomEl'
    'ilhBksnqouABQQKaCoOnujYBguUEooGUaVkyYHKDssHRIWGCQnOWmarHw4HhdYnoIZMqSq'
    'PREqLkOypCeFqlYHBx0dEB5coZApGScZDRYeGh8yY5Cnr4E9EgsYZq6QHSqYtIRve3NxvK'
    'U6kaNNG05lYFxXisGrW1doX1AlGxsnQp3Bj2Y0GxcTG2Olgxohhrq/ubOjkruWOICeUiuP'
    'tqCdsLq9tp+qr6WPOxcZGzJFS0IuEwwUGSRUiH0oEjxNUk1LSD5+fDBwmFAOWYF6dnZ0d3'
    '5+eXZ5cSUAGQ0dDggUERkbFhoXKENAHBEYDAMFDxMNNTwaQU8sER8nLTMpJywwMy0pLC0Y'
    'EhoPFyEhFw0gJxwaDAsQCAwZHxgSGyYlHxYPDxkLDycbDRAaGhcTDxIXFxIRHy0ZGRkaGh'
    'oaGhoaGhoZGBYXFxcYGBkaGxwcGhsbGhsbGxoaGxsbGxoaGxsbGxseGRoZGhoaGxkZGhob'
    'GxsaGRgXGRoaGhsdHRwcGx0cGhsdHBsbHBwcHBwcHBwbGg==');

/// 보상받기 안내 제목.
final _reward = _Mark(
    450,
    111,
    56,
    17,
    'MDMzMzQxLy8wMTM0MS40ODQ1PD9AQz89Qj46Q0lDRUtEPEVEOkQ/QkMsMjcwMC0sMDIxND'
    'Y2Nzc3NTk8JjE6Lzk1MSkyNzIoKz00MjQ4QzY+STY/SEJPQjZFNUBKNTw4OTQ1PjAxMDUo'
    'KkAzMTUvNDMyKis1MDUzJSUvJy4vMDUrMz40Mzk4Pz05OT48Nyk/Sjk1LTI7MjU9KCowIy'
    'kqJigsLyk9NCUzLTkvNIeGRjMxOEAzSYheNjohJUehoUY3NG69djFap5dFMUSPqEdm0HQb'
    'QXiNgYSAhWcyYrR7LzAwOjAztNRRHConIB9k7qUqMD03YOXARzIkjvyKI2Dosj5CMavvY4'
    'r+gRdPt/ns6Oz2syyA/JAdMzEvLyy59Zt/h4N/e6P5nyorNCeF+qY5LCmM/dufiM/25vHb'
    '8eZVcPrEeEhIaWRegvLDHHX/oh4yMyw2Nrn95vT4/f7y8P6VJi0cPsX/3pVGIn7+77KO1O'
    'igkJrf9GB5/vnNZSInLSBJ4cgpcfqSHDQ1Li4qru6NaG5rbGuZ8KUgNHrM8Ka1/dpiivyZ'
    'Jl7ovUxHPq3vVnT6rmQ8JTMzKGHotit+/ZkiNSo3Liy93kkUICQjG1zzpBWK+fCbMTKC5q'
    'OX/o8WZef/5uns/vhgdv6KGy0xNy8eafquFXf+nyI2NispQML+28/J09bM4P+XHmiDUjtH'
    'WWKHaX3McjJNbY+NhoiJeS1n53YZPDAqMSOT+ogSdv6ZJDcqLjQ1gbrBw97+3ba9wHIqLk'
    'iR0uvv8/Pu4qQ3DDaMwbzCwb+9ucrphB4wOz0qV9DMUwh2/5ciOSE5NiIzPzgrkfCAKy40'
    'Miwsi/XXk4WKh4/L7YEuPLb+2N3q6N7f6d14LC4nJEbC9YQyGnr7liQ0LDUjOVhKRjqi9o'
    '9DSE9cMzLH/noWFhobHpX/iiE4uOlrMy40MzctPz8iOnOv5POlQiYoePaRITEsMC+N5+7y'
    '5/f/9Ofw7fV+Envk4sy5q7HL+OZuFyi19rWiqK+tp6i3cR5Zzv7RcDcvKxt5/ZkcLyopI1'
    '+Ul5aVhnqOl5WOk1YhM2KbtdTe07+OVTIuN6P24+He4ebm6+iGLjxDSksuIjE1ImbKfCIt'
    'KDAsMzAoHis0LT40KCwqKzQjIz45PkJNOCI5JSs5NkZJTVFST0NFWUEcJCouIys0JCoqOk'
    'w1JCwvLSkoKSsnKywmLCcnLCwvIzAxGysmISglJy8xJSosIiAhJCEfIyYgJywvNCQqLCY2'
    'JyQvISYwKQ==');

/// 평소 화면 오른쪽 위의 거래소 아이콘(흰 부분만).
final _icon = _Mark(
    772,
    18,
    34,
    28,
    'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAZWtkXF5iZgAAAAAAAA'
    'AAAAAAAAAAAAAAAAAAAAAAAAAAAEsAAAAAAE4AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
    'AABoYlsEADwEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAWgAAAABTAAAAAAAAAAAAAA'
    'AAAAAAAAAAAAAAAAAAAAAAAFcAAAA+EAAAAAAngjgAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
    'AAAAAAAAAAAaggCCKgAAAAAAAAAAAAAAAgAAAAAAAAAAAAAAAAAAAAAAN2YAZ0QAAAAAAA'
    'AAAAAAAAAAAAAFAAAAAAAAAAAAAAAAAAA/gloAAAAAAAAAAAAAAAAAAAAAAgIEAgEABAUA'
    'AAAAAAwAAIIAAA8AAAAAAAAAAAAAAAAAAAAAAAMFBkaCUQAAWIKCggCCAIKCgmQAAEOCMQ'
    'AAAAAAAAADAwICAAQBKoKCdAMAOYKCgoKCTAAAdoJ+IgAAAAAAAAAACQYDAAEFAAEALAlD'
    'AAYegoKCGgAANwE+AAAAAAAAAAAAAAwJBAAACQcGFjsIDDANBiyCNQMOKhIAIw8AAAAAAA'
    'AAAAAKBgAAAwUDCkgOCA0xCQsUggYJHDwBBAEnEgEAAAAAAAAABgIABQYEBRgkKzM1MyAQ'
    'EoIACR4lLy8wLBoHAAAAAAAAAAICBQUGBAUYgoKCgoIODRaCAAoWgoKCgoIZCgAAAAAAAA'
    'ACBwUEBgkGDhVoblALEAoLggEOBgdMe3USEAcAAAAAAAAACAgHBQsLCwsMCwwLCQcKB4IA'
    'BgkJDRITFQ0AAAAAAAAAAAsJBwcJCQkJCwkLCQkJCw1lAQYGCAkLCAMAAAAAAAAAAAAPCg'
    'kKCAgICAkICgoJCRx0enQ7CQUAAAAAAAAAAAAAAAAAFQ4LCgcHBwcICAgKDAoNHB0WAwAA'
    'AAAAAAAAAAAAAAAAABINCggGBgYGCAgHBwsPgoKCgoIYAAAAAAAAAAAAAAAAAAAPDQkHBg'
    'YGBggICAkQOSIqbIKCggwAAAAAAAAAAAAAAAAADQoIBgYGBgYHCQ0PEhUVExYYEgoAAAAA'
    'AAAAAAAAAAAAAAsJBwYGBgYGBwsPEhUTFBADAAAAAAAAAAAAAAAAAAAAAAAABwcJBwgLDQ'
    '8QFBcbGxcNAgAAAAAAAAAAAAAAAAAAAAAAAAAABQkLDQ4SFhscGRcPBAAAAAAAAAAAAAAA'
    'AAAAAAAAAA==');

/// 모두 정산을 누르면 뜨는 확인 창 제목.
final _confirm = _Mark(
    456,
    156,
    52,
    18,
    'MzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMz'
    'MzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzM0'
    'NDQ0MzQ0NDU0NDQ0NDQ0NDQ0NDQ0NDQzNDMyMzM0NDQ0NDQ0NDMzNDQ0NDMzNDQ0MzM0ND'
    'Q0NDMzNDQzMzM1NDQ0NTU1NTU1NTQzMzMzNDQ0NTQ0NDQ0NDMzMzQ0NDQ0NDQ0NDQ0NDQ0'
    'NG+QlZWVlZWUjko0eKGop6enp6eYVDQ0M0N/pKamp6V/ZpOAPzQ0ZplnNDRvjU4zMzM0ND'
    'Se19DMy8zL0dRdNaPYzcbGxsbGt140NDNHi7PB2Mq2kX2+oEU1NYPJezQ1iLNbNTU1NDQ0'
    'p9d4XVxcXJrVYTWozXhXWFhYWFU/NDQ0OUlSn92heK/W6KNFNEObxGs1NYnbtW81NDQ0Na'
    'nTWDQ1NTSD0GA1p8hdNDQ0NDQ0NDQ0NDQ3b8fezLKPlc+iRTRsyOOvYDWK3sF5NDQ1NTao'
    '1HNVVVNVlNNgNqjhx7u7urq6r101NTVPls+1eoS/tIu/olmAw7+ewMJ9mMB3RzU1NTU2pu'
    'TTzMzLzNzgYDZmhouKi4uLi4NPNTU1R213YF93l5KAqI17urFsSmuqmJ21WzU1NTU1Nl50'
    'd4nft4N3ckRap8PFxMTExMTDhkY1NTlNjLvJy8vOz8F1T5CWUzY7UVKPtFs2NTU1NTY5Oj'
    'pW1ZxMOjs3W6O5usHjz7u6uoZINTY2b8SufnJvdZjKlUSLrl41NTU1b4xQNjU1NTVRorSy'
    'vOzWurS0i1NSWFh306FjWFhLOjU1NWrKzJuEgY2225M/k82dhoeHhpSUYDU1NTU1TpWko6'
    'OnpaSkpYBHNjY2XcqSRDU1NTU1NjZEcKW+w8XBsotUN4zY08/Q0M/QvXU1NTU1NTtKTU1N'
    'TU1OTk5FOTU1NUVtWTw1NTU1NTY2NjxOX2ZnY1hENzVQaWtqa2tqa2RLNTU1NTU1NTU2NT'
    'U1NjY1NTU1NTU3Ojg2NTU1NTU1NTU1NDQ0NTU1NjU1NTU1NTU1NTU1NTU1NTU1NTU1NTU1'
    'NTU1NjU1NTU1NTU1NTU1NTU1NTU1NTU1NTU1NTU1NTU1NTU1NTU1NTU1NTU1NTY1NTU1NT'
    'U1NTY2NTU1NTU1NTU1NTU1NTU1NTU1NTU1NTU1NTU1NTU1NjY2NTU1NTU1');

/// 사냥터 창 제목.
final _hunt = _Mark(
    60,
    24,
    42,
    19,
    'Hh4eICEfHyIhHx4eGxcaHR4jIR0cHiAhIR8fISIkIyYhIiQiIiIjJCIfHh4fIB8cGRsbGB'
    'gYFRAMER0aGBcVHyAhIB8bEg8SHRwdGhYXFxcYGRgWHh4fIB8bQKR9FB0cRLORERlBtYkQ'
    'HyEiIB0WRbxyDRRCra2rq6uqnGEUHx8fHx8YQ7+OER0cQ7SREBNEy44PICAhIB8aTM/Qt1'
    '9LzM/QzszOvGgUHx8fHx8YRsmSER4dRLWQERlEzZMQISMlIh8aTMa0kVBKxXoKDAsJBg4b'
    'ICAgHx8YSMmNEx4dRLWSERVGzZMUIB4fHRoVRsCOPh5LwHYVHyQjHxsXICAgHx8YRsGDFx'
    'wbQbKREQpFy6liWFdheZOVlc7PtV1LxHsMExYVEg8RICAgHx0na715FxwcQbLKzJBJy8zM'
    'ztDMy8ywlcGMQR1KyL65wL+4qajMICAiIxo7o82mRR8cQ7LEsHcgTExLT15bQhkRTMJ+DQ'
    '1Jy8zPz87GrJ21ISEhIRlGxM3MkRgaQrSTERIXFSp7ssnLzMWtezURHh1Pw3oHCAkLDAoV'
    'ISEjJDeLv5mSxYgYQraVFR0eScbPw6+prrbFzKlJGiVYwnwZIycnJyIcIh8ZJHLMkBI9sb'
    'NjPLaSFCNBlsR2Cw0QExAje8aCFyBOwH4ZGx0dGhoVJCBCpMaxWRMYQ8GjcbWTFiY7ksaE'
    'JhoZGBo8mceEGiFPyLeoqquzw65eJiNHqZ9EGCsnKmmHW7aQGCceQb7Ry8W9v8TJyp89Hi'
    'RPxsrNzMvKwJBCJyQdFBcnMjExKRcWR6SFFCgqICFhj7C3s6qMQg8gKx8JCgoQDQsLDxUa'
    'KSorLi8wMC8uLi0sIw8THi0wKyoiGBIRERATIS0vMzEwLzAzMzMyMTEqLS0uMDExMTExMC'
    '8vLy8wMC8wMjEyMzM0NDMyMTEyMS8vLzAzMzMzNDY3Ly8wMzMzMzMzMzIwMDIyNDAyNzY2'
    'NjY3Nzc1MTAyLy8vLzAzMzMyMTI2MTIyMjIzMzQ0NDU2NTI0NjU1NTQ1NjY2NTQzMDAxMC'
    '8vLzAzMzMzMi8x');

/// 미니맵 오른쪽 위의 사냥터 아이콘(크림색 부분만).
final _huntIcon = _Mark(
    80,
    30,
    20,
    19,
    'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
    'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
    'AAAAABgkAAAAAAAAAAAAAAAAAAAAAAAAAHReAAAAAAAAAAAAAAAAAAAAAEZ+kIBMAAAAAA'
    'AAAAAAAAAAADZYbHh4dGpQAAAAAAAAAAAAAABMZHZwAABQYGhKAAAAAAAAAAAAUmhyak4o'
    'AAAyVlxCAAAAAAAAAABuhoBoQAAAAABGZmIAAAAAAAAAcIqSiG5EAAAAAEBocjwAAAAAAA'
    'B+jpSMbkwoAAAAPGR2SAAAAAAAAH6QkIQAAEQuAAA8XnBGAAAAAAAAAAAAAAAAAAAAAAAA'
    'AAAAAAAAAABOYnRuXFZOQDY8Sk5EAAAAAAAAAABQYl5STkpCPkJGQCwAAAAAAAAAAAAATE'
    'ZISkhEPjgAAAAAAAA=');

/// 미니맵 아래의 '빈 곳 찾기'(흰 부분만).
final _findEmpty = _Mark(
    74,
    92,
    34,
    33,
    'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAwAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
    'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
    'AAAAAAAAAAAAAAAAAAAAAAAMAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
    'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAFAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
    'AAAAAAAAAAAVDgAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAYOEI1DwAAAAAAAA'
    'AAAAAAAAAAAAAAAAAAAAAAAAAAEi0rPFRkWzcRAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
    'FjUwGyY9PSgdISIPAAAAAAAAAAAAAAAAAAAAAAAAAAAAByoWAAAACAcABxwvJAAAAAAAAA'
    'AAAAAAAAAAAAAAAAAADxcQAAAAAAALMD0uIx8HAAAAAAAAAAAAAAAAAAAAAAAAACASAAAA'
    'AAAAI2pnRAsAIAwAAAAAAAAAAAAAAAAAAAAAAA0tAAAAGxwAACd6fVsEACMgAAAAAAAAAA'
    'AAAAAAAAAAAAAwQQcFNF1EDAAWYndVBQAiNxEAAAAAAAAAAAAAAAAAAAASR1EuHE+CaDMD'
    'DDxPKgAANFY3AAAAAAAAAAAAAAAAAAAAIEdSQBdFgm9GDgksLAAAAD1bPgMAAAAAAAAAAA'
    'AAAAAAAAUwQCAAHl9eOwQHNjAAAAA1PhsAAAAAAAAAAAAAAAAAAAAADygFAAAyUTYAACUj'
    'AAAALBgAAAAAAAAAAAAAAAAAAAAAAAAPFAAADU5CAQAAAAAABSkAAAAAAAAAAAAAAAAAAA'
    'AAAAAAACUXAAA+QBQAAAAAACEdAAAAAAAAAAAAAAAAAAAAAAAAAAALLxoCEg8UBwAAAC0z'
    'AgAAAAAAAAAAAAAAAAAAAAAAAAAAAAocFRIWNz4fEx8kBgAAAAAAAAAAAAAAAAAAAAAAAA'
    'AAAAAAABgqQGBcOS0aAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAEAiBCQyQIAAAAAAAA'
    'AAAAAAAAAAAAAAAbLx4XIwAAAAwiKDRNLQAAGDgyIjUUETAjJBQAAAAAAAAARmlPQVYeAA'
    'AhPkpkcyIAAEB2WTpvNwguT1NEFgAAAAAAAE9xSTpfJgAAHkZITVESAABMbk09bisAA0VF'
    'PR8AAAAAAABGXCocSh0AABhKTzksBwAGTWBVV1waAAtCMygTAAAAAAAAPlYwHjwRAAAaRl'
    'hILQQAAEZhYWRLGhQ1Pi4jDAAAAAAAACVIOikpAAAADh8kKBMAAAAWKywvIwkTJQkICwAA'
    'AAAAAAAAFhsSAgAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
    'AAAAAAAAAAAAAAAAAAAAAAAAAA');

/// 임무 창 제목.
final _quest = _Mark(
    60,
    23,
    32,
    19,
    'IiMjIyMjIyMkJCQkJCQkJCQkJCQkJCQkJCQkJCQkJCQiIyMjIyIhIiQkJCQkIyMjIyMkJC'
    'QlJSQkJCQkJCQkJSIjIyMeFREQFB0kIhgODhkjHRgXFhYWFxcXFxcYGiAlIiMhFVa2zMu0'
    'WBgcU62DLh9FkbOzs7O0tbW1tataGyUiIxdnyMOsq8PKaxRSroUvHk2lzc7Ozc3Ozs7Ox2'
    'gZJSIeUaqjQQwNR6elR06thi8fT6adOQUEBQUFCG7JaRolIhtWs3AZICEug7JTTq2GLx5O'
    'p5tCHyAgISEZbsdoGSUiHk6nrU8TE1GwoEJOrYUvHU6nmjsREBARERFwyWkaJSMiFWTHyr'
    '29ycJhEFGuhi8fT6jLyMrKysrJyszHaBolISEcDkekwsGhRw8VUayGMB1LosfGxsbGxsbH'
    'yL9iGSQhIRtDfImLi4qKiYmKjU4VFg0KCQgHBwcHCAkKCw4YJCEhG1azzcvMzc3NzczMhS'
    '08lM3Ozc3Nzc7Ozs7OwGIbISEbV7OLKQYGBQQDSK6FLTmLwL+/wMXLx8LBwMCzXRwhIRtW'
    's3MWFBUTExJNrYUuFQoKCQkJYMJqCgoJCQoUISEhG1azx7++vr29vb3FhS8hISIjIhxoxG'
    'sXJCMiIyQlISEaU6rBwsLCwsPDwsJ+LSIiISIjG2bDaRUkJCQkJCQiIR8UCQcHBgYGBwcH'
    'BwgWIiIgISMaQG06FyQkIyMkJSIhIiEgICAgICAgICAgICEiISIiIyIfGhwiJCQkJCQlIS'
    'EiIiIiISEhISEhISEhISIiIyIiIyUlJSUkJCQkJCU=');

/// 펼친 메뉴의 임무(흰 부분만).
final _questIcon = _Mark(
    738,
    336,
    26,
    34,
    'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
    'ATJgAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABInAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
    'DiAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAYLAAAACV+gH5/f39/gICAfnx4QBgXAAAAVU'
    'cAAAAhd4B/e31+foGBfnt6fHg4ERMAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
    'AAAAEn6AgX59fn9/ent8fn41AAAAAAAAAAAAAAAUfXx+fXRXNEt4en1+fTQAAAAAAAAAAA'
    'AAABB8e31gBwAAAAAzfX58LwAAAAAAAAAAAAAAEHx7fTMADHQ2ABl9e3ktAAAAAAAAAAAA'
    'AAARfHt9ZSs7ciUAGnt8ei4AAAAAAAAAAAAAABF8e31/fncsAAdqfn99MAAAAAAAAAAAAA'
    'AAEXx7fX+AZBMegoF9eXkuAAAAAAAAAAAAAAARfHt9fXpkPFB9gH59ey8AAAAAAAAAAAAA'
    'ABF8e32AgXtyeIKAf4F7LwAAAAAAAAAAAAAAEXx7fYB7LAAAbIGAgH0xAAAAAAAAAAAAAA'
    'ATgX9+f39aGTiCgoKAfDEAAAAAAAAAAAAAAA58foGBgIF/fX5+fn5+MwAAAAAAAAAAAAAA'
    'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAARFJ3gIGCgHx+f3yAgICAgHo7ERAAAAAAAABBS3'
    'N+f4GBf31+gIKCgoB9djkVGAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
    'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
    'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
    'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAACg6OhsAIAAQTj48RzwAAAAAAAAAAAAAAAAAHA'
    'AAFh8hAAoaAAAACwAAAAAAAAAAAAAAAAAcREMXACEADkxMS0c6AAAAAAAAAAAAAAAAAAA2'
    'NjEyGAAACwcHChgAAAAAAAAAAAAAAAAAAyQAAA0hAiQ0RUcvLAMAAAAAAAA=');

/// '0 / 5' 의 0.
final _zeroDigit = base64Decode(
    'TE1OTk5OTk5MTU5OTk5OTkxNTk5OTk5OTU+Q4fGzZE5NfcGYd8ClVU+ZrGJOnqxcT52sXU'
    '+cqV1Oma5jTp+sW057w5x+xKBTTk+E0uajXE1OTk1QUE1OTU9PT09PT09PT09PT09PT08=');

/// 보스토벌 창 제목.
final _boss = _Mark(
    62,
    24,
    54,
    18,
    'EQ8PEQ8PEREREBEREBIRERERERERDQ0QERERERITERAREhIRERERERESExMQDxMSEhMQDx'
    'ISDwkKCQ8QEREREQ4LCQ0RERERERIPDw8MEREREhIPCAgIBwcHBwcHBwcJEw4MEBESEw0N'
    'DwsNBFSjPQYRERERChuRfQ8OEREREQsYo6MdCxEREhIDX4uHiIiIiIiIiY9IBASEog0AAA'
    'iUlQUbAHXtWgAAAAAAABbPvhgMEREREQM33LMTDREREhEGo+HW1tbW1tbW1+JzAASn0lhI'
    'SVnLvQggAHDciFZZWVlZV2jKsBYMEREREQCB5WkAExIREQ8GoM5DJigoKCgoJykWCgSd2N'
    'jb3NbOxJyfAHDY1eDh4eHh4d3WrRcMEREVAjTJ25koAA4SEQ8Hn85bSEpKSkpKSk0jCQWh'
    'yUo7PE290MfGAG/bhUtOTk1NS1zLsxcMEhAAFajatNrGWgcEFBEGmtjd39/f39/f3+hkAA'
    'Wjy1ZISVfGuSY4AHDiUAAAAAAAAAfGtRcKBQk0qOmRGF/O4Y8jAxAGns5aSEhJSEhISEoi'
    'CAae09HT09DQqwAVAHLimWZpZ2dpZnbQtRgCTp3R55EPAQAwpubISwIHoM8uAQMDAwMDBA'
    'QHEAZAdnNxb3FyYxMyAHHb1t7d2trb3tnYsBUAn+OwZggEEhIADnTVbAAGpOLIxMK5vMTF'
    'xM+PDAIxv7y5uLm4ub7AByVBPT1Aqs5VOz1AMgsHMj8RAAsUEhETCgAtEw0FbZqWl6TUw5'
    'aWl6FnBwcynZeVlpeWl5iYCgAAAAAAnNMZAAAAAAMNAAAAAAAAAAABAQAAABADAAAAACXX'
    'oAAAAAAABgU0q66wsLKxsbCxKF1cW1pcsM1qWFpaXzoOXmViYmJiYmJjYmJlXQ5AYV1dWX'
    'XUtV9bXV9hLgBA2buam52cnJybXefj3+Dg2Nne4uLj740V0OTe39/f397g3t7j0BaN6N/e'
    '39zV1t3g3+LqZgA+3MGfoKOhoaKhIlFNTE1NTE1OS0pMUzEJREdGRkZGRkdHR0ZHQgctSE'
    'dGR0hGR0dISEdJIwUzqKaqqaqqqqmqBQAAAAAAAAAAAAAAAAIJAAAAAAAAAAAAAAAAAAsE'
    'AAAAAAAAAAAAAAAABhMKBgUEBAUGBQYGERISEhISEhISEhISEhIREhISEhISEhISEhISEh'
    'ITFBQUExISEhMUFBQUFBMSEA8PDw8PEBAQERERERERERERERERERERERERERERERERERER'
    'ERESExMTEhERERITExMTExMTExMTExMTExMT');

/// 세계지도 창 제목.
final _worldMap = _Mark(
    62,
    24,
    54,
    18,
    'HBwbGBcbHBoWFhkZGBobGRgXFxgaHBkWGRsYGR0cGRgYGBgZGBkcGxkbHh4cGRoaGxsbGx'
    'saHBwaGx0aGhobGxkjKBwZHR8gHyAdFxkfFhotIhUcHiEgICAgISAYICwgGRseISAhIiIh'
    'ISEhHBggaYcyEzOLiEZwiD0jV4OKiIxdF1OtUjW1cAcyeImIh4eIiX47WadeFhZPhoKDg4'
    'ODg4OFHBYiiLQ9EDijolF/mkMocK65vM6OJmTNXzvPfwQ+ore5wsW8uKpOZr5qFBp7z8C3'
    'uLi4uLi6HBUkibU7DjafoE98mEQaLEFBarebQ3TJXDrKfQcgPURbmaptRz8dX7xoFBuC0o'
    'dETExMTExNHBQljLE7HUmmn098mEYXFRYNRaa/p7bLWzrKfQoZFhQziJZCFhQLX71oFBuB'
    '0GYHGRkYGBgYHRIvn6hIc6S/nk58mEYZGRoQSai9obLLXDrKfQscGhhAnJQ9GBoOYL1oFB'
    'uC0GQDGRgYGBgYHQ47tatTea3Cn058mEYZGhwQT7GTOXHJXTrKfQscGxtNsJo/GhsPYL1o'
    'FBuC0XclNDMyMzMzHQxFwsRxJVCqn098mEYZGhwRWrmQPXfJXDrKfQscGiBewLVkJBgOYL'
    '1oFByB0q+UlpaWlpeZGxFax8yjLCmdn098mEYZGhghdsG6orbLWzrKfQsbGC+Bw8KgVSEM'
    'YL1oFRpemZaWoL3Fp5aYEyeJt5y+djqen098mEYXExZIoLGVja7LXDrKfgoWG1aspImrmE'
    'gOXb1oGBUgLCwpR5mwWCstIGi8jEmgrm+in098l0UaJkuQs3U0JnbJXTrKfggiUpmyZDNz'
    's4s0ZLxoFRkbFBURMIynQhIUSK2qShBftqCqoFB9mEImYaO0fzMQBmPMXjrLfApJqLF2Kh'
    'E1h6xicr1pCjdub25sfK6+hm1uR4ZWHA4ra3mdlkt+mkMmYY1wNBgbEGDBWDvOfgpJkWov'
    'FxgaQW1IcL9qA0aanp2coKmtop2dISwbFxsYHi9dXTBWaTMaKC4iGBoeET53OSyLWAsiMy'
    'EXGx0aGiAWR4JKCi5ZXFtbWlhXWltbFxUYHBwaFRcfIBkeIhsZFxUXGx0eGRwlGhgoIBUZ'
    'FhgcHR0dGhYUHScdFxsdHR0dHh4dHR0dHBwcHBwcHRsZGRoXFhodHR0dHR0dHRoYGhoVGB'
    'wdHB0dHR0dHR4dGhYZHR0bGxsbHBwcHBwcHBwcHBwcHBwdHR0dHB0dHR0dHR0dHR0dHR0d'
    'HR0dHR0dHR0dHR0eHh4eHh4eHh4eHx8fHx8f');

/// 왼쪽 아래의 필드 보스 표시(흰 뿔 부분만).
final _bossIcon = _Mark(
    16,
    417,
    22,
    20,
    'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
    'AAAAAAAAAAAAAAAAAAAAAAAAAAAEsAAAAAAAAAAAAAAAAAAAAAAAAAAFZ/AAAAAABVdTYA'
    'AAAAAAAAAAAAAGt8SQAAAAAAAGuCUAAAAAAAAAAARoCBPAAAAAAAAAAAZoJrIQAAAAAAQY'
    'GCTAAAAAAAAAAAAAB0gnYAAAAAAGqCgigAAAAAAAAAAAAAXYKCSgAAAABwentWPnh6dn+A'
    'fX9aOHGCgmIAAAAAbIJ8e3mCfnh6end7dnR8goI+AAAAAC5vfoCCgXhzcnFwdXyBf3lVAA'
    'AAAAAAH3uCgn94dHFuc4KCgoJOAAAAAAAAACSCf1Vbc3hydnxwVGeCVwAAAAAAAABognsa'
    'ADBvfYBcDQBSgoFKAAAAAAAAMFOCUQAAVoJ/KwAkenY+MgAAAAAAAAAAXoJran+CgnRvgI'
    'ItAAAAAAAAAAAAAABZgnh5gn57goAuAAAAAAAAAAAAAAAAAFcqEyYXE1E9AAAAAAAAAAAA'
    'AAAAAAAJAAAAAAAAAAAAAAAAAAA=');

/// 미니맵 왼쪽 아래의 나가기(흰 부분만).
final _leave = _Mark(
    14,
    98,
    20,
    26,
    'AAAAAAAAAAEAAAAAAAAAAAAAAAQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
    'AAAAAAAAAAAAAAAAAAAAAKEgYQFg0AAAAAAAAAAAAAVW1tcHF2dHRNCQAAAAAAAAAAAAlf'
    'RhcVFhgjKAYAAAAAAAAAAAAABFchAAAAAAAADQAAAAAAAgAAAAAFVyEAAAAAAAA8LwAAAA'
    'AAAAAAAAVXIQAAAAsOJlltNwAAAAAAAAAABVchAABCcXN1dXpzOwAAAAAAAAAIXCIAAAUT'
    'FS1XaDYAAAAAAAAAAAZaIwAAAAAAACsfAAAAAAAAAAAABFchAAAAAAAAAAAAAAAAAAAAAA'
    'ADWB4AAAAAAAAAAAAAAAAAAAAAAAdia2loaGhlXzYAAAAAAAAAAAAAAAsVFRcXFxUaJwsA'
    'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
    'QDAAcUAAAAAAAFAAA4AAABOCY4cXtWQE0dYnJvVkMaAEIAAAA+GQAAIEs5TgAAAEFRPxsA'
    'QQAAAV5UAAAkRzJ5LgABRUU7FwBEAAABNxUABUk2L1MAACZLIUAbAF5YU2RYKjd6TQArUR'
    '1gXhsFPxoADxAFDh0KBQEAAAcjAAkAAAAcBAAAAAAAAAAAAAAAAAAAAAAAAAAAAA==');

/// 자율 수행 설정 창의 첫 탭 이름.
final _bossResult = _Mark(
    446,
    92,
    68,
    20,
    'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
    'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
    'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
    'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
    'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
    'AAAAAAAAAAAAAAAC5CPDc3OTg3N0pEAAAAAAAAAAAAAAAAAABYAAAAAAAAAAAAQj8+RUcA'
    'AAAARAAAAAAAPz0wMzAuAAAASDUAAAAAAAASgoKCgoKCgoKCgoJUAAAAf1MhGSZEgksAKY'
    'JfAAAAAAAAAGF7e3t4gIJsR1iCgg4GL32CgoKCgoJkAAByXgAAAAAAABKCgkQvMjQ1MjAt'
    'OD0AADaCgnFoanyCeE1mgmEAAAAAAAAACBUeGR5YgnFacoKCBAY1VD8uLyxQgm8AAG5eAA'
    'AAAAAAEYJ+MBUYGRkWFxUkKAAAO4JuSkRHWIKCgoKCYAAAAAAAAAAAAAAAEmKCYTtNf4Ib'
    'AAAdAAAAABWCcQAAb14AAAAAAAAQgoKCgoKCgoKCgoIxAABHgl8sHyRDgmo/XYJmAAAAAA'
    'AAAAANDi1ugmheeYKCgisAAAAAAAAAFYJzAABvbBEAAAAAAA6CgmJTVVdbWFlaUQ0AAEOC'
    'goJ/goKCQAA6gm0AAAAAAAATbYKCgoBFBBM+WIKCFwAAAAxHIgAWgnYAAHCCbCoAAAAAD4'
    'JsAAAAAAAAAAAAAAAABzZIT0dAQDUHACSCUQAAAAAAAAhKUjQlCAAAAAAJUm4EAAAAJYJQ'
    'ABWCcgAAcIKCPQAAAAAPgoJPQEZKREI8PEEnAAAALk9YU05OS0pMW4BIAAAAAAAAACpWRE'
    'BETEtNWmVzbAAAAAAqglIAGIJyAABzbh8AAAAAAAJqgoKCgoKCgn59gloAABpmgoKCgoKC'
    'goKCgmIAAAAAAAAAM3R+goKCgoKCgYKCAAAAACaCTgAQgWEAAHdhAAAAAAAAAAAMDRZHgm'
    'sfBw0OAAAAHU9dVVhdX15hZniCawAAAAAAAAAdVGFnYl5eXFhfgoIAAAAAJYJOAAAcEAAA'
    'dmIAAAAAAAAAAAAAADCCXgkAAAAAAAAEX4J2c3h5eHt9goJZAAAAAAAAADmCgnx5eHd2d3'
    'iBegAAAAdGgmQgFBYZLDJ7YQAAAAAAAEBYVFhccoKCY1pXWlYaAABngm5kaWlpamxqaD0A'
    'AAAAAAAAPIKCaWZlYmNmYl9TAAAjcIKCgnt6eXZtSH5iAAAAAAAAWXJsb3JzdXZzcW12ai'
    'EAAFyCfHZ7enx7fX2BUgAAAAAAAAAzgoJ7enp5eXt2eHMdAA5MTEtLS0k2IRgYclwAAAAA'
    'AAAAAgABAAABAAAAAAAAAAAAESgmKCsqKSkrLTIUAAAAAAAAAAAjKiYlIiYnJyYpJQAAAA'
    'AAAAAAAAAAAAAVEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
    'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
    'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA==');

final _autoSettings = _Mark(
    699,
    61,
    64,
    15,
    'MzEvMzMwLzEyNDU1NDIyMzI1ODg4OTk5Njc2NTY4ODk5Ozk1NTU0NDU2NTQ0MjEtMzgxMD'
    'E1NTEvLy0wLS0xMjM1OD07Ojw7Ozg2Nj1MUU5IPjY2ODg5OTo8QEI/OjUzMkVLPDlAQERA'
    'NjQ1MjY5Ojg0Mjk7PD05Oj47Njk9ODQ2SmlzdXRva2VOPk1mf4qAemtNOzg4OTk8RF5qVD'
    's2PEx4hm1nb2F0Wjk4OjU7U2dRPVNnX1VndHR2cWJpZ0k3OWCZtMK6paSbalKFp56TkJ+1'
    'gUY3ODg4PVCInGs8PFuKwdS9sbKUsHo9OTg2RICkfmiRooVsj7nDv7GeqJtiPDhNb5+9kG'
    'yVqnhfn8axnZ2z0JNMOT09Pk55vMuTWUhcl8zcxLfRx9WHPz07PV+y066fv8GNWGOfy8Kr'
    'vdu8bDs2Ok6KrWxDhrmfgp/Cx8XHxsSWVTo+SGmWtby2tqd8b5mwuru80MbXiEE+R3Kpv7'
    'W4uK6vi2J2q8fDt7XQwHQ6NDdSnMF7R4LDvqSszNvW2N/NrWU5Pluds594aIKcjXmbt8O/'
    't7+mzoxCO0qHvKSNoKyjooZvipuLkqSasrNwODQ4YLrhq22BtaCKrNnk2Nvs5bRhN0Fwwc'
    'erkYiVqKOCgavV1s3Os8GAREBFbamspauyu7OIY3mYn67BwMKaVDE5VI++vrilnal3ZaLb'
    '5ODg5/CpVzpHcK3BydXWy8Gug3miwb23t73EfERFQl2z19fV1djHjF2Ctriop67LpFcxRH'
    '60lGSDtL+yem2r3uTh3uTurV5CTFxtepG+xZx/dmeJvL6ejpa00odDQkFjyefm5+fkzo9k'
    'lLybb2h4u7dqNkZxflI3TXmgonVsnsXKx8jN0aJhR0tNTk1hlp5tSUZLaqHHxbm+xbJxRU'
    'RFY7bKyMjHx7iLWGulwLu3ureBRzM7QUI4NzpDV15RT2Jvc3Z1dHdrVUxOTUtKU3J2V0RE'
    'SE1fdHx6eXVjUUhFRVFocXNxcHFrXUdHWGVscGlYQTQzODQ1NTk7Ojs+QD9CREdKS0pKTU'
    '9NS0pLTU9UU0xJS0pIRkxSUE9NSUtIRUdJSEdKRkRHRkJAPT4/QkU7NTU2NTc4ODc6PT08'
    'PT8/QEBBQ0ZGRkhLS0pKS01MSUlKS0xKSklLTEtLSktNS0lKSUdGRkNCQkNCQkBAQD4/Oj'
    'o5OTg1ODg4Ozw+Pz9AQkNDREZISUpKSkpLTExMTExMTExLS0tNTU1NTUxMTExMS0pKSkhH'
    'RkVFRURCQUA/PTw8Ojk5');

/// 설정 창의 자율 수행 범위.
final _autoRange = _Mark(
    714,
    353,
    60,
    14,
    'NjQ2NzUzNDg1NDU0NTUzNDg1NDU1NDQzMzU1NjY0NTQyNTc3Njg1NDY1MzY1NDQzMzQzMT'
    'M0NTMyNTY1NTUzMzIwMTUzMjQzMzM0ODk3NDU1NDUyNDY2NjU1NTYyMTM3NzU1NDIzMzM0'
    'NjQxMDM2MjA0MjAwMDMxMzU4P0A8Oz1AOzg5RU9RU0xANTEzNDY2NUNGOTMyMT5IQj1FSE'
    'RCNy84QjwzPT88QkQ4ND9IPjI4QD80LzZdgY2MhX57ZUZVgpmXk41zTDQyNDY0NXN9RCsx'
    'RHKYjXuDhHtmQCxJbWNKZHJte2s8VX6NfVhYdmA8LzhmkMjSqZ+skFh3tsS3s7ytcD0xND'
    'MyUK26ZjU5Xqjc07zBx7KCRSlYm6GKqraxuopMk6OdrpOAonY/NDY4Qq28W2OjoGuFt7iq'
    'qrayeT4vNj5Ui7q9mmxMW6rQz8XF1buAQylbqcG4zM3Jy41as4linquPo3Q9NTMtOrC6TV'
    'iquIiQu9DZ1tCxdD0tP2eSrZSJp6VvWaq9vsfBx698QydSmq6lu7SruYpRn6aNpaCOoXQ/'
    'NzMvXb7HdGitvJKfzuLl4+PLhUEsTZKyn3ltiKOSYJS4xMi+u6N0QSxNjbnEyq+ito5Mic'
    'DHuJyaqHU9MjVMl7W1po+pnGyP1Obg4OLMgT4wU5WtoaemmqScZn+0v7KxuKt4PitLjL26'
    'saOmvJdZib/ZvZuor3Y7LzlxqoRynKesi1iI2Orj4ePLgT4vR2p4gLzBjHxyWXuytJ2is7'
    'J5QCpJkcGsmpeqxZtJXZXFlGGIqHg/Lzxpd1BBY4OQd1N8u8jCwMKtd0AwOUFBSZWXVEJA'
    'QGORop2eoZBiPC5Hgq+pn52ptYQzMmOTYzJeh2o+MzlFQTo4OklWT0BUcXd0cnRnUDoyNz'
    'czNGBdNTEwNT5Vb3p4blVBMzE9V3J8fn5+dVYxMUNXRzVGVUo2NjY3ODg2MzM2NTQ5Ojw8'
    'ODk4NTMzNjc3Mzw4MTMxNjQ0Nzo7ODQ1NTExNjo/Pz47NzQxMTM2NTI0NTUyNzQ1NTY3ND'
    'EvLjM2MzI0LzA0NjU1NDQ0MjMyMTMxNTYxLjEzMzM1NTExMzMzNTcyLzAwNDMyMTEyMjEy');

/// 자율 수행 범위와 헷갈리기 쉬운 줄들.
final _attackExcept = _Mark(
    714,
    207,
    60,
    14,
    'Ly0tLSwsLC0uLS0tLS0tLS0uLi4tLS0tLS0sLC0uLS0tLi4tLS4uLi4tLS0sLCwtLi4uLS'
    '0uLSwtLi4uLzAvLy8vLS0uLS0sLCwsLS4uLi4tLCwsLS0vLy8tLCwsLC0uLi4uLiwsLC0u'
    'Li4uLi4tLC4uLi8vLi4uOExSU1JTTT40O0NGRT07QkE2LzA5QUBDRUNSVjswOkQ9MDZHRD'
    'IsMDc/QUJKSlNJNC0yPDkwO05HLy0vVYifoJ2jrY1PeKW0s6ebnH5KKDl1q7aupomelUtX'
    'nrejbl18dDcpQ3mrrp6jjKWHQChOl2E0VYlzNSwrO1Jzr49sp7NRWHWLscfCwpxSKTZssM'
    'mkuqi9p12WvaCfoZKYijgkTpW1lYWwoLyZQC542o88YLGhSy0qPklpvZlbkbBeQ1BzpMDF'
    'yZpQLixFgaOOuqe2nmW2oEtorqqVhjgmUY6IRECYssmWU3CtvKaBhK2aRy4wY4qr08utpp'
    'Vygqe6sqayxJZOLSdDi7euyqe1oliXq3+QppOThzgqVZGGPj6dz+Wfb6CqgaC9rp1xLis4'
    'XJC1u7m9qXRflcrCmYSVr5JNKylNnsmkt5+4qUdeqsy7hnWWiTcnVpSKRkadutKZbIyQiJ'
    'yuuadmLCk3YbXJraO9x5BNaqW5s7TCx5pOLDVqq7iwxKW6qktTgMCkcYGhhjUlVZmeZmOi'
    'm7eRWpDMsZ+mxrhoLywwYLCvjH+au5tMP05aXGB9ppRQKkR6jnqXu5uwoFuOpr6yoaephT'
    'UnUpSxoJ20lLSQU4rGmXyCr6xlMSwvQm+KjYqMg2A6MS4uLi9GdHFFLT1VUEFUeXKMgEtx'
    'fIKCfYGGbjQpQWF5eXKEdZB4RFqKlI6Oim1DLS0vLjhKVVdRQjIuMC8tLS0zQUA1MDEyMC'
    '4wPEBKRzU7PD8/PUBFQDAtMTU7PDhBQUlEMzRFV1tZSzgvLS4vLSsnJicoKi0vLy8vLy8u'
    'KysuLy4tLi8uKyspKi4sKyoqKikoKi4uLSsrKywqKikqLi0pKCgoKi0uLy8vLi4uLi8vLy'
    '8vLy8vLy8uLi4uLi4uLi4vLy8vLy8vLy8vLi4uLi4uLi4vLy8vLy8vLy8vLy8vLy8vLy8v');

/// 기본 공격 사용 유지.
final _keepAttack = _Mark(
    714,
    415,
    60,
    14,
    'NDU3Nzc4ODY1Njg2NTk6ODYzNjk5OTk4ODg4OTk3Nzk9Pjw7OTc3ODg4OTg3Nzg4Nzg5OT'
    'Y1NTY4OTk5NDc3NjY1Njo8OTU3Nzc3ODc2Nzk5OTczMzMyNTg0NTk5NzU1NTY3NzU2ODc1'
    'NTc4OTk3NTg8PTs4ODg5NDc8QUI/P0VLST5GST45O0BEPjg5OTxBQ0JCRUU8PEVJSEZBQ0'
    'dEPTg2Nzg6OTVDU0g1OUlbZl9NQjk5MjlpnKmmjmt2e1t2jHBdXXiHZ0A0Q22VpaWkqqR2'
    'V4uvs6+ej5BuRTc5NEZ8bEFhimRAcJ+ur6iUcks7Mjdeh5G1vIyZmmqTxa6WmbK4gkY0P1'
    'hxjaiYm8KbVW6GmMPVvrmERjM5NVOpjUhzpGpRrsmgi5mxrGg9NDc7QDuFvZWln2qW2NLA'
    'xdLGhUk2Pk1Ud6aDe76lTUBRf8Pfz8GGRTA4OV2yj0d3tYRblsiznKm8o1s6Njc0MSd8uY'
    'eioXCSzNTU0cu9g0o5TniQq8awqsWjZ3iVqauovbuGSDM2PG28lUp1xrmMm9Ll3tvPomI7'
    'NzQyL0OftnGcpHqYw8nTyriyh087T4C2zc/T2cCEb63VwpaLr7aDSTQzSIvMtmZ6wbqctt'
    'Pg4t3RsnU+NjY/SITCmmKYpXmhyLGln5+hfk84QHC7z8LF2MJvTIG3xMHDyL5+RDA6ba++'
    'xJias4NUh7vMzMzBlFM3Mzhpn76XUVSQn2yRt45vbW5rWUM1RoW3nnl4oL6SSUZeaWpzk6'
    'x9RDJZoLWChKe+sHFarqyPhZGtrGs/NDlpjHpONUp5hVyCt7GnqqibcUY2PV6JnJ6iqZhm'
    'PzQ2OjY9Y4lzRjhYf3lRTXKYlGFFgKOurq2lhlU+NjdCSUA2NjxHS0FSam9wcnJpUz03Oj'
    '1OYGxvZFA7NTQzNTMzQVRSQj5GSkZAPEVSVUY0PlhxeHFgSz05NjYwMTU3NjUxMDMzMjEx'
    'MTIxMzY4ODc2NDQ0MDE1NTY2Nzc2Nzw/QEE+Ozs/PTkzMTQ0Ly40NzY0NTk4NTU1NTU2Nj'
    'Y2NjY1NDQ1NDQ0Nzc3Nzc3Nzc3Nzc3Nzc3Nzc3Oj9AQUFAQD8+PDg0MjI1ODg3Njc4OTk5');

/// 비경 탐험 창 제목.
final _dungeonList = _Mark(
    62,
    24,
    60,
    18,
    'IR4YHiIjIRoZIB8VEx8jHBoZGRcXGBceJB8SFCAkJCQlJB4aGhkZGRsaISAWFx8lJSQmHh'
    'gWICYjJB8VGig5Hh0jHC42GhpLVx0YJUJCQUJCQEIfDR5YShkiJCQlHTA+PT09PT09Ix1V'
    'SxwhGRgOKo5tERQXFyZcEXHFPRIhH5a7KxuxzSsJZsvLycrKw8VsLFrQpxkfJCQkEH/IxM'
    'fGxsfLXyTMsSULRGFWetnDYlthJjbXEX/dRw8eH6vSMBmtyi0LPXJxcG9wqNKqwcnWnxof'
    'JCQjD47Ug2tvb3ByMifLryMAkNPDwMDAvsfTUizUEHrZRQ4bHabMLRirxy4WFQ0PDwQJkd'
    'V6eJbRnxoeIyMjD43PcVRZWFpVEirFxpRAKER1oKuplmA+FjbTD3rZSAwSIKnMLhisxy0Z'
    'HxUSEBRc0L1INFnJoxofIyMjD4nUz9LS0dTNPSDB0+J7AFbBybi7yqBZeZ/TEHnUrJ6do8'
    'fFLRmtxyoQKUhOYZ3WwWqw1MvUnhkfJCMkD43Oa0tQUFdVL0TDuV4oJMm8SBQfac7AxM/U'
    'EHnUwb69wNDFLhuuyCsIadHS1MGPNgVieo3VpxoeJCMkEI/Vj3h7foSVtZHCrRkHK7+/Vj'
    'Q5ctWNOGPTEHvXXiInOLDJLRquxisLP2xQVUAjLDAfEDaffhgfJCMlEXu8ubu8urWpile+'
    'qSUdF0utxbu/xZMlAC3REHzaQQcVGafLLxuvxisWEgA2hqy8xcfBs6NwGBMkJCMlEzh8fn'
    '5/fnhnUFyskCUgFy90mKWfjWBNTmiyEHzaQg0YHKbMLxquxioZE1PM06+UgX+Qp8rRcBMi'
    'JCQlF0HDzM/Oz9LR19PQpCYeE3/RyMrLzNDW1c/PEHzaVRccKa7MMBquxisWFJHjdgUCAw'
    'MDAFLRwCUcJCQkF0rQoFVUVFVUUmvOricdFITYgE1RU1NUTXTTD4HcvbCwtNLPMxivxisY'
    'EHffoldHOTdDUIraohweJCQlFknRhhQSExUTDjrJrygdFITWbi4zNDQ1LV3VEV6en6Kjoa'
    'CVJRy00C8XGCGCxNTNw8HL1M2cNRAjJCQlFkvVzr27vL++u8DcsCYcEobdzcrMy8rMy83c'
    'GBIVFRYXFRUTERljcRwcIxQPMUxgfH9oUTsWEh8jJCQkGy+CiIuKiYyMiYqIYhkhFzZVVl'
    'dZWFdXVlZWIh8dHR4dHR0dIhwQDBgkIyQhFAwMDw8NDREcIyMiIiIkIhQODg4ODA4QDg4O'
    'DhslIxIKCgoNCwoLCw0NIiMjIiIiIiIiISIgHyIjIiMkJCUkIiMjJCMjIiIiIiIjJCMiIS'
    'IiISMkIyMjJCUkIyUmJSYoJiYmJicmIiIiIiIiIiIiIiEiIiEiIiIiIiMjIyMiIiIiIiIi'
    'IiIiIiIiIiIiIiMjJCQjJCQkJCQkJCQkJCQkJCUl');

/// 펼친 메뉴의 비경 탐험(흰 부분만).
final _dungeonIcon = _Mark(
    782,
    338,
    30,
    34,
    'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
    'AAAAAAAAAAAAAAAAAAAAAAAAAAAABAKQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAANCgZS'
    'XUEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABhXVRUdXlEAAAAAAAAAAAAAAAAAAAAAAAAAAA'
    'AAAFNVVTsAAQALBAAAAAAAAAAAAAAAAAAAAAAAAAAARVVTWS0AACQxNxMAAAAAAAAAAAAA'
    'AAAAAAAAAAAsW1VYOAAOUkgYGkwAAAAAAAAAAAAAAAAAAAAAABRaNiIeAAAcIR0lHzAQAA'
    'AAAAAAAAAAAAAAAAAAABdAABoyIygoLTI3MgAAAAAAAAAAAAAAAAAAAAAAAAAAAFSAgYB/'
    'f4CAbgAlVwIAAAAAAAAAAAAAAAAAAFU1ABIcAAAAAAAJJABEXzQAAAAAAAAAAAAAAAAAO1'
    'xOAFdCAAAAAAAJdgAkZUwAAAAAAAAAAAAAAAAAWlUbAGZNAAAAAAAMggAAKkoAAAAAAAAA'
    'AAAAAAAAKwAAAGpLAAAAAAAMgQAAAAAAAAAAAAAAAAAAAAAAAAgBAGZNAAAAAAAMfAA0VS'
    'AAAAAAAAAAAAAAAAAAQmBUAGFLAAAAAAANegZDXV0TAAAAAAAAAAAAAAAdYVxSAGpQAAAA'
    'AAASgQhJXWE4AAAAAAAAAAAAAAAfPjo0AEctAAAAAAABWgAsPz0MAAAAAAAAAAAAAAAAAA'
    'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAwY2FhZGFhZGVlZ2dkYmRjYWlOAAAAAAAA'
    'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
    'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
    'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
    'oPEQAAFwAAAAAQDAoAEAAAACcAAAkAJwALIR4gAAICN0MxTAAAAEFOPjgHQRQYQEs+Gy4Q'
    'NQMxHBgbAAAAJyksRAAAADs9LisKRSATNRgyLkMKOhE4GhYXACAzGAQdJgAAACs6MTMpPA'
    'AAMho0DCcPIgAIGxcbAAo8MyssGQAAABlANjczPQAAMkE2HjYNOgY1IBkYAEA9AAAWRwAA'
    'ACg9ExMlSAAARiEhJEALEBERAAIAAAAhICUhAAAAABIsGhsiLQAAIhoZHSYAAAAAAAAAAA'
    'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAA');

/// 비경 입장 확인 창 제목.
final _enterConfirm = _Mark(
    454,
    181,
    50,
    16,
    'MjIyMjIyMjIyMjIyMjIyMjIyMjIyMjExMTEyMjIyMjIyMjIxMTExMjIyMjIyMjIyMTEyMj'
    'IyMTExMjIyMTEyMjIyMjIyMjIxMTMxMTMzMjIvMTIyMi8xMzExMTAxMjIyMDExMTIzMywq'
    'LSssNDMxMjMsKCcnJygrMzAzNDQzNTAsMD01LS4yLTI1MysqKikwMzEtMDExMjIuRoeumF'
    'csP6qELlqBgHp9g3BerFIrNDIzQ0hq1Y9KRVi0bywvWJetgUEoVrFWKzE0Lk/O5cbd5WRE'
    '7qooj93X9+jYuXrtdi8yMzSa09by39G3evqPH2fi4c7ruzdm9W8rMzMtku9jLEfTsUbkqC'
    '09Omz3tEcwYPLjiC4yMGW94N3j0Hhm8alTv9NLNn7ydl7rbCszMy2T82goRNSyReWoLi1G'
    'wfPksk9e77lqMzApYuWzf5vqilXx8KjRpx8gS+yPW+xsLDQ0LkrE5Mvi52hF5qcrjOrla2'
    'bQzoTnZiYzMy5QzMuxwN9uVvOqTbDmaUaZ9GZf6mssNDQzLG60n49XIkLMmC+FnFtTX4OZ'
    'ccVeLDM0NVyUyPzdpY6Z8owhU8nr5e6kL2TrbS42NDI1ssNlZ21vfeGfMDNuxeXg2NvYo0'
    'QxNDE0pN7R2dTTyqDghik5iKeHZTUmaPFwLjU0MzO08M7Mzc3R+qUmVe/NblRMZK7xezAz'
    'NS5lzdnV1dXKx9+EJlrtjxghJiNStFYxNDQzMrjbiIeIhY/vpiZV7tl7bGtxvPJyLzU3ME'
    'eEi4mKi4mj+pElW/S5b3d2dnuEWDEzNDIyq+zd3d3e3e6bMDNvxuHh4OHTgDQzNjY1My0r'
    'KiwtJFjkiCdY2urn6Obn5+eKLjM0NTRBSkxLS0tLST80Myo1RElJRzsuMjU0NDQ1NDQzMz'
    'MyOEY9MzhFSUpKSkpKSz8zNDQ0NDAtLi4uLi4tMDQ0MzAuLy8vMTQ0NDQ0NDQ0NDQ0NDQz'
    'LjE1My4uLi4uLi4tMTQ0NDQ0NDQ0NDQ0NDQ0NDQ0NDQ1NTU1NDQ0NDQ0NDQ0NDQ0NDQ0ND'
    'Q0NDQ0NDQ0NDQ0NDQ=');

/// 미니맵 아래의 '나가기' 글자(흰 부분만).
final _leaveLabel = _Mark(
    12,
    113,
    24,
    13,
    'AAAAAAAACxUVFxcXFRonCwAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
    'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABAMABxQAAAAAAAUAAAAAAA04AAABOCY4'
    'cXtWQE0dYnJvVkMaAAAAAA9CAAAAPhkAACBLOU4AAABBUT8bAAAAAAlBAAABXlQAACRHMn'
    'kuAAFFRTsXAAAAAA5EAAABNxUABUk2L1MAACZLIUAbAAAAAAdeWFNkWCo3ek0AK1EdYF4b'
    'BT8aAAAAAAAPEAUOHQoFAQAAByMACQAAABwEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
    'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA');

/// 비경에서 '나가기' 대신 나오는 남은 시간의 첫 0(흰 부분만).
final _timerZero = _Mark(
    6,
    113,
    8,
    13,
    'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAbTx8AACwAFnBDbCA9ZABNOAA0ZmsSAFcgAB'
    '9tbAEAQE0AQlxnIQAAaVxoCCRnAAAAFQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=');

/// 단계 목록의 '1단계'(흰 부분만).
final _stage1 = _Mark(
    190,
    123,
    28,
    14,
    'AwAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
    'AAAAAAABZBPzUEDUpTVFFVLSlYCgg/REIpDk0iQj0AAAAwgoKCFx2CgnJzd0BKghATeICC'
    'cxuCQXJqAAAABQxcghoigiwAAQAAQoJkGwcIVoJmgjpvZwAAAAAAT4IZIYIeAAAAAEmCdR'
    '4AAEuCe4I7a2QAAAAAAFKCGR+CbVlcY25vghkAAABbcBaCPGphAAAAAABSghoOanZta2lR'
    'XYIbAAAAe4JzgjlrYwAAAAAAUoIaAmVBAAAAAESCGAAAPYJkY4I8bWUAAAAAAFOCGQSCWw'
    'ACBQIYLgMOXoJgABCCPWxlAAAAAABNghgFgoKBfX5/fHYaFHRLAQATgjxvaAAAAAAADhsC'
    'BkBUVVJRVFVRFgAAAAAAAh0KLSwAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
    'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=');

/// 단계 목록의 '6단계'(흰 부분만).
final _stage6 = _Mark(
    190,
    123,
    28,
    14,
    'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
    'AAAAAAAAAAAAAlDAAALD4/QUIsCUYFACcxMR4AMigiAAAAAABJghwAAIKCcXR6UyCCGQBv'
    'goKCBnBfUgAAAAAigjwAAACCQwAAAAAYgnAXAAA5glyCVk0AAAACgoJXIgAAgjUAAAAAH4'
    'KCLQAAJ4J7glNNAAAAXoJzdIJRAIJzRU1RYG6CIQAAADiCAmtZTQAAFYJLAAA9giVVeWxr'
    'alxSgh8AAABRgmGCVE4AAC2CFQAABYIuOE8AAAAAFYIgAAAOgm9XglVNAAANgmEAAFCCDl'
    't2AAAAAAAnAAA7gnYAAHRbSwAAAC6CgoKCPQBhgnd2dnZ2ch4AbloCAAB1XFIAAAAAAScw'
    'CQAAJlNTVlVXV1UTAAAAAAAADwgdAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
    'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=');

/// 왼쪽 목록의 [강화]·[지원]·[엽전] 1-5단계와 6-10단계(흰 부분만).
final _dungeonRows = [
  _Mark(
      23,
      162,
      79,
      14,
      'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
      'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
      'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
      'AAAFVmVgAPHBoaFwAAPgAAAAAsKwAAAD4AE2llMwAAAAAAAAAAAAAAAAAAAAAAAAAAABYa'
      'GhwYACUfAAACAAAAACkAPwAAAAAAAAAAAAAAAACCbDYKZ4J9e4I2AIIOAEZEgoJEQgyCJA'
      'RHgm4AAAAtgoJdAAAAAAAAP4KCgoJ8AD2CgoKCfQpvWQA3goKCMx2BIoIAAAAAAAAAAAAA'
      'AAAAggwAAAAAAAiCIgCCdUtObIKCcE4LgiEAAEdrAAAAAABgZgAAAAAAAE2CAAAAAABJfg'
      'AAAAAAaIAdAAABgmhbfR2CAAAAAAAAAAAAAAAAAIIQAAAAAABqgQAAgmoFAHCAgG0AAIJA'
      'AABLbAAAAAAATGoAAAAAAABSeBEpCgAATnUAAAAAAGeCYgAAAHyCgnsbggAAAAAAAAAAAA'
      'AAAACCEQAAZoKCaQAAAIIKAGt6AABxVwCCgkQATW0AAAAAAFJrAAAWEg8AVoKCgoJSAEeC'
      'PzM7TlCCXQAAAACCOSd5HYIAAAAAAAAAAAAAAAAAghEAADFSXUU4KyhSAABkggkJglIAgl'
      'cAAE1sAAAAAABSawBBgoKCADVgAAArgh0lfoKCgW9BgVQAAAAAgnFwehuCAAAAAAAAAAAA'
      'AAAAAIIQAAAUf3pmYXOCYAAAAEyCgk0AAIIiAABObQAAAAAAUmwAAAAAAAAgAQAAAIJAAF'
      'MAAAAAAG9cAAAAVYJXfnscggAAAAAAAAAAAAAAAACCDAAAdIIAAAAANoITAAADdnYFEjaC'
      'JQAATG0AAAAAAFNtAAAAAAAAb3cAAC6CGAOCAAAAAAAaEQAAWYImACd8HoIAAAAAAAAAAA'
      'AAAAAAgl4mACGCb1haX4JyAAB8goKCgYBQgiIAMX9sAAAAAABTbwAAAAAAAA6CgnqCUwAI'
      'gnJiYmFgYUIANoEjAAAngiKCAAAAAAAAAAAAAAAAAG59aQAAADA9PT8fAAAAAAAAAAAAAD'
      'oAEXyBRwAAAAAAAg8AAAAAAAAAACk4EQAAAD1JRUZMS081AAAAAAAAABcANwAAAAAAAAAA'
      'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
      'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAE53ekMAB2pMAAMJWIIeCAA/VgAA'
      'AEmCGgAAVk0AAAAAAAYfgkcGAACAAAAAAGckAABDYwAAAAAAWGBVV2M4GnwAAAAAeT4AAB'
      'SBAAA='),
  _Mark(
      23,
      222,
      79,
      14,
      'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
      'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
      'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
      'AAAENdTQcIEA8OCwAAEAAAAAAaGwAAABMAE1xgNQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAD'
      'EwAAAAADCw0LDgAADAAAAAABAAAOAAkAAAAAAACCgEYWX3R0eYI7CX8YAB8keX0nHgV7Lh'
      'NZgnQAAAAAAABGdQAAAAAAAABGgoJPAABKgn+CMgAUgoJ+foE4S3sACYGCgkgFgjJ0QwAA'
      'AAAAgioAAAAAABiCNAmCb0hjdX+CdmsbdC8AAE9wAAAAAAAjgjAAAAAAAAAAASuCXwAtgj'
      'cAU4IHH4IbAAAAAEiCKAAOFG5yNII0dUMAAAAAAIIiAAAAAABRggQCgncgFXKCgnEdAHk8'
      'AABQbwAAAAAAf4EoAAAAAAAAAAAAfVkAbWkAAACCQSWCAAAAAABFgnUAAABMgn2CMXVEAA'
      'AAAACCHwAATmZ7diAABoIfAFl9JCF4VwB8gjYATm8AAAAAXIJ+goIdABEVFQAAAH9YAIJK'
      'AAAAZFcogjoaHSI8a4EJAAAAWF0TgjJ1QgAAAAAAgiMAADFZYkAhFyVeBgBjeRAPdGAAfm'
      'kTAEtvAAAAHYJFAABzgk55fn8nAACBWQCCSAAAAF5bHH2Cgnx5Zmp4AAAAAHR3SYIubz8A'
      'AAAAAIIlAAAEaHZwcHJ9WgAABGCCgmYBAIIpAABMcwAAAEOCAAAAJ4IgAAAAAAAAgFwAcl'
      '4AAAB2TABSKwAAAABHgAAAABqCdnyCMnE+AAAAAACCIAAAYoIdAAAAO4IhAAAPdXkaEySC'
      'LQAATnIAAAAugikAAFSCAgAAAAAAAIJgAEOCEwApgh4AgjMAAAAADy0AACeCXgADgjdyPA'
      'AAAAAAglMSADOCb0xHVXh4AgNud4KCgoFagjMAI3JwAAAAAFyCb3WCPAAAAAAAAACCZAAA'
      'ZIJzglEAAIJ9UlJSUlZGAAeCXQAAAII2ekEAAAAAAGuCawIAEkJWY143AAAAEhcbHBcAAF'
      'kRIYGCVAAAAAAAIkdAEwAAAAAAAAAAJRkAAAAoOBYAAABXa2prbW51YQAAAAAAAAAnBkMe'
      'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
      'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAD1hWy0AB1BAAAoTTHkoEAA0SQAA'
      'ADZwGAAAQkAAAAAAAAQccjsFAABcCAAAAFEiAAA2SwAAAAAAQ05ISlUvEVwAAAAAXjMAAA'
      'tjAAA='),
  _Mark(
      23,
      282,
      79,
      14,
      'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
      'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
      'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
      'AAACAsJgAAAAAAAAAABgAAAAALDQAAAAcAADEtCwAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
      'AAAAAAAAAAAAAAAAAAAADwAAAAAAAAAAAAAAAACCgmIOXYJ6enhuD30lAAh2fHl9GwCBRh'
      'x1gm0AAAAngIJGAAAAAAAALIF4eH1wAC+CgIGCeQtqUwAxgXyCJBt3IIIAAAAAAAAAAAAA'
      'AAAAgh0AABgeZoIjFgCCJgBgggAAZHsAf0oAAFRwAAAAACF4awAAAAAAAE6CKBUdHgBJgi'
      'MVFxEAa28AAyItglc/fiCCAQAAAAAAAAAAAAAAAIIQAAAAAE5kAAAAgioAJoJVSn89AH5J'
      'AABPbgAAAAAATGkAAAAAAABUdAAAAAAATHcAAAAAAGWCbgAAAH6Cgn4fggEAAAAAAAAAAA'
      'AAAACCEgAAAABzWwAAAIImAAZQdXlhKCGCSAAAT2sAAAAAAFBtAAAAAAAAVIKCgoIkAEiC'
      'BwAAFSV7bQAAAACCUT99I4IBAAAAAAAAAAAAAAAAghIAAAAAgoIAAACCIgB/eoKCgYJdf0'
      'kAAFBsAAAAAABRawA7goKCAEeCKQNYggg0goKCgoJkgk8AAAAAglJNeiGCAQAAAAAAAAAA'
      'AAAAAIITAAAAL4J9cwAAgikAGjWBaUV5Z4JIAABPawAAAAAAUGwAABURDwASBwAAAIJBAF'
      'cdBAcAAHVcAAAAOYKAgnkeggAAAAAAAAAAAAAAAACCDgAAGYJJAIJiAIIrACl7OxcCNTpz'
      'MQAATGwAAAAAAFJsAAAAAAAAaE8AAAaCKQGCAAAAAAAxJwAAJYJMADd7IYIAAAAAAAAAAA'
      'AAAAAAgjgAAYJhAAANfyaCKwA5gj8tKSksTyUAAGZrAAAAAABXcgAAAAAAADOCZkqCfgAJ'
      'glAxNTU0OCMAOYJQAAAogiOCAAAAAAAAAAAAAAAAAIKCfAsAAAAAAAAAYRAAIHp2dHJ3eH'
      'c2KoKCXgAAAAAAIzMAAAAAAAAAFGRxRQAAAG59e3p6en5dAAACAAAAB0cRZgAAAAAAAAAA'
      'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAQAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
      'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAADiksNDUSAFEIAAUwKSUrJwBKFQAA'
      'ACk1EgAAKEQAAAAAACstLy4WAD0zAAAAOmJpZ1kxAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
      'AAAAA='),
  _Mark(
      23,
      343,
      79,
      14,
      'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
      'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAFiEbAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
      'JSEGAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
      'AAAIKCaQlTd25vd2oKdiIAAGd/gHMLAHI3HoKCZQAAAAAAACNqAAAAAAAAAD53czMAAB57'
      'gmgCAAZ9e3l5gC00cQAAdnZ5KwB8Jmc0AAAAAACCKQAALEB2gkQzAIIqAF2CAABkdQCCSw'
      'AAXG4AAAAAAAGCTQAAAAAAAAAgWIJdABSCVBd3ggAYgjwaHiEARIIAAEJCgmATgi15PQAA'
      'AAAAgg8AAAAATGgAAACCKAA2gjszfFMAf0wAAExuAAAAAABwgAAAAAAAAAAAAACCWQBddg'
      'AAAIIsF4IAAAAAAD2CggAAAE6CgoIoczgAAAAAAIITAAAAAG5eAAAAgiYAAEeBgF8RE4JJ'
      'AABPbQAAAABFgoKCWAAAAAAAAAAAglcAgkYAAABwSxmCCwAAAAZfgiQAAABXbzKCKnQ6AA'
      'AAAACCFAAAAACCggAAAIIhAHh3gX94gV58RgAAT2wAAAAFgmYRJ4JtQH5/gCEAAIJVAIJC'
      'AAAAXVAUgoKCgoJ/cncAAAAAbVoYgip0OgAAAAAAghYAAAAkgoJnAACCKQAfNIJwTHtggk'
      'cAAE9uAAAAP4IAAAAsgisPFxgAAACCVgB8SgAAAHZMAFo9ERMLAFCCAAAAAYKCgoIpdzoA'
      'AAAAAIIQAAACglcIgkwAgi0AI25HHA1MT4I9AABMbgAAADmCAAAAOIIAAAAAAAAAglcAU4'
      'AAAAiCJACCJwAAAAAeTgAAAHB7ByCCLHc6AAAAAACCKAAAgnYAACSCMIIuAD2CIwQJCA1F'
      'HwAAXG4AAAAAgoE8SYJZAAAAAAAAAIJgAACCd0eCdQAAgmAWGhweICAACoKCAgAAgjF6PA'
      'AAAAAAgoJ4FA4AAAAAAAB3HgArgoKCgoKCgkYsgoJlAAAAAABXfXk+AAAAAAAAAABVNAAA'
      'AF1wTwAAAIKCgoKCgoKCAAAiAAAAAF8WZzIAAAAAAAAIAgAAAAAAAAAAAAAAAAAAAAAAAA'
      'AAAAQJAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
      'AAAAAAAJJyYvMhAAMQAAABgaGRoSACUAAAAAETAAAAATKAAAAAAAFhwfIAUAJxwAAAApR0'
      'lJRSAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAe4JiX4JrAII0AD6CgoKCfyeAQAAA'
      'X4J8gjoATHgAAAAAMIKCgoJ1AHNbAAB0fExDRlCCZgAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
      'AAAAA='),
  _Mark(
      23,
      403,
      79,
      14,
      'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
      'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
      'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
      'AAAIKCdwACXHRlHwASdRAASF5ZV2BVAFRAJoKCWgAAABZeVSYAAAAAAAAUVFRWWU0AFF9f'
      'X2BbAVpHAB1fWFINDVgSdwAAAAAAAAAAAAAAAACCMAAAgmgnUYJqeoIdADZDdoJJUAt2WA'
      'AAXmoAAAARVoJpAAAAAAAAS4JVSlBHAEOCSkNGQQBwYgAZUFWCQSR9HYIAAAAAAAAAAAAA'
      'AAAAgg4AFYIAAACCYCmCIQAAAGh7ACaCgk4AAEtsAAAAAABOagAAAAAAAFJ4AAAAAABNeA'
      'AAAAAAZYJcAAAAfYKCeRuCAAAAAAAAAAAAAAAAAIIVAACCaR1QgnGCgiAAACCCgmowL4JQ'
      'AABQbQAAAAAATWcAAAAAAABVgl94WwAATHoAAAAAAHOALQAAAIJtYnoeggAAAAAAAAAAAA'
      'AAAACCFQAAHXt/cRsAA3UQAFCCSgB3ggBrVQAAUG0AAAAAAE5oACNnYF0AU4JaP4KCAD6C'
      'cG93gnOCUQAAAACCOC17IIIAAAAAAAAAAAAAAAAAghYAACBrFgAAAAByDwBkUgAAAC4Ad1'
      'kAAFBtAAAAAABOaAAUTUdGABYiAAAAgjYMYUc8OyYCe10AAAAYgoKCeBuCAAAAAAAAAAAA'
      'AAAAAIITAAA3gm5rcHF3giAAKXgAAAAAAFc+AABNbQAAAAAATmkAAAAAAABMJwAAAII2AH'
      'UAAAAAAFBCAAAAgGsJT3gbggAAAAAAAAAAAAAAAACCHgAAOoI3KCooO4IiADeCGgAAAAAa'
      'BgAATm4AAAAAAFJtAAAAAAAAUYIuDmqCAAKCIgAAAAAYCgAognkAACN8HoIAAAAAAAAAAA'
      'AAAAAAgoJoACyCgoKCgoKCHgAugoKCgoKCgksidoJrAAAAAABAVQAAAAAAAABIgoJ1DwAE'
      'goKCgoKCgmgAEjQAAAAYZhmCAAAAAAAAAAAAAAAAAC42KwAAAAAAAAAAAAAAAAAAAAAAAA'
      'AAADc0EAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
      'AAAAAAAAABIAAAAFAg8AAAAAAAAAAAAAAA8NAAAaGx0eIiQmBQAAAAAAAQAAAwIAABsAAA'
      'MAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAKYKCbjl7WkpmAAAAACeCgH6CYwBr'
      'ZgAKa2d0goJmaDkAAAAAKoKCgoKCOUuAAAB6goKCgoCCbwAAAAAAAAAAAAAAAAAAAAAAAA'
      'AAAAA='),
  _Mark(
      23,
      463,
      79,
      14,
      'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
      'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
      'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
      'AAAIKCeAAATGlaCwAHXAkAQ1tRTllSAEIuJ4KCVAAAAAAAAAA/AAAAAAAAAB5HQxUAAABM'
      'aD8AAABVW1lYXxwkUwAATkpJDwBVEEcdAAAAAACCSAAAeHU2YoBhgoIfAD1Vf4JYUAB2WQ'
      'AMcGwAAAAAAAB/bQAAAAAAAAA7f4JbAACCfU+CYwAYgmVRVVkRRYIAAHBwglUAgjB8PAAA'
      'AAAAgg0AF4IEAACCZCyCJAAAAF52AB54gk8AAEpsAAAAAABVggAAAAAAAAAAAACCVwBLgg'
      'AAFoIcF4IAAAAAAD2CZwAAAFSCc4ImdToAAAAAAIITAACCVwI1gnaAgiIAAAGCglImPYJQ'
      'AABObQAAAAAjgoJhGgAAAAAAAAAAglYAe08AAAB6RReCAAAAAABMglcAAABPgmqCJ3U6AA'
      'AAAACCEgAAHYKCgDMGMIIZADqCYyKCdQBuVQAAUG0AAAAAgoJEX4JHHlhYWgsAAIJTAIJB'
      'AAAAXU0XgmxgY2ltc3cAAAAAY04AgilzOgAAAAAAghIAABRpCQAAAABzEgByWAAAAEgCdl'
      'wAAE9rAAAANYIGAABDgj1FTEsJAACCVQCCRgAAAG9QAGNYQEA8IFmCAAAAAIKCeYIjbzkA'
      'AAAAAIIRAAA3gmJeZ2hvgh8AMWsAAAAAAGZLAABPbQAAAEGCAAAAJIIAAAAAAAAAglUAZW'
      '0AAACCMgBwIgAAAAA0cAAAAEmCM0OCJ3E5AAAAAACCDwAAN4I5LS4qOoIjADiCBQAAAAAO'
      'AAAAUWwAAAAIglsDEoJ7AAAAAAAAAIJbABiCTAtmggAAgkcAAAAAAQoAAHqCJAAAgit0Og'
      'AAAAAAgoBdADKCeXRzcnqCIQA1goKCgoKCgkojaoJpAAAAAByCgoJxAAAAAAAAAAB+UwAA'
      'LYKCfxIAAIKCgoKCgoJ2AAJiDwAAAIIpdjwAAAAAADE/NAAAISIkISgoIwAAAB8hICInIC'
      'EKBjk6EgAAAAAAAAQAAAAAAAAAAAAAAAAAAAAAAAAAAAAdJSYoJykpIQAAAAAAAAAAAAkA'
      'AAAAAAAAAAIAAAAAAAAAAAAAAAAAAAAAAAAAAAAGBggMDxMXAAAAAAAAAAAAAAAAAAIAAA'
      'AAAAAAAgQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAGIKCWhNoWkZhAAAAACmCgIKCUwBm'
      'YQAQdG9ygoFpdT0AAAAAJoKCgYKCOkt9AACAgoKCgoKCbQAAAAAAAAAAAAAAAAAAAAAAAA'
      'AAAAA='),
].map((mark) => mark.soft).toList();

/// 프리셋 창 제목.
final _presets = _Mark(
    704,
    316,
    30,
    14,
    'KCgnJycoKCgoKCgoKSkpKSgoKCgoKCgoKCgoKCgoKSgmJSYmJycnJikqKiknKCYiJicnJS'
    'QnJiYkJScnKCkmISEhIB8fIyomIyMhIis4LycoLC4qLy8yLSUmJiRfp6Sopp6ecDGAra6t'
    'h0a0Zh4xl2Espo2qXx4mJB9ix/fItebWgix/q6jO2lPVdhc9256M7Z7TcR0nJiYeVN9ZMc'
    '18JCokIhh61lPWdhFk+sev7pfKbhwmJyYybu9yTuGSNy+JsbLd3mLVdEfN2MWl4JzLcRwl'
    'Jh505fbi3vHsqDXJ2pqXcU3SbXarNVay1Y3PcBwmKCY7XlpcXlldSS7GqyQcIFnadyEcHE'
    'jUv1+XUyMpJDaIoJ2ampubk0/C3qaqs8TqdR9qp9/S0cugUycoIzSTsq6urq+ysVZ7n5ym'
    'nHi8aC61xJNFRYq5cCEmJiQjJCUiIiMlKSciJCMgICM9MSc7LSEhIR8xMyUmJiQiIyQiIi'
    'MjIyQjIyMiJCQgIyUfICQlJSUjISYmJiUlJSUlJSUlJSUlJSUlJSUlJSUlJSUlJSYmJSUm');

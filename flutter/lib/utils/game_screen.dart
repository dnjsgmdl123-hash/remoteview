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

  /// 모두 정산을 누른 뒤의 확인 창. 제목과 청록색 버튼이 모두 맞아야 한다.
  late final bool isSettleConfirm =
      isExchange && _hasConfirmButton && _confirm.score(_lum) > 0.8;

  bool get _hasConfirmButton {
    final (r, g, b) = _median(432, 346, 532, 366);
    return b - r > 40 && g - r > 30;
  }

  /// 창이 열려 있지 않은 평소 게임 화면.
  late final bool isMain = _usable &&
      !isEvent &&
      !isExchange &&
      !isReward &&
      !isHunt &&
      !isQuest &&
      _icon.score(_white) > 0.5;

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

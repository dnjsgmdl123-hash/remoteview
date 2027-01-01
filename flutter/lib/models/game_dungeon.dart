import 'package:flutter_hbb/models/platform_model.dart';
import 'package:get/get.dart';

/// 1단계부터의 입장 전투력. 강화, 지원, 엽전이 모두 같다.
const _powers = [
  38500, 87000, 175000, 225000, 280000, //
  335000, 385000, 490000, 590000, 695000
];

/// 비경 탐험 목록에 나오는 순서.
enum DungeonKind {
  enhance('강화'),
  support('지원'),
  coin('엽전');

  final String label;
  const DungeonKind(this.label);
}

/// 들어갈 일일비경의 종류와 단계(1~10).
class DungeonChoice {
  final DungeonKind kind;
  final int level;
  const DungeonChoice(this.kind, this.level)
      : assert(level >= 1 && level <= 10);

  static const initial = DungeonChoice(DungeonKind.enhance, 8);

  /// 왼쪽 목록에서 이벤트를 뺀 순서.
  int get row => kind.index * 2 + (level > 5 ? 1 : 0);

  /// 단계 목록에서 위에서부터의 순서.
  int get slot => (level - 1) % 5;

  String get label => '[${kind.label}] $level단계';

  static String rowLabel(int row) =>
      '[${DungeonKind.values[row ~/ 2].label}] ${row.isEven ? '1-5' : '6-10'}단계';

  /// 같은 순서의 단계를 지닌 채 다른 비경으로 바꾼다.
  DungeonChoice withRow(int row) =>
      DungeonChoice(DungeonKind.values[row ~/ 2], (row.isEven ? 1 : 6) + slot);

  DungeonChoice withSlot(int slot) =>
      DungeonChoice(kind, (level > 5 ? 6 : 1) + slot);

  String levelLabel(int slot) {
    final other = withSlot(slot).level;
    final power = '${_powers[other - 1]}'
        .replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},');
    return '$other단계 전투력 $power';
  }

  String encode() => '${kind.name}:$level';

  static DungeonChoice decode(String text) {
    final parts = text.split(':');
    final kind =
        DungeonKind.values.firstWhereOrNull((k) => k.name == parts.first);
    final level = int.tryParse(parts.last);
    if (kind == null || level == null || level < 1 || level > 10) {
      return initial;
    }
    return DungeonChoice(kind, level);
  }
}

/// 골라 둔 일일비경. 편의기능과 스케줄이 함께 쓴다.
class DungeonSetting {
  final String Function() _load;
  final Future<void> Function(String value) _save;
  final Rx<DungeonChoice> choice = DungeonChoice.initial.obs;

  DungeonSetting(this._load, this._save);

  /// 저장하지 않는 것. 시험에 쓴다.
  factory DungeonSetting.memory() {
    var saved = '';
    return DungeonSetting(() => saved, (value) async => saved = value);
  }

  /// 저장된 값을 다시 읽는다. 다른 창에서 바꿨을 수 있다.
  void refresh() {
    final next = DungeonChoice.decode(_load());
    if (next.encode() != choice.value.encode()) choice.value = next;
  }

  Future<void> set(DungeonChoice next) async {
    choice.value = next;
    await _save(next.encode());
  }
}

const _kDungeonOption = 'remoteview-game-dungeon';

final dungeonSetting = DungeonSetting(
    () => bind.mainGetLocalOption(key: _kDungeonOption),
    (value) => bind.mainSetLocalOption(key: _kDungeonOption, value: value));

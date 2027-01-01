import 'package:flutter/material.dart';
import 'package:flutter_hbb/models/game_dungeon.dart';
import 'package:get/get.dart';

/// 편의기능 창들이 함께 쓰는 작은 고르기 칸.
class GameDropdown extends StatelessWidget {
  final int value;
  final int count;
  final String Function(int) label;
  final ValueChanged<int>? onChanged;

  /// 주어진 폭을 다 쓴다.
  final bool expanded;
  const GameDropdown(
      {Key? key,
      required this.value,
      required this.count,
      required this.label,
      required this.onChanged,
      this.expanded = false})
      : super(key: key);

  @override
  Widget build(BuildContext context) => Container(
        height: 30,
        padding: const EdgeInsets.only(left: 8, right: 2),
        decoration: BoxDecoration(
            color: Colors.white,
            border: Border.all(color: const Color(0x22000000)),
            borderRadius: BorderRadius.circular(8)),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<int>(
            value: value,
            isDense: true,
            isExpanded: expanded,
            iconSize: 18,
            iconEnabledColor: Colors.black54,
            focusColor: Colors.transparent,
            menuMaxHeight: 280,
            dropdownColor: Colors.white,
            // 앱의 글꼴을 그대로 쓴다.
            style: Theme.of(context)
                .textTheme
                .bodyMedium
                ?.copyWith(color: Colors.black87, fontSize: 12),
            items: [
              for (var i = 0; i < count; i++)
                DropdownMenuItem(
                    value: i,
                    child: Text(label(i), overflow: TextOverflow.ellipsis)),
            ],
            onChanged: onChanged == null
                ? null
                : (v) {
                    if (v != null && v != value) onChanged!(v);
                  },
          ),
        ),
      );
}

/// 일일비경의 종류와 단계를 고르는 줄.
class GameDungeonPicker extends StatelessWidget {
  final DungeonSetting setting;
  final bool enabled;
  const GameDungeonPicker(
      {Key? key, required this.setting, this.enabled = true})
      : super(key: key);

  @override
  Widget build(BuildContext context) => Obx(() {
        final choice = setting.choice.value;
        return Padding(
          padding: const EdgeInsets.only(top: 2, bottom: 6),
          child: Row(children: [
            SizedBox(
              width: 122,
              child: GameDropdown(
                  key: const ValueKey('dungeon-row'),
                  expanded: true,
                  value: choice.row,
                  count: DungeonKind.values.length * 2,
                  label: DungeonChoice.rowLabel,
                  onChanged: enabled
                      ? (row) => setting.set(choice.withRow(row))
                      : null),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: GameDropdown(
                  key: const ValueKey('dungeon-level'),
                  expanded: true,
                  value: choice.slot,
                  count: 5,
                  label: choice.levelLabel,
                  onChanged: enabled
                      ? (slot) => setting.set(choice.withSlot(slot))
                      : null),
            ),
          ]),
        );
      });
}

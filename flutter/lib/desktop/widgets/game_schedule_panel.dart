import 'package:flutter/material.dart';
import 'package:flutter_hbb/desktop/widgets/game_dungeon_picker.dart';
import 'package:flutter_hbb/desktop/widgets/send_button.dart';
import 'package:flutter_hbb/models/game_schedule.dart';
import 'package:flutter_hbb/models/game_tasks.dart';
import 'package:get/get.dart';

String scheduleHour(int hour) =>
    '${hour < 12 ? '오전' : '오후'} ${hour % 12 == 0 ? 12 : hour % 12}시';

String scheduleMinute(int minute) => '${'$minute'.padLeft(2, '0')}분';

/// 기능마다 매일 실행할 시각을 정하는 창.
class GameSchedulePanel extends StatelessWidget {
  final GameSchedule schedule;
  final GameTasks tasks;
  final VoidCallback onClose;
  const GameSchedulePanel(
      {Key? key,
      required this.schedule,
      required this.tasks,
      required this.onClose})
      : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Material(
      elevation: 8,
      color: kSoftNeutral1,
      borderRadius: BorderRadius.circular(14),
      child: SizedBox(
        width: 360,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
          child: Obx(() {
            final on = schedule.enabled.value;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  const Expanded(
                      child: Text('스케줄 모드',
                          style: TextStyle(
                              color: Colors.black87,
                              fontSize: 15,
                              fontWeight: FontWeight.w600))),
                  IconButton(
                      tooltip: '닫기',
                      iconSize: 16,
                      color: Colors.black54,
                      onPressed: onClose,
                      icon: const Icon(Icons.close)),
                ]),
                const Text('켜 두면 연결된 모든 PC에서 매일 저절로 실행합니다',
                    style: TextStyle(color: Colors.black54, fontSize: 11)),
                const SizedBox(height: 10),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                      backgroundColor: on ? Colors.black54 : kSoftPrimary,
                      foregroundColor: Colors.white),
                  onPressed: () => schedule.setEnabled(!on),
                  child: Text(on ? '스케줄 끄기' : '스케줄 켜기'),
                ),
                const Divider(height: 22),
                // 창이 낮으면 이 목록이 안에서 움직인다.
                ConstrainedBox(
                  constraints: BoxConstraints(
                      maxHeight: (MediaQuery.of(context).size.height - 330)
                          .clamp(120.0, 600.0)),
                  child: SingleChildScrollView(
                    child: Column(children: [
                      for (final task in GameSchedule.tasks) ...[
                        _row(task),
                        if (task == GameTask.dungeon)
                          GameDungeonPicker(setting: tasks.dungeon),
                      ],
                    ]),
                  ),
                ),
                const Divider(height: 18),
                _status(on),
                const SizedBox(height: 4),
                const Text(
                    'RemoteView가 연결돼 있고 게임이 평소 화면이어야 합니다. '
                    '결과는 편의기능의 기록에 남습니다.',
                    style: TextStyle(color: Colors.black54, fontSize: 11)),
              ],
            );
          }),
        ),
      ),
    );
  }

  Widget _status(bool on) {
    // 실행이 시작되거나 끝나면 다음 시각을 다시 계산한다.
    tasks.running.value;
    final now = DateTime.now();
    final next = schedule.next(now);
    final String text;
    if (!on) {
      text = '꺼져 있습니다. 스케줄 켜기를 눌러야 실행됩니다';
    } else if (next == null) {
      text = '체크한 기능이 없습니다';
    } else {
      final (at, tasks) = next;
      text = '다음 실행: ${at.day == now.day ? '오늘' : '내일'} '
          '${scheduleHour(at.hour)} ${scheduleMinute(at.minute)} '
          '${tasks.map((t) => t.label).join(', ')}';
    }
    return Text(text,
        style: TextStyle(
            color:
                on && next != null ? const Color(0xFF1F7A48) : Colors.black87,
            fontSize: 12));
  }

  Widget _row(GameTask task) {
    final plan = schedule.plan(task);
    final note = switch (task) {
      GameTask.exchange || GameTask.event => '레드닷이 있을 때만 실행',
      GameTask.dungeon => '끝나면 사냥터로 보냄',
      GameTask.boss => '오후 8시 50분~9시만\n끝나면 사냥터로 보냄',
      _ => null,
    };
    void toggle() => schedule.setPlan(task, on: !plan.on);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(children: [
        Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: toggle,
            child: Row(children: [
              SizedBox(
                width: 28,
                height: 32,
                child: Checkbox(
                    value: plan.on,
                    activeColor: kSoftPrimary,
                    onChanged: (_) => toggle()),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(task.label,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: Colors.black87, fontSize: 13)),
                      if (note != null)
                        Text(note,
                            style: const TextStyle(
                                color: Colors.black54, fontSize: 11)),
                    ]),
              ),
            ]),
          ),
        ),
        if (GameSchedule.isHourly(task))
          const Text('1시간마다 확인',
              style: TextStyle(color: Colors.black87, fontSize: 12))
        else ...[
          GameDropdown(
              key: ValueKey('hour-${task.name}'),
              value: plan.hour,
              count: 24,
              label: scheduleHour,
              onChanged: (hour) =>
                  schedule.setPlan(task, minute: hour * 60 + plan.minute % 60)),
          const SizedBox(width: 6),
          GameDropdown(
              key: ValueKey('minute-${task.name}'),
              value: plan.minute % 60,
              count: 60,
              label: scheduleMinute,
              onChanged: (minute) =>
                  schedule.setPlan(task, minute: plan.hour * 60 + minute)),
        ],
      ]),
    );
  }
}

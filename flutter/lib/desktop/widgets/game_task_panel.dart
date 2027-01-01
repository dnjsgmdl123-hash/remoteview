import 'package:flutter/material.dart';
import 'package:flutter_hbb/desktop/widgets/game_dungeon_picker.dart';
import 'package:flutter_hbb/desktop/widgets/send_button.dart';
import 'package:flutter_hbb/models/game_tasks.dart';
import 'package:get/get.dart';

const _kDeep = Color(0xFFD93A50);

/// 멀티뷰 막대의 편의기능 버튼.
class GameTaskButton extends StatelessWidget {
  final bool running;
  final bool open;
  final VoidCallback onTap;
  const GameTaskButton(
      {Key? key,
      required this.running,
      required this.open,
      required this.onTap})
      : super(key: key);

  @override
  Widget build(BuildContext context) => _BarToggle(
      icon: Icons.checklist,
      label: running ? '편의기능 진행 중' : '편의기능',
      tooltip: '할 일을 골라 PC마다 차례로 실행합니다',
      active: running,
      open: open,
      onTap: onTap);
}

/// 편의기능 왼쪽의 스케줄 모드 버튼. 켜져 있으면 색이 찬다.
class GameScheduleButton extends StatelessWidget {
  final bool enabled;
  final bool open;
  final bool narrow;
  final VoidCallback onTap;
  const GameScheduleButton(
      {Key? key,
      required this.enabled,
      required this.open,
      required this.onTap,
      this.narrow = false})
      : super(key: key);

  @override
  Widget build(BuildContext context) => _BarToggle(
      icon: Icons.schedule,
      label: narrow
          ? null
          : enabled
              ? '스케줄 켜짐'
              : '스케줄 모드',
      tooltip: '기능마다 매일 실행할 시각을 정합니다',
      active: enabled,
      open: open,
      onTap: onTap);
}

class _BarToggle extends StatelessWidget {
  final IconData icon;
  final String? label;
  final String tooltip;
  final bool active;
  final bool open;
  final VoidCallback onTap;
  const _BarToggle(
      {required this.icon,
      required this.label,
      required this.tooltip,
      required this.active,
      required this.open,
      required this.onTap});

  @override
  Widget build(BuildContext context) {
    final color = active
        ? Colors.white
        : open
            ? _kDeep
            : Colors.black87;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: active
            ? kSoftPrimary
            : open
                ? const Color(0x24FF5569)
                : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 15, color: color),
              if (label case final label?) ...[
                const SizedBox(width: 5),
                Text(label, style: TextStyle(color: color, fontSize: 12)),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}

/// 진행 중인 칸을 덮어, 마우스가 섞여 엉뚱한 곳이 눌리지 않게 한다.
class GameTaskShield extends StatelessWidget {
  final GameTasks tasks;
  final String id;
  const GameTaskShield({Key? key, required this.tasks, required this.id})
      : super(key: key);

  @override
  Widget build(BuildContext context) => Obx(() {
        if (tasks.currentId.value != id) return const SizedBox.shrink();
        return MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: tasks.stop,
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Container(
                margin: const EdgeInsets.all(8),
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                    color: const Color(0xCC222222),
                    borderRadius: BorderRadius.circular(14)),
                child: const Text('편의기능 진행 중 · 화면을 누르면 멈춥니다',
                    style: TextStyle(color: Colors.white, fontSize: 12)),
              ),
            ),
          ),
        );
      });
}

/// 할 일과 PC 를 고르고 결과를 보는 창.
class GameTaskPanel extends StatefulWidget {
  final GameTasks tasks;
  final List<GameTarget> Function() targets;
  final VoidCallback onClose;
  const GameTaskPanel(
      {Key? key,
      required this.tasks,
      required this.targets,
      required this.onClose})
      : super(key: key);

  @override
  State<GameTaskPanel> createState() => _GameTaskPanelState();
}

class _GameTaskPanelState extends State<GameTaskPanel> {
  final Set<GameTask> _picked = {};
  final Set<String> _excluded = {};

  void _run(List<GameTarget> targets) {
    widget.tasks.start(
        targets.where((t) => !_excluded.contains(t.id)).toList(), {..._picked});
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      elevation: 8,
      color: kSoftNeutral1,
      borderRadius: BorderRadius.circular(14),
      child: SizedBox(
        width: 350,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
          child: Obx(() {
            final running = widget.tasks.running.value;
            final targets = widget.targets();
            final ready = _picked.isNotEmpty &&
                targets.any((t) => !_excluded.contains(t.id));
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  const Expanded(
                      child: Text('편의기능',
                          style: TextStyle(
                              color: Colors.black87,
                              fontSize: 15,
                              fontWeight: FontWeight.w600))),
                  IconButton(
                      tooltip: '닫기',
                      iconSize: 16,
                      color: Colors.black54,
                      onPressed: widget.onClose,
                      icon: const Icon(Icons.close)),
                ]),
                // 창이 낮으면 이 목록이 안에서 움직인다.
                ConstrainedBox(
                  constraints: BoxConstraints(
                      maxHeight: (MediaQuery.of(context).size.height - 440)
                          .clamp(120.0, 600.0)),
                  child: SingleChildScrollView(
                    child: Column(children: [
                      for (final task in GameTask.values) ...[
                        _check(
                            '${task.label} 기능',
                            task.description,
                            _picked.contains(task),
                            running
                                ? null
                                : (on) => setState(() => on
                                    ? _picked.add(task)
                                    : _picked.remove(task))),
                        if (task == GameTask.dungeon)
                          GameDungeonPicker(
                              setting: widget.tasks.dungeon, enabled: !running),
                      ],
                    ]),
                  ),
                ),
                const Divider(height: 18),
                const Text('실행할 PC',
                    style: TextStyle(color: Colors.black54, fontSize: 12)),
                if (targets.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Text('연결된 PC가 없습니다',
                        style: TextStyle(color: Colors.black87, fontSize: 12)),
                  ),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 150),
                  child: SingleChildScrollView(
                    child: Column(children: [
                      for (final t in targets)
                        _check(
                            t.name,
                            null,
                            !_excluded.contains(t.id),
                            running
                                ? null
                                : (on) => setState(() => on
                                    ? _excluded.remove(t.id)
                                    : _excluded.add(t.id))),
                    ]),
                  ),
                ),
                const SizedBox(height: 8),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                      backgroundColor: running ? Colors.black54 : kSoftPrimary,
                      foregroundColor: Colors.white),
                  onPressed: running
                      ? widget.tasks.stop
                      : ready
                          ? () => _run(targets)
                          : null,
                  child: Text(running ? '중지' : '실행'),
                ),
                const SizedBox(height: 10),
                GameTaskLogView(tasks: widget.tasks),
              ],
            );
          }),
        ),
      ),
    );
  }

  Widget _check(String title, String? description, bool value,
          ValueChanged<bool>? onChanged) =>
      InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onChanged == null ? null : () => onChanged(!value),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(children: [
            SizedBox(
              width: 28,
              height: 24,
              child: Checkbox(
                  value: value,
                  activeColor: kSoftPrimary,
                  onChanged:
                      onChanged == null ? null : (on) => onChanged(on == true)),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: Colors.black87, fontSize: 13)),
                    if (description != null)
                      Text(description,
                          style: const TextStyle(
                              color: Colors.black54, fontSize: 11)),
                  ]),
            ),
          ]),
        ),
      );
}

/// 시간이 찍힌 기록. 높이가 정해져 있어 많아지면 안에서만 움직인다.
class GameTaskLogView extends StatefulWidget {
  final GameTasks tasks;
  const GameTaskLogView({Key? key, required this.tasks}) : super(key: key);

  @override
  State<GameTaskLogView> createState() => _GameTaskLogViewState();
}

class _GameTaskLogViewState extends State<GameTaskLogView> {
  final _scroll = ScrollController();
  late final Worker _worker;

  @override
  void initState() {
    super.initState();
    _worker = ever(widget.tasks.logs, (_) => _follow());
    _follow();
  }

  /// 맨 아래를 보고 있을 때만 새 기록을 따라간다. 지난 기록을 읽는 중이면 둔다.
  void _follow() {
    final atEnd = !_scroll.hasClients ||
        _scroll.position.pixels >= _scroll.position.maxScrollExtent - 24;
    if (!atEnd) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  @override
  void dispose() {
    _worker.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 창이 낮으면 기록 칸을 줄여 화면 밖으로 나가지 않게 한다.
    final height =
        (MediaQuery.of(context).size.height - 705).clamp(70.0, 160.0);
    return Obx(() {
      final logs = widget.tasks.logs.toList();
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Expanded(
              child: Text('기록',
                  style: TextStyle(color: Colors.black54, fontSize: 12))),
          if (logs.isNotEmpty)
            InkWell(
              onTap: widget.tasks.logs.clear,
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 4),
                child: Text('지우기',
                    style: TextStyle(color: Colors.black54, fontSize: 12)),
              ),
            ),
        ]),
        const SizedBox(height: 4),
        Container(
          height: height,
          decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(color: const Color(0x22000000)),
              borderRadius: BorderRadius.circular(8)),
          child: logs.isEmpty
              ? const Center(
                  child: Text('아직 기록이 없습니다',
                      style: TextStyle(color: Colors.black38, fontSize: 12)))
              : Scrollbar(
                  controller: _scroll,
                  thumbVisibility: true,
                  child: ScrollConfiguration(
                    behavior: ScrollConfiguration.of(context)
                        .copyWith(scrollbars: false),
                    child: ListView.builder(
                      controller: _scroll,
                      padding: const EdgeInsets.fromLTRB(8, 4, 14, 4),
                      itemCount: logs.length,
                      itemBuilder: (_, i) => _line(logs[i]),
                    ),
                  ),
                ),
        ),
      ]);
    });
  }

  Widget _line(GameTaskLog log) {
    final color = switch (log.level) {
      GameTaskLogLevel.step => Colors.black54,
      GameTaskLogLevel.done => const Color(0xFF1F7A48),
      GameTaskLogLevel.error => _kDeep,
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(log.clock,
            style: const TextStyle(color: Colors.black45, fontSize: 11)),
        const SizedBox(width: 6),
        Expanded(
            child:
                Text(log.text, style: TextStyle(color: color, fontSize: 11))),
      ]),
    );
  }
}

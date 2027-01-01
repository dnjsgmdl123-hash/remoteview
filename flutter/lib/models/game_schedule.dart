import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_hbb/models/game_tasks.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:get/get.dart';

/// 기능 하나를 매일 언제 할지. [minute] 은 자정부터 센 분이다.
class SchedulePlan {
  final bool on;
  final int minute;

  /// 마지막으로 바꾼 때. 이보다 앞선 시각은 지난 것으로 본다.
  final DateTime? changed;
  const SchedulePlan(this.on, this.minute, [this.changed]);

  int get hour => minute ~/ 60;
}

/// 비경이나 보스존에 가 있어, 끝나면 사냥터로 보낼 PC.
class _Away {
  final GameTask task;
  final DateTime since;
  DateTime checked;

  /// 평소 화면이 아니라고 잇달아 확인한 횟수.
  int unknown = 0;

  /// 끝난 보스존에서 나오려고 해 본 횟수.
  int leaves = 0;

  /// '토벌 결과' 가 떠 있는지.
  bool ended = false;
  _Away(this.task, this.since) : checked = since;
}

/// 켜 두면 거래소와 이벤트는 매시간, 나머지는 매일 정한 시각에 시작한다.
/// 비경이나 보스존이 끝난 PC 는 사냥터로 보낸다.
class GameSchedule {
  /// 다른 기능이 끝나거나 연결되기를 이만큼만 기다린다.
  static const wait = Duration(minutes: 5);

  /// 비경·보스가 끝났는지 화면을 보는 간격.
  static const watchEvery = Duration(minutes: 1);

  /// 이보다 오래 돌아오지 않으면 그만 본다.
  static const watchLimit = Duration(hours: 12);

  /// 보스를 잡는 동안에는 거래소와 이벤트 창을 열지 않는다.
  static const bossTime = Duration(minutes: 30);

  /// 스케줄로 할 수 있는 기능. 사냥터는 비경과 보스 뒤에 저절로 보낸다.
  static final tasks = [
    for (final task in GameTask.values)
      if (task != GameTask.hunt) task
  ];

  /// 보스는 21:00~21:05 이다. 이때가 되면 화면을 눌러 마을로 나온다.
  static const bossEnd = 21 * 60 + 6;
  static const _maxLeaves = 10;

  /// 시각을 정하지 않고 매시간 레드닷을 보는 기능.
  static bool isHourly(GameTask task) =>
      task == GameTask.exchange || task == GameTask.event;

  static SchedulePlan _default(GameTask task) => isHourly(task)
      ? const SchedulePlan(true, 0)
      : task == GameTask.boss
          ? const SchedulePlan(true, 20 * 60 + 52)
          : const SchedulePlan(false, 9 * 60);

  final String Function() _load;
  final Future<void> Function(String value) _save;
  String? _raw;
  DateTime? _enabledAt;
  final Set<String> _done = {};
  final Map<String, _Away> _away = {};
  bool _busy = false;

  final RxBool enabled = false.obs;
  final RxMap<GameTask, SchedulePlan> plans =
      {for (final task in GameSchedule.tasks) task: _default(task)}.obs;

  GameSchedule(this._load, this._save);

  SchedulePlan plan(GameTask task) => plans[task] ?? _default(task);

  /// 저장된 값을 다시 읽는다. 다른 창에서 바꿨을 수 있다.
  void refresh() {
    final raw = _load();
    if (raw == _raw) return;
    _raw = raw;
    Map<String, dynamic> data = {};
    try {
      if (raw.isNotEmpty) data = Map<String, dynamic>.from(jsonDecode(raw));
    } catch (e) {
      debugPrint('Failed to read the schedule: $e');
    }
    DateTime? time(dynamic ms) =>
        ms is int ? DateTime.fromMillisecondsSinceEpoch(ms) : null;
    _enabledAt = time(data['at']);
    enabled.value = data['on'] == true;
    final tasks = data['tasks'];
    plans.value = {
      for (final task in GameSchedule.tasks)
        task: switch (tasks is Map ? tasks[task.name] : null) {
          // 시각을 정하던 때에 저장한 것은 쓰지 않는다.
          {'on': final bool on, 'hourly': true} when isHourly(task) =>
            SchedulePlan(on, 0),
          _ when isHourly(task) => _default(task),
          {'on': final bool on, 'minute': final int minute, 'at': final at}
              when minute >= 0 && minute < 24 * 60 =>
            SchedulePlan(on, minute, time(at)),
          _ => _default(task),
        }
    };
  }

  Future<void> _store() async {
    final raw = _raw = jsonEncode({
      'on': enabled.value,
      'at': _enabledAt?.millisecondsSinceEpoch,
      'tasks': {
        for (final entry in plans.entries)
          entry.key.name: {
            'on': entry.value.on,
            if (isHourly(entry.key)) 'hourly': true,
            'minute': entry.value.minute,
            'at': entry.value.changed?.millisecondsSinceEpoch,
          }
      },
    });
    await _save(raw);
    refresh();
  }

  Future<void> setEnabled(bool on, {DateTime? now}) {
    enabled.value = on;
    _enabledAt = now ?? DateTime.now();
    return _store();
  }

  Future<void> setPlan(GameTask task, {bool? on, int? minute, DateTime? now}) {
    final old = plan(task);
    plans[task] =
        SchedulePlan(on ?? old.on, minute ?? old.minute, now ?? DateTime.now());
    return _store();
  }

  /// 지금 시작할 기능과 그 정한 시각.
  List<(GameTask, DateTime)> _due(DateTime now) => [
        for (final task in GameSchedule.tasks)
          if (plan(task).on && !isHourly(task))
            // 자정 직전으로 정했으면 어제 것이 아직 남아 있을 수 있다.
            for (final day in [now.day, now.day - 1])
              if (DateTime(now.year, now.month, day, 0, plan(task).minute)
                  case final at
                  when !at.isAfter(now) &&
                      now.difference(at) < wait &&
                      // 시각을 고르는 도중 지금을 지나쳐도 바로 시작하지 않는다.
                      at.isAfter(plan(task).changed ?? DateTime(0)) &&
                      at.isAfter(_enabledAt ?? DateTime(0)))
                (task, at)
      ];

  /// 다음에 할 시각과 그때 할 기능들. 할 것이 없으면 null.
  (DateTime, List<GameTask>)? next(DateTime now) {
    DateTime? best;
    var tasks = <GameTask>[];
    for (final task in GameSchedule.tasks) {
      if (!plan(task).on) continue;
      var at = isHourly(task)
          ? DateTime(now.year, now.month, now.day, now.hour + 1)
          : DateTime(now.year, now.month, now.day, 0, plan(task).minute);
      if (!at.isAfter(now)) {
        at = DateTime(now.year, now.month, now.day + 1, 0, plan(task).minute);
      }
      if (best == null || at.isBefore(best)) {
        best = at;
        tasks = [task];
      } else if (at == best) {
        tasks.add(task);
      }
    }
    return best == null ? null : (best, tasks);
  }

  /// 할 때가 된 것을 [ready] 의 PC 에서 시작한다. 몇 초마다 불린다.
  ///
  /// 다른 기능이 진행 중이면 끝난 뒤 다시 불릴 때 한다.
  Future<void> tick(
      GameTasks tasks, DateTime now, List<GameTarget> Function() ready) async {
    if (_busy || tasks.running.value) return;
    refresh();
    if (!enabled.value) {
      _away.clear();
      return;
    }
    _busy = true;
    try {
      final targets = ready();
      // 시각이 정해진 것을 먼저 하고, 매시간 보는 것은 그다음에 한다.
      if (await _startDue(tasks, now, targets)) return;
      if (await _sendBack(tasks, now, targets)) return;
      await _startHourly(tasks, now, targets);
    } finally {
      _busy = false;
    }
  }

  Future<bool> _startDue(
      GameTasks tasks, DateTime now, List<GameTarget> targets) async {
    final due = _due(now);
    final items = [
      for (final target in targets)
        for (final (task, at) in due)
          if (_done.add('$at ${task.name} ${target.id}'))
            GameTaskItem(target, task)
    ];
    if (items.isEmpty) return false;
    tasks.note('스케줄에 정한 시각이라 시작합니다');
    await tasks.startItems(items,
        onAway: (target, task) => _away[target.id] = _Away(task, now));
    return true;
  }

  Future<void> _startHourly(
      GameTasks tasks, DateTime now, List<GameTarget> targets) async {
    final hour = DateTime(now.year, now.month, now.day, now.hour);
    bool inBoss(GameTarget target) {
      final away = _away[target.id];
      return away?.task == GameTask.boss &&
          now.difference(away!.since) < bossTime;
    }

    final items = [
      for (final target in targets)
        if (!inBoss(target))
          for (final task in GameSchedule.tasks)
            if (isHourly(task) &&
                plan(task).on &&
                _done.add('$hour ${task.name} ${target.id}'))
              GameTaskItem(target, task)
    ];
    if (items.isEmpty) return;
    tasks.note('1시간마다 하는 레드닷 확인을 시작합니다');
    await tasks.startItems(items);
  }

  /// 비경이나 보스가 끝나 마을에 있는 PC 를 사냥터로 보낸다.
  Future<bool> _sendBack(
      GameTasks tasks, DateTime now, List<GameTarget> targets) async {
    for (final target in targets) {
      final away = _away[target.id];
      if (away == null || now.difference(away.checked) < watchEvery) continue;
      away.checked = now;
      if (now.difference(away.since) > watchLimit) {
        _away.remove(target.id);
        continue;
      }
      final bool? back;
      try {
        back = await _isBack(tasks, target, away);
      } catch (e) {
        // 연결이 잠시 끊긴 것일 수 있어 다음에 다시 본다.
        debugPrint('Failed to watch the game: $e');
        continue;
      }
      // 보는 사이에 다른 기능이 시작됐으면 다음에 한다.
      if (tasks.running.value) return true;
      away.unknown = back == null ? away.unknown + 1 : 0;
      if (away.unknown == 10) {
        tasks.note('${target.name} · ${away.task.label}: 다른 창이 떠 있어 '
            '사냥터로 보내지 못하고 기다립니다. 화면을 확인해 주세요');
      }
      final since = away.since;
      if (back != true &&
          away.task == GameTask.boss &&
          away.leaves < _maxLeaves &&
          (away.ended ||
              !now.isBefore(
                  DateTime(since.year, since.month, since.day, 0, bossEnd)))) {
        tasks.note('${target.name} · ${away.task.label}: 보스가 끝나 마을로 나갑니다');
        await tasks
            .startItems([GameTaskItem(target, GameTask.hunt)], leaveBoss: true);
        // 아직 끝나는 중이었을 수 있어 1분 뒤 다시 해 본다. 직접 중지했으면 그만둔다.
        final result = tasks.items.last;
        if (result.status == GameTaskStatus.done ||
            result.message == const GameTaskStopped().message) {
          _away.remove(target.id);
        } else if (++away.leaves == _maxLeaves) {
          // 결과 화면은 몇 분 지나면 저절로 마을로 간다.
          tasks.note('${target.name} · ${away.task.label}: 더 누르지 않고 '
              '저절로 마을로 갈 때까지 기다립니다');
        }
        return true;
      }
      if (back != true) continue;
      _away.remove(target.id);
      tasks.note('${target.name} · ${away.task.label}: 끝나서 사냥터로 보냅니다');
      await tasks.startItems([GameTaskItem(target, GameTask.hunt)]);
      return true;
    }
    return false;
  }

  /// 돌아왔으면 true, 아직 안이면 false, 알 수 없는 화면이면 null.
  Future<bool?> _isBack(GameTasks tasks, GameTarget target, _Away away) async {
    var frame = await target.device.capture();
    away.ended = frame.isBossResult;
    if (away.ended) return false;
    if (!frame.isMain) return null;
    if (!frame.isOutside) return false;
    // 화면이 바뀌는 도중일 수 있어 한 번 더 확인한다.
    await (tasks.delay ?? Future.delayed)(const Duration(seconds: 3));
    frame = await target.device.capture();
    return frame.isOutside;
  }
}

const _kScheduleOption = 'remoteview-game-schedule';

final gameSchedule = GameSchedule(
    () => bind.mainGetLocalOption(key: _kScheduleOption),
    (value) => bind.mainSetLocalOption(key: _kScheduleOption, value: value));

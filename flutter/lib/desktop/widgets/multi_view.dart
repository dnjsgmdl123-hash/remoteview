import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hbb/common/shared_state.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/desktop/pages/remote_page.dart';
import 'package:flutter_hbb/desktop/widgets/game_schedule_panel.dart';
import 'package:flutter_hbb/desktop/widgets/game_task_panel.dart';
import 'package:flutter_hbb/desktop/widgets/send_button.dart';
import 'package:flutter_hbb/desktop/widgets/tabbar_widget.dart';
import 'package:flutter_hbb/models/game_schedule.dart';
import 'package:flutter_hbb/models/game_tasks.dart';
import 'package:flutter_hbb/models/input_model.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/models/state_model.dart';
import 'package:flutter_hbb/utils/multi_window_manager.dart';
import 'package:get/get.dart';

/// 한 화면에 보여 줄 최대 PC 수.
const int kMultiViewMax = 9;

const double _kGap = 6;
const double _kHeader = 28;
const double _kBar = 44;
const double _kZoomBar = 32;

// 조종 중인 화면만 부드럽게, 나머지는 상태 확인용으로 낮춘다.
// 클라이언트는 5 미만을 30 으로 되돌리므로 5 가 최저값이다.
const int _kFpsActiveDirect = 60;
const int _kFpsActiveRelay = 30;
const int _kFpsWatching = 10;
const int _kFpsHidden = 5;

/// 이보다 많이 띄우면 보기만 하는 칸의 프레임을 더 낮춘다.
const int _kManyTiles = 4;

/// 분할 화면을 쓰는지. 창 하나에만 해당한다.
final RxBool multiViewEnabled = true.obs;

/// 한 줄에 놓을 칸 수. 0 이면 PC 수에 맞춰 정한다.
final RxInt multiViewColumns = 0.obs;

/// 켜면 조종 중인 칸의 마우스를 화면에 보이는 모든 PC 로 함께 보낸다.
final RxBool multiViewSync = false.obs;

/// 같은 곳을 빠르게 두 번 눌렀는지 본다.
///
/// 첫 클릭은 칸을 고르는 덮개가, 둘째 클릭은 원격 화면이 받을 수 있어서
/// 일반 더블클릭 감지기로는 잡을 수 없다.
class DoubleClickDetector {
  String? _key;
  Offset _position = Offset.zero;
  DateTime _time = DateTime(0);

  bool hit(String key, Offset position, DateTime now) {
    final isDouble = _key == key &&
        now.difference(_time) <= const Duration(milliseconds: 400) &&
        (position - _position).distance <= 12;
    _key = isDouble ? null : key;
    _position = position;
    _time = now;
    return isDouble;
  }

  void reset() => _key = null;
}

/// [from] 화면의 마우스 이벤트를 해상도가 다른 [to] 화면의 같은 자리로 옮긴다.
Map<String, dynamic> mirrorMouseEvent(
    Map<String, dynamic> evt, Rect from, Rect to) {
  final out = {...evt};
  // 누르기·떼기·휠에는 좌표가 없다. PC 는 직전 이동 위치를 쓴다.
  if (evt['type'] != kMouseEventTypeDefault) return out;
  final p = _fraction(evt, from);
  if (p == null) return out;
  out['x'] = '${(to.left + p.dx * to.width).round()}';
  out['y'] = '${(to.top + p.dy * to.height).round()}';
  return out;
}

Offset? _fraction(Map<String, dynamic> evt, Rect rect) {
  final x = int.tryParse('${evt['x']}');
  final y = int.tryParse('${evt['y']}');
  if (x == null || y == null || rect.isEmpty) return null;
  return Offset((x - rect.left) / rect.width, (y - rect.top) / rect.height);
}

/// 한 대를 크게 보는 중인지. 연결이 한 대뿐이면 나눌 것이 없어 늘 크게 본다.
bool multiViewZoomed(int count) =>
    count > 0 && !multiViewSplit(count) && !stateGlobal.fullscreen.value;

bool multiViewSplit(int count) => multiViewEnabled.value && count > 1;

/// 분할 화면이 실제로 그려지고 있는지. 좌표 계산이 이 값을 본다.
bool multiViewActive = false;

int multiViewPageSize(int columns) =>
    columns == 0 ? kMultiViewMax : columns * columns;

/// 선택한 PC 가 들어 있는 묶음의 [시작, 끝).
(int, int) multiViewRange(int count, int selected, {int columns = 0}) {
  if (count <= 0) return (0, 0);
  final page = multiViewPageSize(columns);
  final start = (selected.clamp(0, count - 1) ~/ page) * page;
  return (start, math.min(start + page, count));
}

/// [slot] 번째 칸의 위치. 자동이면 2대는 좌우, 4대까지 2x2, 그 이상은 3열.
Rect multiViewCell(Size size, int shown, int slot, {int columns = 0}) {
  final cols = columns != 0
      ? columns
      : shown <= 1
          ? 1
          : shown <= 4
              ? 2
              : 3;
  final rows = columns != 0 ? columns : math.max(1, (shown / cols).ceil());
  final w = math.max(0.0, (size.width - _kGap * (cols - 1)) / cols);
  final h = math.max(0.0, (size.height - _kGap * (rows - 1)) / rows);
  return Rect.fromLTWH(
      (slot % cols) * (w + _kGap), (slot ~/ cols) * (h + _kGap), w, h);
}

int multiViewFps(
    {required bool selected,
    required bool visible,
    required bool direct,
    int shown = 1}) {
  if (selected) return direct ? _kFpsActiveDirect : _kFpsActiveRelay;
  return visible && shown <= _kManyTiles ? _kFpsWatching : _kFpsHidden;
}

/// 메뉴 막대가 작은 화면을 가리지 않도록 조종 중인 칸에만 보인다.
bool multiViewHidesToolbar(DesktopTabController? controller, String id) {
  if (controller == null || !multiViewEnabled.value) return false;
  final state = controller.state.value;
  return state.tabs.length > 1 &&
      state.selected < state.tabs.length &&
      state.selectedTabInfo.key != id;
}

/// 원격 화면들을 탭 대신 격자로 배치한다.
///
/// 분할과 크게 보기를 오가도 각 화면은 같은 Stack 안에 같은 key 로 남으므로
/// 연결이 끊기지 않는다.
class MultiViewHost extends StatefulWidget {
  final DesktopTabController controller;
  final RxString Function(String id) labelGetter;

  /// 시험에서만 바꾼다.
  final GameSchedule? schedule;

  const MultiViewHost(
      {Key? key,
      required this.controller,
      this.labelGetter = DesktopTab.tablabelGetter,
      this.schedule})
      : super(key: key);

  @override
  State<MultiViewHost> createState() => _MultiViewHostState();
}

class _MultiViewHostState extends State<MultiViewHost> {
  final Map<String, int> _sentFps = {};
  final RxInt _connected = 0.obs;
  final _doubleClick = DoubleClickDetector();
  final RxBool _taskPanel = false.obs;
  final RxBool _schedulePanel = false.obs;
  late final _schedule = widget.schedule ?? gameSchedule;
  int _ticks = 0;

  /// 함께 움직이는 포인터의 위치. 화면 크기에 대한 비율이다.
  final Rxn<Offset> _pointer = Rxn<Offset>();
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    // 연결·재연결·선택 변경을 한곳에서 처리한다. 값이 바뀔 때만 보낸다.
    _timer = Timer.periodic(const Duration(milliseconds: 500), (_) => _sync());
    InputModel.interceptDown = _interceptDown;
    InputModel.onMouseSent = _mirrorMouse;
  }

  /// 조종 중인 칸의 더블클릭. 둘째 클릭은 게임 PC 로 보내지 않고 크게 연다.
  bool _interceptDown(InputModel model, PointerDownEvent e) {
    final state = widget.controller.state.value;
    // 동시 조종 중에는 더블클릭도 모든 PC 에 그대로 보낸다.
    if (!multiViewSplit(state.tabs.length) ||
        multiViewSync.value ||
        e.buttons != kPrimaryMouseButton) {
      _doubleClick.reset();
      return false;
    }
    if (!_doubleClick.hit(model.id, e.position, DateTime.now())) return false;
    final index = state.tabs.indexWhere((t) => t.key == model.id);
    if (index < 0) return false;
    _zoom(index);
    return true;
  }

  void _zoom(int index) {
    widget.controller.jumpTo(index);
    multiViewEnabled.value = false;
  }

  void _mirrorMouse(InputModel source, Map<String, dynamic> evt) {
    // 편의기능이 PC 마다 따로 누르는 동안에는 섞이지 않게 쉰다.
    if (!multiViewSync.value || gameTasks.running.value) return;
    final state = widget.controller.state.value;
    final tabs = state.tabs;
    // 크게 보는 동안에는 보이지 않는 PC 가 움직이지 않도록 쉰다.
    if (!multiViewSplit(tabs.length)) return;
    final from = source.parent.target?.ffiModel.rect;
    if (from == null) return;
    if (evt['type'] == kMouseEventTypeDefault) {
      _pointer.value = _fraction(evt, from);
    }
    final range = multiViewRange(tabs.length, state.selected,
        columns: multiViewColumns.value);
    for (var i = range.$1; i < range.$2; i++) {
      final ffi = _readyFfi(tabs[i]);
      if (ffi == null || ffi.inputModel == source) continue;
      final to = ffi.ffiModel.rect;
      if (to == null || !ffi.ffiModel.keyboard || ffi.ffiModel.viewOnly) {
        continue;
      }
      bind.sessionSendMouse(
          sessionId: ffi.sessionId,
          msg: json.encode(mirrorMouseEvent(evt, from, to)));
    }
  }

  FFI? _readyFfi(TabInfo tab) {
    final page = tab.page;
    if (page is! RemotePage || !page.isReady) return null;
    return page.ffi.ffiModel.pi.isSet.isTrue ? page.ffi : null;
  }

  /// 멀티뷰에서는 연결된 모든 PC, 크게 볼 때는 보고 있는 PC 만.
  List<GameTarget> _taskTargets({bool all = false}) {
    final state = widget.controller.state.value;
    final split = multiViewSplit(state.tabs.length);
    return [
      for (var i = 0; i < state.tabs.length; i++)
        if (all || split || i == state.selected)
          if (_readyFfi(state.tabs[i]) case final ffi?)
            GameTarget(
                state.tabs[i].key,
                widget.labelGetter(state.tabs[i].key).value,
                RemoteGameDevice(ffi)),
    ];
  }

  Widget _taskPanelView() => Obx(() => _taskPanel.value
      ? GameTaskPanel(
          tasks: gameTasks,
          targets: _taskTargets,
          onClose: () => _taskPanel.value = false)
      : _schedulePanel.value
          ? GameSchedulePanel(
              schedule: _schedule,
              tasks: gameTasks,
              onClose: () => _schedulePanel.value = false)
          : const SizedBox());

  /// 두 창은 같은 자리에 뜨므로 하나만 연다.
  void _togglePanel(RxBool panel, RxBool other) {
    // 창을 그리는 도중에는 값을 바꿀 수 없어 열기 전에 읽는다.
    _schedule.refresh();
    if (widget.schedule == null) gameTasks.dungeon.refresh();
    other.value = false;
    panel.value = !panel.value;
  }

  Widget _scheduleButton({bool narrow = false}) => Obx(() => GameScheduleButton(
      enabled: _schedule.enabled.value,
      open: _schedulePanel.value,
      narrow: narrow,
      onTap: () => _togglePanel(_schedulePanel, _taskPanel)));

  Widget _taskButton() => Obx(() {
        final running = gameTasks.running.value;
        return GameTaskButton(
            running: running,
            open: _taskPanel.value,
            onTap: () => _togglePanel(_taskPanel, _schedulePanel));
      });

  void _toggleSync() {
    multiViewSync.value = !multiViewSync.value;
    _pointer.value = null;
    _doubleClick.reset();
  }

  @override
  void dispose() {
    _timer?.cancel();
    multiViewActive = false;
    if (InputModel.interceptDown == _interceptDown) {
      InputModel.interceptDown = null;
    }
    if (InputModel.onMouseSent == _mirrorMouse) InputModel.onMouseSent = null;
    super.dispose();
  }

  void _sync() {
    final state = widget.controller.state.value;
    final tabs = state.tabs;
    _sentFps.removeWhere((id, _) => !tabs.any((t) => t.key == id));
    final range = multiViewRange(tabs.length, state.selected,
        columns: multiViewColumns.value);
    var connected = 0;
    for (var i = 0; i < tabs.length; i++) {
      final page = tabs[i].page;
      if (page is! RemotePage || !page.isReady) continue;
      final id = tabs[i].key;
      final ffi = page.ffi;
      if (ffi.ffiModel.pi.isSet.isFalse) {
        _sentFps.remove(id);
        continue;
      }
      connected++;
      final fps = multiViewFps(
        selected: i == state.selected,
        visible: multiViewEnabled.value && i >= range.$1 && i < range.$2,
        direct: ConnectionTypeState.find(id).direct.value ==
            ConnectionType.strDirect,
        shown: range.$2 - range.$1,
      );
      if (_sentFps[id] == fps) continue;
      _sentFps[id] = fps;
      bind.sessionSetCustomFps(sessionId: ffi.sessionId, fps: fps);
    }
    _connected.value = connected;
    // 스케줄은 크게 보는 중이어도 연결된 모든 PC 에서 한다. 5초마다면 넉넉하다.
    if (_ticks++ % 10 == 0) {
      _schedule.tick(gameTasks, DateTime.now(), () => _taskTargets(all: true));
    }
  }

  void _reconnectAll() {
    for (final tab in widget.controller.state.value.tabs) {
      final page = tab.page;
      if (page is! RemotePage || !page.isReady) continue;
      final ffi = page.ffi;
      _sentFps.remove(tab.key);
      ffi.ffiModel.reconnect(ffi.dialogManager, ffi.sessionId, false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      color: kColorCanvas,
      // 막대가 있든 없든 구조를 똑같이 둬야 연결이 다시 만들어지지 않는다.
      child: Column(children: [
        Obx(() {
          final state = widget.controller.state.value;
          final split = multiViewSplit(state.tabs.length);
          final zoomed = multiViewZoomed(state.tabs.length);
          return SizedBox(
            height: split
                ? _kBar
                : zoomed
                    ? _kZoomBar
                    : 0,
            child: split
                ? _bar(state.tabs.length, state.selected)
                : zoomed
                    ? _zoomBar(state)
                    : null,
          );
        }),
        Expanded(
          child: Stack(children: [
            Positioned.fill(child: _tiles()),
            Positioned(top: 6, right: 12, child: _taskPanelView()),
          ]),
        ),
      ]),
    );
  }

  /// 크게 보는 동안 위에 남는 막대. 여러 대면 더블클릭해도 멀티뷰로 돌아간다.
  Widget _zoomBar(DesktopTabState state) {
    void back() => multiViewEnabled.value = true;
    final index = state.selected.clamp(0, state.tabs.length - 1);
    final several = state.tabs.length > 1;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onDoubleTap: several ? back : null,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [kSoftNeutral1, kSoftNeutral2],
          ),
        ),
        child: Row(children: [
          if (several)
            _barButton(
                Icons.arrow_back, '멀티뷰로 돌아가기', '모든 PC를 한 화면에 보여 줍니다', back),
          const SizedBox(width: 10),
          Expanded(
            child: Obx(() => Text(
                widget.labelGetter(state.tabs[index].key).value,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.black54, fontSize: 12))),
          ),
          _scheduleButton(),
          const SizedBox(width: 6),
          _taskButton(),
          if (!several) ...[
            _barButton(Icons.refresh, '다시 연결', '이 PC를 다시 연결합니다', _reconnectAll),
            _pcListButton(),
          ],
        ]),
      ),
    );
  }

  Widget _pcListButton({bool narrow = false}) => _barButton(
      Icons.list,
      narrow ? null : 'PC 목록',
      '연결은 그대로 두고 첫 화면을 엽니다',
      () =>
          rustDeskWinManager.call(WindowType.Main, kWindowMainWindowOnTop, ''));

  Widget _syncButton() {
    final on = multiViewSync.value;
    return Tooltip(
      message: on
          ? '모든 PC의 마우스가 함께 움직이고 있습니다. 누르면 꺼집니다'
          : '한 칸에서 움직이면 보이는 모든 PC의 마우스가 함께 움직입니다',
      child: Material(
        color: on ? kSoftPrimary : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: _toggleSync,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.mouse,
                  size: 14, color: on ? Colors.white : Colors.black54),
              const SizedBox(width: 5),
              Text(on ? '동시 조종 중' : '동시 조종',
                  style: TextStyle(
                      color: on ? Colors.white : Colors.black87,
                      fontSize: 12,
                      fontWeight: on ? FontWeight.w600 : FontWeight.normal)),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _bar(int count, int selected) {
    final columns = multiViewColumns.value;
    final page = multiViewPageSize(columns);
    final pages = (count / page).ceil();
    final current = selected.clamp(0, count - 1) ~/ page;
    // 창이 좁으면 버튼이 넘치지 않게 아이콘만 남긴다.
    final width = MediaQuery.of(context).size.width;
    final narrow = width < 860;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [kSoftNeutral1, kSoftNeutral2],
        ),
      ),
      child: Row(children: [
        const Text('멀티뷰',
            style: TextStyle(
                color: Colors.black87,
                fontSize: 15,
                fontWeight: FontWeight.w600)),
        const SizedBox(width: 10),
        // 창이 좁으면 오른쪽 버튼부터 밀려나지 않게 줄어든다.
        Expanded(
          child: Obx(() => Text('연결 ${_connected.value} / 전체 $count대',
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.black54, fontSize: 12))),
        ),
        if (pages > 1) ...[
          _barButton(Icons.chevron_left, null, '이전 화면',
              () => widget.controller.jumpTo((current - 1) % pages * page)),
          Text('${current + 1} / $pages',
              style: const TextStyle(color: Colors.black87, fontSize: 12)),
          _barButton(Icons.chevron_right, null, '다음 화면',
              () => widget.controller.jumpTo((current + 1) % pages * page)),
          const SizedBox(width: 8),
        ],
        _scheduleButton(narrow: width < 960),
        const SizedBox(width: 6),
        _taskButton(),
        const SizedBox(width: 6),
        _syncButton(),
        const SizedBox(width: 8),
        for (final (label, value) in const [('자동', 0), ('2×2', 2), ('3×3', 3)])
          _layoutButton(label, value, columns == value),
        const SizedBox(width: 10),
        _barButton(Icons.refresh, narrow ? null : '모두 다시 연결', '모든 PC를 다시 연결합니다',
            _reconnectAll),
        _pcListButton(narrow: narrow),
      ]),
    );
  }

  Widget _layoutButton(String label, int value, bool on) => Padding(
        padding: const EdgeInsets.only(left: 4),
        child: Material(
          color: on ? const Color(0x24FF5569) : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => multiViewColumns.value = value,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
              child: Text(label,
                  style: TextStyle(
                      color: on ? const Color(0xFFD93A50) : Colors.black54,
                      fontSize: 12,
                      fontWeight: on ? FontWeight.w600 : FontWeight.normal)),
            ),
          ),
        ),
      );

  Widget _barButton(
          IconData icon, String? label, String tip, VoidCallback onTap) =>
      Tooltip(
        message: tip,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon, size: 16, color: Colors.black54),
                if (label != null) ...[
                  const SizedBox(width: 5),
                  Text(label,
                      style:
                          const TextStyle(color: Colors.black87, fontSize: 12)),
                ],
              ]),
            ),
          ),
        ),
      );

  Widget _tiles() {
    return LayoutBuilder(
        builder: (context, box) => Obx(() {
              final state = widget.controller.state.value;
              final tabs = state.tabs;
              final selected =
                  tabs.isEmpty ? 0 : state.selected.clamp(0, tabs.length - 1);
              final split = multiViewSplit(tabs.length);
              final columns = multiViewColumns.value;
              // 막대가 있으면 화면이 창 맨 위에서 시작하지 않으므로 실제 위치로 계산한다.
              multiViewActive = split || multiViewZoomed(tabs.length);
              final range =
                  multiViewRange(tabs.length, selected, columns: columns);
              final size = box.biggest;
              return Stack(
                children: [
                  for (var i = 0; i < tabs.length; i++)
                    _cell(
                      tabs[i],
                      index: i,
                      selected: i == selected,
                      split: split,
                      visible:
                          split ? i >= range.$1 && i < range.$2 : i == selected,
                      rect: split && i >= range.$1 && i < range.$2
                          ? multiViewCell(
                              size, range.$2 - range.$1, i - range.$1,
                              columns: columns)
                          : Offset.zero & size,
                    ),
                ],
              );
            }));
  }

  Widget _cell(
    TabInfo tab, {
    required int index,
    required bool selected,
    required bool split,
    required bool visible,
    required Rect rect,
  }) {
    // 구조를 모드와 상관없이 똑같이 유지해야 화면(연결)이 다시 만들어지지 않는다.
    return Positioned.fromRect(
      key: ValueKey('multi-view-${tab.key}'),
      rect: rect,
      child: Offstage(
        offstage: !visible,
        child: Column(
          children: [
            SizedBox(
              height: split ? _kHeader : 0,
              child: split ? _header(tab, index, selected) : null,
            ),
            Expanded(
              child: ClipRect(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    tab.page,
                    // 선택하지 않은 화면은 보기만 한다. 첫 클릭은 선택에만 쓰고
                    // 게임 PC 로 보내지 않는다.
                    if (split && !selected)
                      MouseRegion(
                        cursor: SystemMouseCursors.click,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTapUp: (e) {
                            // 바로 이어 누르면 더블클릭이 되도록 첫 클릭을 적어 둔다.
                            _doubleClick.hit(
                                tab.key, e.globalPosition, DateTime.now());
                            widget.controller.jumpTo(index);
                          },
                        ),
                      ),
                    if (split && !selected) _syncPointer(tab),
                    GameTaskShield(tasks: gameTasks, id: tab.key),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 조종하지 않는 칸에도 함께 움직이는 포인터를 그려 준다.
  Widget _syncPointer(TabInfo tab) => IgnorePointer(
        child: LayoutBuilder(
          builder: (context, box) => Obx(() {
            final p = _pointer.value;
            final ffi =
                multiViewSync.value && p != null ? _readyFfi(tab) : null;
            final rect = ffi?.ffiModel.rect;
            if (ffi == null || rect == null) return const SizedBox();
            final canvas = ffi.canvasModel;
            final w = rect.width * canvas.scale;
            final h = rect.height * canvas.scale;
            final left = box.maxWidth > w ? (box.maxWidth - w) / 2 : canvas.x;
            final top = box.maxHeight > h ? (box.maxHeight - h) / 2 : canvas.y;
            return CustomPaint(
                size: Size.infinite,
                painter:
                    _PointerPainter(Offset(left + p!.dx * w, top + p.dy * h)));
          }),
        ),
      );

  Widget _header(TabInfo tab, int index, bool selected) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: (e) => _doubleClick.hit(
              'header-${tab.key}', e.globalPosition, DateTime.now())
          ? _zoom(index)
          : widget.controller.jumpTo(index),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(8)),
          border: Border(
              bottom: BorderSide(
                  width: 2,
                  color: selected ? kSoftPrimary : const Color(0x40000000))),
          gradient: const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [kSoftNeutral1, kSoftNeutral2],
          ),
        ),
        padding: const EdgeInsets.only(left: 10, right: 4),
        child: Row(children: [
          Expanded(
            child: Obx(() => Text(
                  widget.labelGetter(tab.key).value,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      color: Colors.black87,
                      fontSize: 12,
                      fontWeight:
                          selected ? FontWeight.w600 : FontWeight.normal),
                )),
          ),
          if (selected)
            const Icon(Icons.mouse, size: 12, color: Color(0xFFD93A50)),
          const SizedBox(width: 3),
          Text(selected ? '조종 중' : '보기',
              style: TextStyle(
                  color: selected ? const Color(0xFFD93A50) : Colors.black54,
                  fontSize: 11,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.normal)),
          const SizedBox(width: 6),
          Tooltip(
            message: '크게 보기',
            child: InkWell(
              onTap: () => _zoom(index),
              child: const Padding(
                padding: EdgeInsets.all(3),
                child:
                    Icon(Icons.open_in_full, size: 14, color: Colors.black54),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

/// 검은 테두리의 흰 화살표.
class _PointerPainter extends CustomPainter {
  final Offset at;
  const _PointerPainter(this.at);

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..addPolygon([
        for (final (x, y) in const [
          (0.0, 0.0),
          (0.0, 14.0),
          (3.3, 11.0),
          (5.6, 16.0),
          (7.8, 15.0),
          (5.6, 10.2),
          (10.0, 10.0)
        ])
          at + Offset(x, y)
      ], true);
    canvas.drawPath(path, Paint()..color = Colors.white);
    canvas.drawPath(
        path,
        Paint()
          ..color = Colors.black
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1);
  }

  @override
  bool shouldRepaint(_PointerPainter old) => old.at != at;
}

/// 분할 화면과 크게 보기를 바꾸는 탭 줄 버튼.
class MultiViewButton extends StatelessWidget {
  final DesktopTabController controller;
  const MultiViewButton({Key? key, required this.controller}) : super(key: key);

  @override
  Widget build(BuildContext context) =>
      Obx(() => controller.state.value.tabs.length < 2
          ? const SizedBox()
          : ActionIcon(
              message: multiViewEnabled.value ? '크게 보기' : '멀티뷰',
              icon:
                  multiViewEnabled.value ? Icons.crop_square : Icons.grid_view,
              onTap: () => multiViewEnabled.value = !multiViewEnabled.value,
              isClose: false,
            ));
}

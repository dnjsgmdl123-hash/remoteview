import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/desktop/widgets/send_button.dart';
import 'package:flutter_hbb/generated_bridge.dart';
import 'package:flutter_hbb/mobile/pages/remote_page.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/models/state_model.dart';
import 'package:flutter_hbb/utils/image.dart' as img;
import 'package:uuid/uuid.dart';

// 엔진은 5 미만을 30 으로 되돌리므로 5 가 가장 낮은 값이다.
const int _kWatchFps = 5;

/// 받은 화면을 이 폭으로 줄여서 들고 있는다. 작은 칸에는 충분하고 메모리를 아낀다.
const int _kTileImageWidth = 960;

enum MonitorState { connecting, live, needPassword, failed }

/// 이벤트에 적힌 화면 크기 목록. 읽을 수 없으면 빈 목록.
List<(int, int)> parseDisplaySizes(dynamic displays) {
  try {
    final list = displays is String ? jsonDecode(displays) : displays;
    return [
      for (final d in list as List)
        ((d['width'] as num).toInt(), (d['height'] as num).toInt())
    ];
  } catch (_) {
    return [];
  }
}

/// 한 줄에 놓을 칸 수. 세로 화면은 2대까지 크게, 가로 화면은 옆으로 넓게 쓴다.
int mobileMultiViewColumns(int count, bool landscape) {
  if (landscape) return count <= 1 ? 1 : (count <= 4 ? 2 : 3);
  return count <= 2 ? 1 : 2;
}

/// 보기만 하는 연결 하나. 입력은 보내지 않는다.
class MonitorSession extends ChangeNotifier {
  final String id;
  MonitorSession(this.id);

  SessionID? _session;
  StreamSubscription? _events;
  Timer? _retry;
  List<(int, int)> _sizes = [];
  bool _decoding = false;
  bool _disposed = false;

  /// start/stop 마다 올린다. 기다리는 사이 stop 이 불렸는지 알아낸다.
  int _turn = 0;

  MonitorState state = MonitorState.connecting;
  String message = '';
  ui.Image? image;

  void _set(MonitorState next, [String text = '']) {
    if (_disposed) return;
    state = next;
    message = text;
    notifyListeners();
  }

  Future<void> start() async {
    if (_disposed || _session != null) return;
    _retry?.cancel();
    final turn = ++_turn;
    final hasPassword = await bind.mainPeerHasPassword(id: id);
    if (_disposed || turn != _turn) return;
    // 비밀번호를 저장하지 않은 PC 는 작은 칸에서 입력받지 않고 크게 열어 묻는다.
    if (!hasPassword) {
      _set(MonitorState.needPassword);
      return;
    }
    final session = Uuid().v4obj();
    _session = session;
    _sizes = [];
    _set(MonitorState.connecting);
    final error = bind.sessionAddSync(
      sessionId: session,
      id: id,
      isFileTransfer: false,
      isViewCamera: false,
      isPortForward: false,
      isRdp: false,
      isTerminal: false,
      switchUuid: '',
      forceRelay: false,
      password: '',
      isSharedPassword: false,
      loginMethod: '',
    );
    if (error.isNotEmpty) {
      _session = null;
      _fail(error);
      return;
    }
    _events = bind.sessionStart(sessionId: session, id: id).listen((event) {
      if (_session != session) return;
      if (event is EventToUI_Event) {
        _onEvent(session, event.field0);
      } else if (event is EventToUI_Rgba) {
        _onFrame(session, event.field0);
      }
    });
  }

  /// 연결을 끊는다. 마지막 화면은 남겨 둔다.
  Future<void> stop() async {
    _turn++;
    _retry?.cancel();
    _retry = null;
    final session = _session;
    _session = null;
    final events = _events;
    _events = null;
    if (session != null) await bind.sessionClose(sessionId: session);
    await events?.cancel();
  }

  Future<void> restart() async {
    await stop();
    await start();
  }

  void _fail(String text) {
    _set(MonitorState.failed, text);
    _retry?.cancel();
    _retry = Timer(const Duration(seconds: 10), restart);
  }

  void _onEvent(SessionID session, String raw) {
    if (raw == 'close') return;
    final Map<String, dynamic> evt;
    try {
      evt = jsonDecode(raw);
    } catch (_) {
      return;
    }
    switch (evt['name']) {
      case 'peer_info':
      case 'sync_peer_info':
        final sizes = parseDisplaySizes(evt['displays']);
        if (sizes.isNotEmpty) _sizes = sizes;
        if (evt['name'] == 'peer_info') {
          bind.sessionSetCustomFps(sessionId: session, fps: _kWatchFps);
        }
        break;
      case 'switch_display':
        final index = int.tryParse('${evt['display']}') ?? -1;
        final w = int.tryParse('${evt['width']}') ?? 0;
        final h = int.tryParse('${evt['height']}') ?? 0;
        if (index >= 0 && index < _sizes.length && w > 0 && h > 0) {
          _sizes[index] = (w, h);
        }
        break;
      case 'msgbox':
        _onMessage('${evt['type']}', '${evt['text']}');
        break;
    }
  }

  void _onMessage(String type, String text) {
    if (type == 'input-password' ||
        type == 're-input-password' ||
        type == 'input-2fa') {
      stop();
      _set(MonitorState.needPassword);
    } else if (type.contains('error') || type.startsWith('restarting')) {
      final session = _session;
      stop();
      if (session != null) _fail(translate(text));
    }
  }

  Future<void> _onFrame(SessionID session, int display) async {
    if (_decoding) {
      platformFFI.nextRgba(session, display);
      return;
    }
    _decoding = true;
    try {
      final size = platformFFI.getRgbaSize(session, display);
      if (size == 0 || display >= _sizes.length) return;
      final (w, h) = _sizes[display];
      if (w * h * 4 != size) return;
      final rgba = platformFFI.getRgba(session, display, size);
      if (rgba == null) return;
      final next = await img.decodeImageFromPixels(
          rgba, w, h, ui.PixelFormat.bgra8888,
          targetWidth: w > _kTileImageWidth ? _kTileImageWidth : null);
      if (next == null) return;
      if (_disposed || _session != session) {
        next.dispose();
        return;
      }
      final old = image;
      image = next;
      _set(MonitorState.live);
      // 그리던 화면을 바로 버리면 오류가 나므로 다음 화면이 그려진 뒤 버린다.
      WidgetsBinding.instance.addPostFrameCallback((_) => old?.dispose());
    } finally {
      _decoding = false;
      platformFFI.nextRgba(session, display);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    stop();
    image?.dispose();
    image = null;
    super.dispose();
  }
}

/// 여러 PC 를 한 화면에서 본다. 칸을 누르면 그 PC 만 크게 열어 조종한다.
class MobileMultiViewPage extends StatefulWidget {
  static const routeName = '/multi-view';

  final List<String> ids;
  const MobileMultiViewPage({Key? key, required this.ids}) : super(key: key);

  static Future<void> open(List<String> ids) async {
    await Navigator.push(
        globalKey.currentContext!,
        MaterialPageRoute(
            settings: const RouteSettings(name: routeName),
            builder: (_) => MobileMultiViewPage(ids: ids)));
  }

  @override
  State<MobileMultiViewPage> createState() => _MobileMultiViewPageState();
}

class _MobileMultiViewPageState extends State<MobileMultiViewPage>
    with WidgetsBindingObserver {
  late final List<MonitorSession> _sessions = [
    for (final id in widget.ids) MonitorSession(id)
  ];
  final _wakelock = UniqueKey();
  bool _controlling = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WakelockManager.enable(_wakelock);
    stateGlobal.isInMainPage = false;
    _startAll();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    WakelockManager.disable(_wakelock);
    stateGlobal.isInMainPage = true;
    for (final s in _sessions) {
      s.dispose();
    }
    super.dispose();
  }

  void _startAll() {
    for (final s in _sessions) {
      s.start();
    }
  }

  Future<void> _stopAll() => Future.wait(_sessions.map((s) => s.stop()));

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_controlling) return;
    // 다른 앱으로 넘어가면 데이터와 배터리를 쓰지 않도록 끊는다.
    if (state == AppLifecycleState.paused) {
      _stopAll();
    } else if (state == AppLifecycleState.resumed) {
      _startAll();
    }
  }

  Future<void> _control(MonitorSession session) async {
    if (_controlling) return;
    _controlling = true;
    // 조종하는 동안에는 그 PC 하나만 받는다.
    await _stopAll();
    if (!mounted) return;
    await Navigator.push(
        context, MaterialPageRoute(builder: (_) => RemotePage(id: session.id)));
    if (!mounted) return;
    stateGlobal.isInMainPage = false;
    // 조종 화면이 닫히면서 꺼 둔 화면 켜짐 유지를 다시 켠다.
    WakelockManager.enable(_wakelock);
    // 조종 화면의 연결이 완전히 닫힌 뒤 다시 연결한다.
    await Future.delayed(const Duration(milliseconds: 800));
    if (!mounted) return;
    _controlling = false;
    _startAll();
  }

  @override
  Widget build(BuildContext context) {
    final landscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;
    return Scaffold(
      backgroundColor: MyTheme.canvasColor,
      appBar: AppBar(
        toolbarHeight: landscape ? 40 : null,
        title: AnimatedBuilder(
          animation: Listenable.merge(_sessions),
          builder: (_, __) {
            final live =
                _sessions.where((s) => s.state == MonitorState.live).length;
            return Text('멀티뷰  $live / ${_sessions.length}대',
                style: const TextStyle(fontSize: 16));
          },
        ),
        actions: [
          IconButton(
            tooltip: '모두 다시 연결',
            icon: const Icon(Icons.refresh),
            onPressed: () {
              for (final s in _sessions) {
                s.restart();
              }
            },
          ),
        ],
      ),
      body: SafeArea(
        child: GridView.count(
          padding: const EdgeInsets.all(6),
          crossAxisCount: mobileMultiViewColumns(_sessions.length, landscape),
          mainAxisSpacing: 6,
          crossAxisSpacing: 6,
          childAspectRatio: 16 / 9,
          children: [
            for (final s in _sessions)
              MonitorTile(session: s, onTap: () => _control(s)),
          ],
        ),
      ),
    );
  }
}

class MonitorTile extends StatelessWidget {
  final MonitorSession session;
  final VoidCallback onTap;
  final String Function(String id)? nameOf;

  const MonitorTile(
      {Key? key, required this.session, required this.onTap, this.nameOf})
      : super(key: key);

  String _name() {
    if (nameOf != null) return nameOf!(session.id);
    final alias = bind.mainGetPeerOptionSync(id: session.id, key: 'alias');
    return alias.isEmpty ? session.id : alias;
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: session,
      builder: (context, _) {
        final live = session.state == MonitorState.live;
        final (icon, text) = switch (session.state) {
          MonitorState.connecting => (null, '연결 중'),
          MonitorState.live => (null, ''),
          MonitorState.needPassword => (
              Icons.lock_outline,
              '눌러서 비밀번호를 입력하고 저장하세요'
            ),
          MonitorState.failed => (Icons.link_off, session.message),
        };
        return ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Material(
            color: Colors.black,
            child: InkWell(
              onTap: onTap,
              child: Stack(fit: StackFit.expand, children: [
                if (session.image != null)
                  Opacity(
                      opacity: live ? 1 : 0.35,
                      child:
                          RawImage(image: session.image, fit: BoxFit.contain)),
                if (!live)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 26, 8, 6),
                    child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (icon == null)
                            const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2, color: Colors.white))
                          else
                            Icon(icon, size: 20, color: Colors.white),
                          const SizedBox(height: 4),
                          Flexible(
                            child: Text(text,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                    color: Colors.white, fontSize: 11)),
                          ),
                        ]),
                  ),
                Align(
                  alignment: Alignment.topLeft,
                  child: Container(
                    margin: const EdgeInsets.all(5),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                        color: kSoftNeutral1.withOpacity(0.9),
                        borderRadius: BorderRadius.circular(6)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.circle,
                          size: 7, color: live ? Colors.green : Colors.black38),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(_name(),
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                color: Colors.black87, fontSize: 11)),
                      ),
                    ]),
                  ),
                ),
              ]),
            ),
          ),
        );
      },
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/desktop/widgets/multi_view.dart';
import 'package:flutter_hbb/desktop/widgets/send_button.dart';
import 'package:flutter_hbb/models/peer_model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/utils/multi_window_manager.dart';

/// 멀티뷰에 넣을 PC. 즐겨찾기를 앞에 두고, 연결한 적 있는 PC 중 켜진 것만 고른다.
List<String> multiViewTargets(List<Peer> favorites, List<Peer> recents) {
  final ids = <String>{};
  for (final peer in [...favorites, ...recents]) {
    if (peer.online && peer.id.isNotEmpty) ids.add(peer.id);
  }
  return ids.take(kMultiViewMax).toList();
}

/// 첫 화면의 멀티뷰 버튼. 켜져 있는 내 PC 를 모두 연결해 한 화면에 모은다.
class MultiViewLauncher extends StatefulWidget {
  /// 휴대폰은 창이 하나라서 화면을 직접 연다. 비우면 PC 처럼 원격 창에 모은다.
  final Future<void> Function(List<String> ids)? onOpen;

  const MultiViewLauncher({Key? key, this.onOpen}) : super(key: key);

  @override
  State<MultiViewLauncher> createState() => _MultiViewLauncherState();
}

class _MultiViewLauncherState extends State<MultiViewLauncher> {
  bool _opening = false;
  bool _hover = false;

  Peers get _favorites => gFFI.favoritePeersModel;
  Peers get _recents => gFFI.recentPeersModel;
  List<String> get _targets =>
      multiViewTargets(_favorites.peers, _recents.peers);

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  /// 목록을 읽고 켜짐 여부를 서버에 묻는다.
  Future<void> _refresh() async {
    bind.mainLoadRecentPeers();
    bind.mainLoadFavPeers();
    await Future.delayed(const Duration(milliseconds: 400));
    final ids = {
      for (final p in [..._favorites.peers, ..._recents.peers]) p.id
    }.toList();
    if (ids.isNotEmpty) await bind.queryOnlines(ids: ids);
  }

  Future<void> _open() async {
    if (_opening) return;
    setState(() => _opening = true);
    try {
      final hasOpen =
          widget.onOpen == null && await rustDeskWinManager.hasRemoteDesktop();
      await _refresh();
      // 이미 아는 상태가 있어도 답이 올 시간을 조금 준다.
      final limit = DateTime.now()
          .add(Duration(milliseconds: _targets.isEmpty ? 3000 : 700));
      while (DateTime.now().isBefore(limit)) {
        await Future.delayed(const Duration(milliseconds: 100));
      }
      final ids = _targets;
      if (ids.isEmpty && !hasOpen) {
        showToast(_favorites.peers.isEmpty && _recents.peers.isEmpty
            ? '아직 연결한 PC가 없습니다. ID로 먼저 연결해 주세요.'
            : '켜져 있는 PC가 없습니다.');
        return;
      }
      if (widget.onOpen != null) {
        await widget.onOpen!(ids);
        return;
      }
      await rustDeskWinManager.openMultiView(ids, kMultiViewMax);
    } catch (e) {
      debugPrint('Failed to open multi view: $e');
      showToast('멀티뷰를 열지 못했습니다. 다시 눌러 주세요.');
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return AnimatedScale(
      scale: _hover ? 1.02 : 1,
      duration: const Duration(milliseconds: 200),
      child: SoftSurface(
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(kSoftRadius),
            onTap: _open,
            onHover: (v) => setState(() => _hover = v),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 12, 16),
              child: Row(children: [
                SizedBox(
                  width: 26,
                  height: 26,
                  child: _opening
                      ? const Padding(
                          padding: EdgeInsets.all(3),
                          child: CircularProgressIndicator(
                              strokeWidth: 2.5, color: MyTheme.accent))
                      : const Icon(Icons.grid_view_rounded,
                          size: 26, color: MyTheme.accent),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('멀티뷰',
                          style: theme.titleSmall
                              ?.copyWith(fontWeight: FontWeight.w600)),
                      const SizedBox(height: 2),
                      AnimatedBuilder(
                        animation: Listenable.merge([_favorites, _recents]),
                        builder: (_, __) {
                          final n = _targets.length;
                          return Text(
                            _opening
                                ? '여는 중...'
                                : n > 0
                                    ? '켜진 PC $n대 보기'
                                    : '내 PC 한 번에 보기',
                            style: theme.bodySmall,
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

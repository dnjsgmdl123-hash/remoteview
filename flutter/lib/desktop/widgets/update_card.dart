import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/desktop/widgets/send_button.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/utils/multi_window_manager.dart';

/// 2026122801 → "12월 28일 버전". 하루에 여러 번 올리면 뒤에 차례를 붙인다.
String updateBuildLabel(int build) {
  final s = '$build';
  if (s.length != 10) return '이전 버전';
  final n = int.parse(s.substring(8));
  final day = '${int.parse(s.substring(4, 6))}월 '
      '${int.parse(s.substring(6, 8))}일';
  return n > 1 ? '$day 버전 ($n)' : '$day 버전';
}

/// 엔진과 주고받는 통로. 시험에서는 가짜로 바꾼다.
class UpdateApi {
  const UpdateApi();
  Future<String> get(String key) => bind.mainGetCommon(key: key);
  Future<void> run(String key) => bind.mainSetCommon(key: key, value: '');
  Future<bool> hasSession() => rustDeskWinManager.hasRemoteDesktop();
}

/// 첫 화면의 업데이트 칸. 업데이트 주소가 없으면 아무것도 보이지 않는다.
class UpdateCard extends StatefulWidget {
  final UpdateApi api;
  const UpdateCard({Key? key, this.api = const UpdateApi()}) : super(key: key);

  @override
  State<UpdateCard> createState() => _UpdateCardState();
}

class _UpdateCardState extends State<UpdateCard> {
  Map<String, dynamic>? _info;
  bool _checking = false;
  int? _percent;
  String _error = '';
  Timer? _timer;

  int? get _newBuild => _info?['build'];

  @override
  void initState() {
    super.initState();
    _check();
    _timer = Timer.periodic(const Duration(hours: 3), (_) => _check());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _check() async {
    if (_checking || _percent != null) return;
    setState(() => _checking = true);
    Map<String, dynamic>? info;
    try {
      final raw = await widget.api.get('rv-update-check');
      if (raw.isNotEmpty) info = jsonDecode(raw);
    } catch (e) {
      debugPrint('Failed to check update: $e');
    }
    if (!mounted) return;
    setState(() {
      _checking = false;
      _info = info;
      _error = info?['error'] != null ? '업데이트를 확인하지 못했습니다' : '';
    });
  }

  Future<void> _update() async {
    if (_percent != null) return;
    if (await widget.api.hasSession() && !await _confirm()) return;
    if (!mounted) return;
    setState(() {
      _percent = 0;
      _error = '';
    });
    try {
      await widget.api.run('rv-update-start');
      while (mounted) {
        await Future.delayed(const Duration(milliseconds: 300));
        final state = jsonDecode(await widget.api.get('rv-update-state'));
        if (!mounted) return;
        if (state['phase'] == 'error') {
          setState(() {
            _percent = null;
            _error = state['error'];
          });
          return;
        }
        setState(() => _percent = state['percent']);
        if (state['phase'] == 'ready') {
          await widget.api.run('rv-update-restart');
          // 다시 켜지지 못하면 위에서 오류로 바뀐다.
        }
      }
    } catch (e) {
      debugPrint('Failed to update: $e');
      if (mounted) {
        setState(() {
          _percent = null;
          _error = '업데이트하지 못했습니다. 다시 눌러 주세요';
        });
      }
    }
  }

  Future<bool> _confirm() async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('지금 업데이트할까요?'),
          content: const Text('업데이트가 끝나면 프로그램이 다시 켜지고, 열려 있는 원격 연결이 끊어집니다.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('나중에')),
            TextButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('업데이트')),
          ],
        ),
      ) ??
      false;

  @override
  Widget build(BuildContext context) {
    final info = _info;
    if (info == null) return const SizedBox();
    final theme = Theme.of(context).textTheme;
    final fresh = _newBuild != null;
    final notes = '${info['notes'] ?? ''}'.trim();
    final title = _percent != null
        ? '업데이트 중 $_percent%'
        : fresh
            ? '업데이트'
            : _checking
                ? '확인 중...'
                : '업데이트 확인';
    final detail = _error.isNotEmpty
        ? _error
        : _percent != null
            ? '끝나면 자동으로 다시 켜집니다'
            : fresh
                ? '${updateBuildLabel(_newBuild!)}이 나왔습니다'
                : '${updateBuildLabel(info['current'] ?? 0)} 사용 중';
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Tooltip(
        message: fresh ? notes : '',
        child: SoftSurface(
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(kSoftRadius),
              onTap: _percent != null || _checking
                  ? null
                  : fresh
                      ? _update
                      : _check,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 12, 14),
                child: Row(children: [
                  SizedBox(
                    width: 26,
                    height: 26,
                    child: _percent != null
                        ? Padding(
                            padding: const EdgeInsets.all(3),
                            child: CircularProgressIndicator(
                                value: _percent! / 100,
                                strokeWidth: 2.5,
                                color: MyTheme.accent))
                        : Icon(
                            fresh
                                ? Icons.system_update_alt_rounded
                                : Icons.check_circle_outline,
                            size: fresh ? 26 : 22,
                            color: fresh ? MyTheme.accent : Colors.grey),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title,
                            style: theme.titleSmall?.copyWith(
                                fontWeight: fresh
                                    ? FontWeight.w600
                                    : FontWeight.normal)),
                        const SizedBox(height: 2),
                        Text(detail, style: theme.bodySmall),
                      ],
                    ),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

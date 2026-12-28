import 'package:flutter/material.dart';
import 'package:flutter_hbb/desktop/widgets/multi_view.dart';
import 'package:flutter_hbb/desktop/widgets/multi_view_launcher.dart';
import 'package:flutter_hbb/models/peer_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('선택한 PC 가 있는 4대 묶음을 보여 준다', () {
    expect(multiViewRange(0, 0), (0, 0));
    expect(multiViewRange(3, 2), (0, 3));
    expect(multiViewRange(4, 3), (0, 4));
    expect(multiViewRange(6, 4), (0, 6));
    expect(multiViewRange(6, 4, columns: 2), (4, 6));
    expect(multiViewRange(11, 9), (9, 11));
    expect(multiViewRange(2, 9), (0, 2));
  });

  test('칸이 겹치지 않고 창 안에 들어간다', () {
    const size = Size(1920, 1000);
    for (final (n, columns) in [
      for (var n = 1; n <= 9; n++) (n, 0),
      for (var n = 1; n <= 9; n++) (n, 3),
      for (var n = 1; n <= 4; n++) (n, 2),
    ]) {
      final cells = [
        for (var i = 0; i < n; i++) multiViewCell(size, n, i, columns: columns)
      ];
      for (var i = 0; i < n; i++) {
        expect(cells[i].right <= size.width + 0.01, true);
        expect(cells[i].bottom <= size.height + 0.01, true);
        for (var j = i + 1; j < n; j++) {
          expect(cells[i].overlaps(cells[j]), false, reason: '$n: $i,$j');
        }
      }
    }
    expect(multiViewCell(Size.zero, 4, 3).width, 0);
  });

  test('조종 중인 화면만 높은 프레임', () {
    expect(multiViewFps(selected: true, visible: true, direct: true), 60);
    expect(multiViewFps(selected: true, visible: true, direct: false), 30);
    expect(multiViewFps(selected: false, visible: true, direct: true), 10);
    expect(multiViewFps(selected: false, visible: false, direct: true), 5);
    expect(multiViewFps(selected: false, visible: true, direct: true, shown: 6),
        5);
  });

  test('켜진 PC 만 즐겨찾기부터 겹치지 않게 고른다', () {
    Peer peer(String id, bool online) =>
        Peer.fromJson({'id': id})..online = online;
    expect(
        multiViewTargets([peer('b', true), peer('x', false)],
            [peer('a', true), peer('b', true), peer('c', false)]),
        ['b', 'a']);
    expect(multiViewTargets([], []), isEmpty);
    expect(
        multiViewTargets([], [for (var i = 0; i < 20; i++) peer('$i', true)])
            .length,
        kMultiViewMax);
  });

  test('더블클릭은 같은 칸의 가까운 자리를 빠르게 눌렀을 때만', () {
    final d = DoubleClickDetector();
    final t = DateTime(2026);
    DateTime at(int ms) => t.add(Duration(milliseconds: ms));
    expect(d.hit('a', Offset.zero, at(0)), isFalse);
    expect(d.hit('a', const Offset(3, 3), at(200)), isTrue);
    // 세 번째 클릭이 또 더블클릭이 되지 않는다.
    expect(d.hit('a', Offset.zero, at(300)), isFalse);
    expect(d.hit('b', Offset.zero, at(400)), isFalse);
    expect(d.hit('b', const Offset(50, 0), at(500)), isFalse);
    expect(d.hit('b', const Offset(50, 0), at(1000)), isFalse);
  });

  test('동시 조종은 해상도가 달라도 같은 자리를 가리킨다', () {
    const from = Rect.fromLTWH(0, 0, 1920, 1080);
    const to = Rect.fromLTWH(100, 0, 1280, 720);
    final moved = mirrorMouseEvent(
        {'type': '', 'x': '960', 'y': '540', 'buttons': ''}, from, to);
    expect((moved['x'], moved['y']), ('740', '360'));
    // 누르기와 휠은 좌표를 바꾸지 않는다.
    final wheel = {'type': 'wheel', 'x': '0', 'y': '-1'};
    expect(mirrorMouseEvent(wheel, from, to), wheel);
  });
}

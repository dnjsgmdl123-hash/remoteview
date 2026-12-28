// From Uiverse.io by marcelodolza - https://uiverse.io/marcelodolza/fat-zebra-11
// MIT License, Copyright (c) marcelodolza (Marcelo Dolza)
//
// HTML/CSS 원본을 Flutter 로 옮긴 것. 색·크기·키프레임 시간은 원본 값을 따른다.

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_svg/flutter_svg.dart';

const Color kSoftPrimary = Color(0xFFFF5569);
const Color kSoftNeutral1 = Color(0xFFF7F8F7);
const Color kSoftNeutral2 = Color(0xFFE7E7E7);
const double kSoftRadius = 14;

const _planeSvg =
    '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg"><path fill="#000" d="M14.2199 21.63C13.0399 21.63 11.3699 20.8 10.0499 16.83L9.32988 14.67L7.16988 13.95C3.20988 12.63 2.37988 10.96 2.37988 9.78001C2.37988 8.61001 3.20988 6.93001 7.16988 5.60001L15.6599 2.77001C17.7799 2.06001 19.5499 2.27001 20.6399 3.35001C21.7299 4.43001 21.9399 6.21001 21.2299 8.33001L18.3999 16.82C17.0699 20.8 15.3999 21.63 14.2199 21.63ZM7.63988 7.03001C4.85988 7.96001 3.86988 9.06001 3.86988 9.78001C3.86988 10.5 4.85988 11.6 7.63988 12.52L10.1599 13.36C10.3799 13.43 10.5599 13.61 10.6299 13.83L11.4699 16.35C12.3899 19.13 13.4999 20.12 14.2199 20.12C14.9399 20.12 16.0399 19.13 16.9699 16.35L19.7999 7.86001C20.3099 6.32001 20.2199 5.06001 19.5699 4.41001C18.9199 3.76001 17.6599 3.68001 16.1299 4.19001L7.63988 7.03001Z"/><path fill="#000" d="M10.11 14.4C9.92005 14.4 9.73005 14.33 9.58005 14.18C9.29005 13.89 9.29005 13.41 9.58005 13.12L13.16 9.53C13.45 9.24 13.93 9.24 14.22 9.53C14.51 9.82 14.51 10.3 14.22 10.59L10.64 14.18C10.5 14.33 10.3 14.4 10.11 14.4Z"/></svg>';

const _checkSvg =
    '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg"><g fill="#000" stroke="#000" stroke-width="0.5"><path d="M12 22.75C6.07 22.75 1.25 17.93 1.25 12C1.25 6.07 6.07 1.25 12 1.25C17.93 1.25 22.75 6.07 22.75 12C22.75 17.93 17.93 22.75 12 22.75ZM12 2.75C6.9 2.75 2.75 6.9 2.75 12C2.75 17.1 6.9 21.25 12 21.25C17.1 21.25 21.25 17.1 21.25 12C21.25 6.9 17.1 2.75 12 2.75Z"/><path d="M10.5795 15.5801C10.3795 15.5801 10.1895 15.5001 10.0495 15.3601L7.21945 12.5301C6.92945 12.2401 6.92945 11.7601 7.21945 11.4701C7.50945 11.1801 7.98945 11.1801 8.27945 11.4701L10.5795 13.7701L15.7195 8.6301C16.0095 8.3401 16.4895 8.3401 16.7795 8.6301C17.0695 8.9201 17.0695 9.4001 16.7795 9.6901L11.1095 15.3601C10.9695 15.5001 10.7795 15.5801 10.5795 15.5801Z"/></g></svg>';

/// CSS 키프레임 한 지점.
class _Key {
  final double at, opacity, dx, dy, deg, scale, blur, tint;
  const _Key(this.at,
      {this.opacity = 1,
      this.dx = 0,
      this.dy = 0,
      this.deg = 0,
      this.scale = 1,
      this.blur = 0,
      this.tint = 0});

  static const hidden = _Key(0, opacity: 0);
  static const shown = _Key(0);

  static _Key lerp(_Key a, _Key b, double u) {
    double l(double x, double y) => x + (y - x) * u;
    return _Key(0,
        opacity: l(a.opacity, b.opacity),
        dx: l(a.dx, b.dx),
        dy: l(a.dy, b.dy),
        deg: l(a.deg, b.deg),
        scale: l(a.scale, b.scale),
        blur: l(a.blur, b.blur),
        tint: l(a.tint, b.tint));
  }
}

class _Anim {
  final double seconds;
  final Curve curve;
  final List<_Key> keys;
  const _Anim(this.seconds, this.curve, this.keys);

  /// CSS 처럼 구간마다 [curve] 를 적용한다. 시작 전에는 [before] 상태다.
  _Key at(double t, _Key before) {
    if (t < 0) return before;
    final p = t / seconds;
    if (p >= 1) return keys.last;
    var i = 0;
    while (i < keys.length - 2 && p >= keys[i + 1].at) {
      i++;
    }
    final a = keys[i], b = keys[i + 1];
    return _Key.lerp(
        a, b, curve.transform(((p - a.at) / (b.at - a.at)).clamp(0.0, 1.0)));
  }
}

const _slideDown = _Anim(0.8, Curves.ease, [
  _Key(0, opacity: 0, dx: 5, dy: -20, deg: -90, blur: 5, tint: 1),
  _Key(0.3, dy: 4, tint: 0.49),
  _Key(0.5, dy: -3, tint: 0.2),
  _Key(1),
]);
const _wave = _Anim(0.5, Curves.ease, [
  _Key(0),
  _Key(0.3, dy: 4, tint: 0.6),
  _Key(0.5, dy: -3, tint: 1),
  _Key(1),
]);
const _disappear = _Anim(0.6, Curves.ease, [
  _Key(0),
  _Key(1, opacity: 0, dx: 5, dy: 20, blur: 5, tint: 1),
]);
const _land = _Anim(0.6, Curves.ease, [
  _Key(0, opacity: 0, dx: -60, dy: 30, deg: -50, scale: 2, blur: 3),
  _Key(1),
]);
const _takeOff = _Anim(0.8, Curves.linear, [
  _Key(0),
  _Key(0.6, dx: 70, deg: 45, scale: 2),
  _Key(1, opacity: 0, dx: 160, deg: 45, scale: 0),
]);
const _appear = _Anim(1.2, Curves.ease, [
  _Key(0, opacity: 0, deg: -40, scale: 4, blur: 4, tint: 1),
  _Key(0.3, scale: 0.6, blur: 1, tint: 0.49),
  _Key(0.5, scale: 1.2, tint: 0.2),
  _Key(1),
]);

enum _TextPhase { slide, wave }

/// 누르면 종이비행기가 날아가고 [sentLabel] 로 바뀌는 버튼.
class SendButton extends StatefulWidget {
  final String label;
  final String sentLabel;

  /// 실제로 보냈으면 true. false 면 비행기를 날리지 않는다.
  final bool Function() onPressed;

  /// 보낸 상태를 유지하는 시간. 원본은 포커스를 잃을 때까지 유지하지만,
  /// 다시 누를 수 있어야 하므로 포커스를 잃거나 이 시간이 지나면 돌아온다.
  final Duration sentDuration;

  const SendButton({
    Key? key,
    required this.label,
    required this.sentLabel,
    required this.onPressed,
    this.sentDuration = const Duration(seconds: 4),
  }) : super(key: key);

  @override
  State<SendButton> createState() => _SendButtonState();
}

class _SendButtonState extends State<SendButton> with TickerProviderStateMixin {
  late final Ticker _ticker;
  late final AnimationController _hoverT = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 400));
  final _repaint = ValueNotifier<double>(0);
  final _focus = FocusNode(debugLabel: 'SendButton');

  double _now = 0;
  double _last = 0;
  double _spin = 0;

  _TextPhase _phase = _TextPhase.slide;
  double _textStart = 0;
  double _iconStart = 0;
  double _sentStart = 0;
  bool _sent = false;
  bool _hover = false;
  bool _pressed = false;
  Timer? _reset;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick)..start();
    _focus.addListener(() {
      if (!_focus.hasFocus) _leaveSent();
    });
  }

  @override
  void dispose() {
    _reset?.cancel();
    _ticker.dispose();
    _hoverT.dispose();
    _repaint.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onTick(Duration elapsed) {
    final t = elapsed.inMicroseconds / 1e6;
    final dt = t - _last;
    _last = t;
    _now += dt;
    if (_hover) _spin = (_spin + dt / 2) % 1;
    _repaint.value = _now;
    // 움직임이 모두 끝나면 멈춰서 대기 중에는 그리지 않는다.
    final busyUntil = math.max(
        math.max(_textStart, _iconStart) + 2, _sent ? _sentStart + 4 : 0);
    if (!_hover && _now > busyUntil) _ticker.stop();
  }

  void _wake() {
    if (!_ticker.isActive) {
      _last = 0;
      _ticker.start();
    }
  }

  void _setHover(bool v) {
    if (_hover == v) return;
    setState(() {
      _hover = v;
      if (!_sent) {
        _phase = v ? _TextPhase.wave : _TextPhase.slide;
        _textStart = _now;
      }
    });
    v ? _hoverT.forward() : _hoverT.reverse();
    _wake();
  }

  void _press() {
    if (_sent || !widget.onPressed() || !mounted) return;
    _focus.requestFocus();
    setState(() {
      _sent = true;
      _sentStart = _now;
    });
    _wake();
    _reset?.cancel();
    _reset = Timer(widget.sentDuration, _leaveSent);
  }

  void _leaveSent() {
    if (!_sent || !mounted) return;
    _reset?.cancel();
    setState(() {
      _sent = false;
      _phase = _hover ? _TextPhase.wave : _TextPhase.slide;
      _textStart = _iconStart = _now;
    });
    _wake();
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return Semantics(
      button: true,
      label: _sent ? widget.sentLabel : widget.label,
      excludeSemantics: true,
      onTap: _press,
      child: FocusableActionDetector(
        focusNode: _focus,
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) {
            _press();
            return null;
          }),
        },
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => _setHover(true),
          onExit: (_) => _setHover(false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) => setState(() => _pressed = true),
            onTapUp: (_) => setState(() => _pressed = false),
            onTapCancel: () => setState(() => _pressed = false),
            onTap: _press,
            child: AnimatedScale(
              scale: _hover && !_pressed ? 1.02 : 1,
              duration: const Duration(milliseconds: 300),
              curve: Curves.ease,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 300),
                curve: Curves.ease,
                height: 68,
                constraints: const BoxConstraints(minWidth: 200),
                decoration: BoxDecoration(
                  color: const Color(0xFFEFEFEF),
                  borderRadius: BorderRadius.circular(kSoftRadius),
                  boxShadow: _shadows(),
                ),
                child: AnimatedBuilder(
                  animation: Listenable.merge([_repaint, _hoverT]),
                  builder: (context, _) => CustomPaint(
                    painter: _ShellPainter(
                        Curves.ease.transform(_hoverT.value), _spin),
                    child: _content(still ? 1000 : 0),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<BoxShadow> _shadows() {
    BoxShadow s(double y, double blur, double spread, Color c) => BoxShadow(
        offset: Offset(0, y), blurRadius: blur, spreadRadius: spread, color: c);
    if (_pressed) {
      return [
        s(0, 1, 2, const Color(0x4DFFFFFF)),
        s(10, 3, -3, const Color(0x33000000)),
      ];
    }
    if (_hover) {
      return [
        s(0, 1, 2, const Color(0x4DFFFFFF)),
        s(15, 30, 0, const Color(0x4D000000)),
        s(10, 3, -3, const Color(0x0A000000)),
      ];
    }
    return [
      s(0.5, 0.5, 1, const Color(0x33FFFFFF)),
      s(10, 20, 0, const Color(0x33000000)),
      s(4, 5, 0, const Color(0x0D000000)),
    ];
  }

  Widget _content(double skip) {
    final st = _now - _sentStart + skip;
    final hover = Curves.ease.transform(_hoverT.value);
    return Stack(
      alignment: Alignment.center,
      clipBehavior: Clip.none,
      children: [
        _state(
          icon: _Glyph(
            svg: _planeSvg,
            state: _sent
                ? _takeOff.at(st, _Key.shown)
                : _land.at(_now - _iconStart + skip, _Key.hidden),
            iconDegrees: _sent ? 0 : 45 * hover,
            contrail: _sent ? st / _takeOff.seconds : null,
          ),
          text: widget.label,
          key: (i) => _sent
              ? _disappear.at(st - i * 0.03, _Key.shown)
              : _phase == _TextPhase.wave
                  ? _wave.at(_now - _textStart + skip - i * 0.02, _Key.shown)
                  : _slideDown.at(
                      _now - _textStart + skip - i * 0.03, _Key.hidden),
        ),
        if (_sent)
          _state(
            icon: _Glyph(
                svg: _checkSvg, state: _appear.at(st - 0.8, _Key.hidden)),
            text: widget.sentLabel,
            key: (i) => _slideDown.at(st - (i + 5) * 0.2, _Key.hidden),
          ),
      ],
    );
  }

  Widget _state({
    required Widget icon,
    required String text,
    required _Key Function(int) key,
  }) {
    var i = 0;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(width: 18, height: 18, child: icon),
        const SizedBox(width: 11),
        for (final c in text.characters)
          c == ' ' ? const SizedBox(width: 5) : _letter(c, key(i++)),
      ],
    );
  }

  Widget _letter(String c, _Key k) => _transformed(
        k,
        Text(
          c,
          style: TextStyle(
            fontSize: 18,
            height: 1.2,
            fontWeight: FontWeight.w600,
            color: Color.lerp(Colors.black, kSoftPrimary, k.tint),
            shadows: const [
              Shadow(
                  offset: Offset(0, 1), blurRadius: 1, color: Color(0x4D000000))
            ],
          ),
        ),
      );
}

Widget _transformed(_Key k, Widget child) {
  if (k.blur > 0.05) {
    child = ImageFiltered(
      imageFilter: ui.ImageFilter.blur(
          sigmaX: k.blur, sigmaY: k.blur, tileMode: TileMode.decal),
      child: child,
    );
  }
  return Opacity(
    opacity: k.opacity.clamp(0.0, 1.0),
    child: Transform(
      alignment: Alignment.center,
      transform: Matrix4.translationValues(k.dx, k.dy, 0)
        ..rotateZ(k.deg * math.pi / 180)
        ..scale(k.scale, k.scale),
      child: child,
    ),
  );
}

class _Glyph extends StatelessWidget {
  final String svg;
  final _Key state;
  final double iconDegrees;

  /// 비행운 진행률. null 이면 그리지 않는다.
  final double? contrail;

  const _Glyph(
      {required this.svg,
      required this.state,
      this.iconDegrees = 0,
      this.contrail});

  @override
  Widget build(BuildContext context) {
    Widget picture(Color c) => SvgPicture.string(svg,
        width: 18,
        height: 18,
        colorFilter: ColorFilter.mode(c, BlendMode.srcIn));
    final p = contrail;
    return Transform.rotate(
      angle: iconDegrees * math.pi / 180,
      child: Transform.scale(
        scale: 1.25,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            if (p != null && p < 1)
              Positioned(
                left: -5,
                top: 9,
                child: Opacity(
                  opacity: _track(p, const [0, 0.6, 1], const [1, 0.7, 0]),
                  child: Container(
                    height: 2,
                    width: _track(
                        p, const [0, 0.08, 0.6, 1], const [0, 15, 80, 160]),
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                          colors: [Color(0x00000000), Color(0x80000000)]),
                    ),
                  ),
                ),
              ),
            _transformed(
              state,
              Stack(clipBehavior: Clip.none, children: [
                Transform.translate(
                  offset: const Offset(0, 0.75),
                  child: ImageFiltered(
                    imageFilter: ui.ImageFilter.blur(
                        sigmaX: 0.45, sigmaY: 0.45, tileMode: TileMode.decal),
                    child: picture(const Color(0x80000000)),
                  ),
                ),
                picture(Color.lerp(Colors.black, kSoftPrimary, state.tint)!),
              ]),
            ),
          ],
        ),
      ),
    );
  }

  static double _track(double p, List<double> at, List<double> v) {
    for (var i = 0; i < at.length - 1; i++) {
      if (p <= at[i + 1]) {
        final u = ((p - at[i]) / (at[i + 1] - at[i])).clamp(0.0, 1.0);
        return v[i] + (v[i + 1] - v[i]) * u;
      }
    }
    return v.last;
  }
}

/// 버튼 몸체. 아래부터 테두리+바탕(:after), 도는 빛(.outline), 안쪽 면(:before).
class _ShellPainter extends CustomPainter {
  final double hover;
  final double spin;
  const _ShellPainter(this.hover, this.spin);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;

    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(1 + 0.05 * hover, 1 + 0.1 * hover);
    canvas.translate(-size.width / 2, -size.height / 2);
    paintSoftSurface(canvas, rect, kSoftRadius, borderWidth: 2.5);
    if (hover > 0) {
      final inner =
          RRect.fromRectAndRadius(rect, const Radius.circular(kSoftRadius))
              .deflate(2.5);
      canvas.clipRRect(inner);
      canvas.drawDRRect(
        inner.inflate(10),
        inner.shift(const Offset(0, -1)),
        Paint()
          ..color = Colors.white.withOpacity(hover)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.5),
      );
    }
    canvas.restore();

    if (hover > 0) {
      final o = Rect.fromLTRB(-3.5, -2, size.width + 3.5, size.height + 2);
      canvas.drawRRect(
        RRect.fromRectAndRadius(o, const Radius.circular(kSoftRadius)),
        Paint()
          ..shader = SweepGradient(
            colors: [
              const Color(0x00FFFFFF),
              Colors.white.withOpacity(hover),
              const Color(0x00FFFFFF),
            ],
            stops: const [0.6, 0.8, 1],
            transform: GradientRotation(math.pi / 2 + spin * 2 * math.pi),
          ).createShader(o),
      );
    }

    final face = Rect.fromLTRB(6, 7, size.width - 6, size.height - 6);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
          face, Radius.circular(math.min(30, face.height / 2))),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [kSoftNeutral1, kSoftNeutral2],
        ).createShader(face)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 0.5),
    );
  }

  @override
  bool shouldRepaint(_ShellPainter old) =>
      old.hover != hover || old.spin != spin;
}

/// 위는 밝고 아래로 갈수록 진한 테두리를 두른 입체 면.
void paintSoftSurface(Canvas canvas, Rect rect, double radius,
    {double borderWidth = 1.5, bool dark = false}) {
  final outer = RRect.fromRectAndRadius(rect, Radius.circular(radius));
  Shader vertical(Color a, Color b) => LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [a, b]).createShader(rect);
  canvas.drawRRect(
      outer,
      Paint()
        ..shader = dark
            ? vertical(const Color(0x40FFFFFF), const Color(0x99000000))
            : vertical(const Color(0x1A000000), const Color(0x73000000)));
  canvas.drawRRect(
      outer.deflate(borderWidth),
      Paint()
        ..shader = dark
            ? vertical(const Color(0xFF34353B), const Color(0xFF28292E))
            : vertical(kSoftNeutral1, kSoftNeutral2));
}

class _SurfacePainter extends CustomPainter {
  final double radius;
  final bool dark;
  const _SurfacePainter(this.radius, this.dark);

  @override
  void paint(Canvas canvas, Size size) =>
      paintSoftSurface(canvas, Offset.zero & size, radius, dark: dark);

  @override
  bool shouldRepaint(_SurfacePainter old) =>
      old.radius != radius || old.dark != dark;
}

/// [SendButton] 과 같은 재질의 판. 카드와 작은 버튼 바탕에 쓴다.
class SoftSurface extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;

  const SoftSurface({
    Key? key,
    required this.child,
    this.padding = EdgeInsets.zero,
    this.radius = kSoftRadius,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          boxShadow: const [
            BoxShadow(
                offset: Offset(0, 6), blurRadius: 14, color: Color(0x1F000000)),
            BoxShadow(
                offset: Offset(0, 2), blurRadius: 3, color: Color(0x0D000000)),
          ],
        ),
        child: CustomPaint(
          painter: _SurfacePainter(
              radius, Theme.of(context).brightness == Brightness.dark),
          child: Padding(padding: padding, child: child),
        ),
      );
}

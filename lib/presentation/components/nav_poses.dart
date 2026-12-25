import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// How each tab's glyph greets a tap: one short gesture that suits the thing it
/// draws. Parts are numbered in the order `AppIcons` lists them.
abstract final class NavPoses {
  /// The ghost hops, blinks at the top and lands blushing.
  static Matrix4? home(int part, double t) {
    if (t >= 1) return null;
    const double leap = 0.12, land = 0.54;
    final double stretch = switch (t) {
      < leap => 1 - 0.12 * Curves.easeOut.transform(t / leap),
      < land => 0.88 + 0.16 * _span(t, leap, 0.2) - 0.04 * _span(t, 0.2, 0.33),
      _ => 1 - _ring(_span(t, land, 1), 0.2),
    };
    final double air = _span(t, leap, land);
    final Matrix4 body = _about(12, 21, scaleX: 2 - stretch, scaleY: stretch)
      ..leftTranslateByDouble(0, -4 * 4.2 * air * (1 - air), 0, 1);
    return switch (part) {
      1 || 2 => body
        ..multiply(_about(
          12,
          11.3,
          scaleY: 1 - 0.9 * math.sin(math.pi * _span(t, 0.22, 0.5)),
        )),
      3 || 4 => body
        ..multiply(_cheek(
          part,
          Curves.easeOutBack.transform(_span(t, land, 0.9)),
        )),
      _ => body,
    };
  }

  /// Leaving Home, the ghost stops blushing.
  static Matrix4? homeLeave(int part, double t) {
    final Matrix4? body = settle(part, t);
    if (part < 3) return body;
    return (body ?? Matrix4.identity())
      ..multiply(_cheek(part, 1 - _span(t, 0, 0.3)));
  }

  /// The leaning book is stood upright, then drops back against its
  /// neighbours, which take the knock.
  static Matrix4? library(int part, double t) {
    if (t >= 1) return null;
    const double hit = 0.56;
    if (part == 2) {
      final double turn = switch (t) {
        < 0.3 => 0.24 * Curves.easeOut.transform(t / 0.3),
        < hit => 0.24 * (1 - Curves.easeIn.transform(_span(t, 0.3, hit))),
        _ => 0.05 * math.sin(math.pi * _span(t, hit, 0.86)),
      };
      return _about(19.6, 20.4, turn: turn);
    }
    final double knock = _ring(_span(t, part == 1 ? hit : hit + 0.06, 1), 1);
    return _about(
      part == 1 ? 9.7 : 3.5,
      20,
      turn: (part == 1 ? -0.16 : -0.1) * knock,
    );
  }

  /// The glass tips up from the end of its handle, as if picked up, and
  /// swings back.
  static Matrix4? search(int part, double t) =>
      t >= 1 ? null : _about(20.2, 20.2, turn: _ring(t, 0.62, swings: 1.05));

  /// The shoulders perk up and the head follows a beat later.
  static Matrix4? you(int part, double t) {
    if (t >= 1) return null;
    if (part == 1) return _about(12, 21, scaleY: 1 + _ring(t, 0.3));
    return Matrix4.translationValues(0, -_ring(_span(t, 0.05, 1), 4.4), 0);
  }

  static Matrix4? pop(int part, double t) {
    if (t >= 1) return null;
    final double scale = 1 + _ring(t, 0.24);
    return _about(12, 12, scaleX: scale, scaleY: scale);
  }

  /// The glyph left behind sinks a little.
  static Matrix4? settle(int part, double t) {
    final double dip = math.sin(math.pi * _span(t, 0, 0.45));
    if (dip <= 0) return null;
    return _about(12, 21, scaleX: 1 - 0.04 * dip, scaleY: 1 - 0.1 * dip);
  }

  static Matrix4 _cheek(int part, double scale) => _about(
        part == 3 ? 6.9 : 17.1,
        14.8,
        scaleX: scale,
        scaleY: scale,
      );

  /// How far [t] is through `start..end`, held at both ends.
  static double _span(double t, double start, double end) =>
      ((t - start) / (end - start)).clamp(0.0, 1.0);

  /// A push that swings back and dies out by 1. It peaks near half of [size].
  static double _ring(double t, double size, {double swings = 1.4}) =>
      size * math.sin(2 * math.pi * swings * t) * math.exp(-3.2 * t) * (1 - t);

  static Matrix4 _about(
    double x,
    double y, {
    double scaleX = 1,
    double scaleY = 1,
    double turn = 0,
  }) =>
      Matrix4.translationValues(x, y, 0)
        ..rotateZ(turn)
        ..scaleByDouble(scaleX, scaleY, 1, 1)
        ..translateByDouble(-x, -y, 0, 1);
}

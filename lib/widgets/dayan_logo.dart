/*
 *     Copyright (C) 2026 Valeri Gokadze
 *
 *     Musify is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version.
 *
 *     Musify is distributed in the hope that it will be useful,
 *     but WITHOUT ANY WARRANTY; without even the implied warranty of
 *     MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 *     GNU General Public License for more details.
 *
 *     You should have received a copy of the GNU General Public License
 *     along with this program.  If not, see <https://www.gnu.org/licenses/>.
 *
 *
 *     For more information about Musify, including how to contribute,
 *     please visit: https://github.com/gokadzev/Musify
 */

import 'package:material_ui/material_ui.dart';

/// The "D" with a play button, drawn as vectors so it is sharp at any size.
class DayanMark extends StatelessWidget {
  const DayanMark({super.key, this.size = 32});

  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size(size * _MarkPainter.aspectRatio, size),
    painter: _MarkPainter(Theme.of(context).colorScheme.primary),
  );
}

/// The full "Dayan" name, with the mark standing in for the D.
class DayanWordmark extends StatelessWidget {
  const DayanWordmark({super.key, this.height = 26});

  /// Height of the mark; the letters are sized to match.
  final double height;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Dayan',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          // Lifts the mark from the bottom of the "y" onto the baseline.
          Padding(
            padding: EdgeInsets.only(bottom: height * 0.177),
            child: DayanMark(size: height),
          ),
          SizedBox(width: height * 0.06),
          Text(
            'ayan',
            textScaler: TextScaler.noScaling,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurface,
              fontFamily: 'Outfit',
              fontSize: height * 1.36,
              height: 1,
              leadingDistribution: TextLeadingDistribution.even,
              fontWeight: FontWeight.w700,
              letterSpacing: height * -0.045,
            ),
          ),
        ],
      ),
    );
  }
}

class _MarkPainter extends CustomPainter {
  const _MarkPainter(this.color);

  /// Brand green by default, otherwise the accent of the chosen palette.
  final Color color;

  // The artwork's own coordinates: 610 wide and 600 high.
  static const _width = 610.0;
  static const _height = 600.0;
  static const aspectRatio = _width / _height;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / _width, size.height / _height);

    final green = Paint()..color = color;
    final black = Paint()..color = Colors.black;
    const centre = Offset(310, 300);

    canvas
      ..drawPath(
        Path()
          ..moveTo(90, 0)
          ..lineTo(310, 0)
          ..arcToPoint(
            const Offset(310, 600),
            radius: const Radius.circular(300),
          )
          ..lineTo(90, 600)
          ..arcToPoint(const Offset(0, 510), radius: const Radius.circular(90))
          ..lineTo(0, 90)
          ..arcToPoint(const Offset(90, 0), radius: const Radius.circular(90))
          ..close(),
        green,
      )
      ..drawCircle(centre, 208, black)
      ..drawCircle(centre, 156, green);

    final triangle = Path()
      ..moveTo(266, 220)
      ..lineTo(398, 300)
      ..lineTo(266, 380)
      ..close();
    canvas
      ..drawPath(triangle, black)
      ..drawPath(
        triangle,
        Paint()
          ..color = Colors.black
          ..style = PaintingStyle.stroke
          ..strokeWidth = 34
          ..strokeJoin = StrokeJoin.round,
      );
  }

  @override
  bool shouldRepaint(_MarkPainter old) => old.color != color;
}

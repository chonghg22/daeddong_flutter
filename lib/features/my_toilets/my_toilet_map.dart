import 'package:flutter/material.dart';
import 'package:flutter_naver_map/flutter_naver_map.dart';

import 'package:daeddong/features/my_toilets/my_toilet.dart';

extension MyToiletCoordinates on MyToilet {
  NLatLng get position => NLatLng(latitude, longitude);
}

class MyToiletPin extends StatelessWidget {
  const MyToiletPin({super.key, required this.color});
  final Color color;
  static const size = Size(36, 48);

  @override
  Widget build(BuildContext context) => SizedBox.fromSize(
    size: size,
    child: CustomPaint(
      painter: _PinPainter(color),
      child: const Align(
        alignment: Alignment.topCenter,
        child: Padding(
          padding: EdgeInsets.only(top: 8),
          child: Icon(Icons.lock_outline, size: 17, color: Colors.white),
        ),
      ),
    ),
  );
}

class _PinPainter extends CustomPainter {
  const _PinPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final pin = Path()
      ..moveTo(w / 2, h - 2)
      ..cubicTo(w * .41, h * .85, 1.5, h * .65, 1.5, h * .41)
      ..cubicTo(1.5, h * .19, w * .18, 1.5, w / 2, 1.5)
      ..cubicTo(w * .82, 1.5, w - 1.5, h * .19, w - 1.5, h * .41)
      ..cubicTo(w - 1.5, h * .65, w * .59, h * .85, w / 2, h - 2)
      ..close();
    canvas.drawShadow(pin, Colors.black, 2, true);
    canvas.drawPath(pin, Paint()..color = color);
    canvas.drawPath(
      pin,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(covariant _PinPainter oldDelegate) =>
      oldDelegate.color != color;
}

Future<NOverlayImage> myToiletPinImage(BuildContext context) =>
    NOverlayImage.fromWidget(
      widget: MyToiletPin(color: Theme.of(context).colorScheme.primary),
      size: MyToiletPin.size,
      context: context,
    );

NMarker myToiletMarker(MyToilet place, NOverlayImage image, String overlayId) =>
    NMarker(
      id: overlayId,
      position: place.position,
      icon: image,
      size: MyToiletPin.size,
      isHideCollidedMarkers: false,
    )..setZIndex(100);

/// Background map only. Its camera never drives the public map provider.
class MyToiletMap extends StatelessWidget {
  const MyToiletMap({
    super.key,
    required this.position,
    this.zoom = 16,
    this.interactive = false,
    this.onMapReady,
    this.onCameraChange,
    this.onCameraIdle,
    this.showPin = true,
  });

  final NLatLng position;
  final double zoom;
  final bool interactive;
  final void Function(NaverMapController)? onMapReady;
  final void Function(NCameraUpdateReason, bool)? onCameraChange;
  final VoidCallback? onCameraIdle;
  final bool showPin;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      IgnorePointer(
        ignoring: !interactive,
        child: NaverMap(
          options: NaverMapViewOptions(
            initialCameraPosition: NCameraPosition(
              target: position,
              zoom: zoom,
            ),
            tiltGesturesEnable: false,
            rotationGesturesEnable: false,
            locationButtonEnable: false,
          ),
          onMapReady: onMapReady,
          onCameraChange: onCameraChange,
          onCameraIdle: onCameraIdle,
        ),
      ),
      if (showPin)
        IgnorePointer(
          child: Center(
            child: Transform.translate(
              offset: const Offset(0, -22),
              child: MyToiletPin(color: Theme.of(context).colorScheme.primary),
            ),
          ),
        ),
    ],
  );
}

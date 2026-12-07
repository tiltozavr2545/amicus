import 'package:flutter/material.dart';

import '../../shared/bounded_image.dart';

class WallpaperBackground extends StatelessWidget {
  const WallpaperBackground({
    super.key,
    required this.image,
    required this.child,
    this.decodeViewport,
  });

  final ImageProvider? image;
  final Widget child;
  final Size? decodeViewport;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      if (image case final source?)
        Positioned.fill(
          child: IgnorePointer(
            child: LayoutBuilder(
              builder: (context, constraints) => Image(
                image: boundedImage(
                  source,
                  decodeViewport ?? constraints.biggest,
                  MediaQuery.devicePixelRatioOf(context),
                ),
                fit: BoxFit.cover,
                opacity: const AlwaysStoppedAnimation(0.35),
                excludeFromSemantics: true,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
          ),
        ),
      child,
    ],
  );
}

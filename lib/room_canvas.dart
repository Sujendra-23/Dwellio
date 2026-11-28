import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'domain.dart';

Color itemColor(SceneItem item, {bool selected = false, Color? selectedColor}) {
  if (selected) return selectedColor ?? const Color(0xff685585);
  return switch (item.category) {
    'sofa' => const Color(0xff7a9086),
    'chair' => const Color(0xffb19c81),
    'table' || 'dining_table' || 'desk' => const Color(0xffc5aa86),
    'lamp' => const Color(0xff6f7880),
    'rug' => const Color(0xffd8cab6),
    'bed' => const Color(0xff9eaab7),
    _ => const Color(0xff9c8f82),
  };
}

class FloorPlan extends StatefulWidget {
  final RoomSpec spec;
  final List<SceneItem> items;
  final String? selected;
  final ValueChanged<String?>? onSelect;
  final ValueChanged<String>? onActivate;
  final ValueChanged<List<SceneItem>>? onMove;
  const FloorPlan({
    super.key,
    required this.spec,
    required this.items,
    this.selected,
    this.onSelect,
    this.onActivate,
    this.onMove,
  });
  @override
  State<FloorPlan> createState() => _FloorPlanState();
}

class _FloorPlanState extends State<FloorPlan> {
  List<SceneItem>? draft;
  String? dragging;
  @override
  void didUpdateWidget(covariant FloorPlan old) {
    super.didUpdateWidget(old);
    if (old.items != widget.items) {
      draft = null;
      dragging = null;
    }
  }

  Rect bounds(Size size) {
    final pad = 30.0;
    final ratio = math.min(
      (size.width - pad * 2) / widget.spec.width,
      (size.height - pad * 2) / widget.spec.length,
    );
    return Rect.fromLTWH(
      (size.width - widget.spec.width * ratio) / 2,
      (size.height - widget.spec.length * ratio) / 2,
      widget.spec.width * ratio,
      widget.spec.length * ratio,
    );
  }

  SceneItem? hit(Offset p, Size size) {
    final box = bounds(size), scale = box.width / widget.spec.width;
    final matches =
        (draft ?? widget.items)
            .where(
              (i) => Rect.fromLTWH(
                box.left + i.x * scale,
                box.top + i.z * scale,
                i.footprintWidth * scale,
                i.footprintDepth * scale,
              ).inflate(12).contains(p),
            )
            .toList()
          ..sort((a, b) => (a.isRug ? 1 : 0).compareTo(b.isRug ? 1 : 0));
    return matches.firstOrNull;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) => GestureDetector(
      onTapUp: widget.onSelect == null
          ? null
          : (d) {
              final id = hit(d.localPosition, c.biggest)?.id;
              widget.onSelect!(id);
              if (id != null) widget.onActivate?.call(id);
            },
      onPanStart: widget.onMove == null
          ? null
          : (d) {
              final item = hit(d.localPosition, c.biggest);
              if (item != null && !item.locked) {
                dragging = item.id;
                draft = List.of(widget.items);
                widget.onSelect?.call(item.id);
              }
            },
      onPanUpdate: widget.onMove == null
          ? null
          : (d) {
              if (dragging == null) return;
              final scale = bounds(c.biggest).width / widget.spec.width;
              setState(
                () => draft = draft!
                    .map(
                      (i) => i.id == dragging
                          ? i.copy(
                              x:
                                  ((i.x + d.delta.dx / scale) / 50).round() *
                                  50.0,
                              z:
                                  ((i.z + d.delta.dy / scale) / 50).round() *
                                  50.0,
                            )
                          : i,
                    )
                    .toList(),
              );
            },
      onPanEnd: widget.onMove == null
          ? null
          : (_) {
              if (draft != null && dragging != null) {
                widget.onMove!(draft!);
              }
              dragging = null;
            },
      onPanCancel: () {
        setState(() {
          draft = null;
          dragging = null;
        });
      },
      child: CustomPaint(
        size: Size.infinite,
        painter: _PlanPainter(
          widget.spec,
          draft ?? widget.items,
          widget.selected,
          Theme.of(context).colorScheme,
          bounds(c.biggest),
        ),
      ),
    ),
  );
}

class _PlanPainter extends CustomPainter {
  final RoomSpec spec;
  final List<SceneItem> items;
  final String? selected;
  final ColorScheme colors;
  final Rect room;
  _PlanPainter(this.spec, this.items, this.selected, this.colors, this.room);
  void text(
    Canvas canvas,
    String value,
    Offset position, {
    Color? color,
    double size = 11,
  }) {
    final p = TextPainter(
      text: TextSpan(
        text: value,
        style: TextStyle(color: color ?? colors.onSurface, fontSize: size),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    p.paint(canvas, position - Offset(p.width / 2, p.height / 2));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final scale = room.width / spec.width;
    canvas.drawRect(room, Paint()..color = colors.surfaceContainerLow);
    final grid = Paint()
      ..color = colors.outlineVariant
      ..strokeWidth = .5;
    for (double x = 0; x <= spec.width; x += 500) {
      canvas.drawLine(
        Offset(room.left + x * scale, room.top),
        Offset(room.left + x * scale, room.bottom),
        grid,
      );
    }
    for (double z = 0; z <= spec.length; z += 500) {
      canvas.drawLine(
        Offset(room.left, room.top + z * scale),
        Offset(room.right, room.top + z * scale),
        grid,
      );
    }
    canvas.drawRect(
      room,
      Paint()
        ..color = colors.outline
        ..strokeWidth = 2
        ..style = PaintingStyle.stroke,
    );
    text(
      canvas,
      '${(spec.width / 1000).toStringAsFixed(2)} m',
      Offset(room.center.dx, room.top - 15),
    );
    text(
      canvas,
      '${(spec.length / 1000).toStringAsFixed(2)} m',
      Offset(room.center.dx, room.bottom + 15),
    );
    if (spec.doorMeasured) {
      final door = Rect.fromLTWH(
        room.left + spec.doorX * scale,
        room.bottom - spec.doorClearance * scale,
        spec.doorWidth * scale,
        spec.doorClearance * scale,
      );
      canvas.drawRect(
        door,
        Paint()..color = colors.errorContainer.withValues(alpha: .65),
      );
      text(canvas, 'Door', door.center, color: colors.onErrorContainer);
    }
    final ordered = List<SceneItem>.of(items)
      ..sort((a, b) => (a.isRug ? 0 : 1).compareTo(b.isRug ? 0 : 1));
    for (final item in ordered) {
      final rect = Rect.fromLTWH(
        room.left + item.x * scale,
        room.top + item.z * scale,
        item.footprintWidth * scale,
        item.footprintDepth * scale,
      );
      final color = itemColor(
        item,
        selected: item.id == selected,
        selectedColor: colors.primary,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(3)),
        Paint()..color = color,
      );
      if (item.id == selected) {
        canvas.drawRect(
          rect.inflate(2),
          Paint()
            ..color = colors.primary
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        );
      }
      if (rect.width > 30 && rect.height > 20) {
        final label = '${items.indexOf(item) + 1}';
        text(
          canvas,
          label,
          rect.center,
          color: color.computeLuminance() > .4 ? Colors.black : Colors.white,
          size: 13,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _PlanPainter old) => true;
}

class Room3D extends StatefulWidget {
  final RoomSpec spec;
  final List<SceneItem> items;
  final String? selected;
  final ValueChanged<String>? onActivate;
  const Room3D({
    super.key,
    required this.spec,
    required this.items,
    this.selected,
    this.onActivate,
  });
  @override
  State<Room3D> createState() => _Room3DState();
}

class _Room3DState extends State<Room3D> {
  double yaw = -.55, pitch = .75, zoom = 1, baseZoom = 1;
  @override
  Widget build(BuildContext context) {
    final painter = _ScenePainter(
      widget.spec,
      widget.items,
      widget.selected,
      yaw,
      pitch,
      zoom,
      Theme.of(context).colorScheme,
    );
    return Semantics(
      label:
          'Interactive 3D layout. Tap a catalog item to shop, drag to orbit, or pinch to zoom. Furniture uses dimension blocks.',
      child: GestureDetector(
        onTapUp: (d) {
          final id = painter.itemAt(d.localPosition);
          if (id != null) widget.onActivate?.call(id);
        },
        onScaleStart: (_) => baseZoom = zoom,
        onScaleUpdate: (d) => setState(() {
          yaw += d.focalPointDelta.dx * .008;
          pitch = (pitch + d.focalPointDelta.dy * .005).clamp(.15, 1.4);
          zoom = (baseZoom * d.scale).clamp(.5, 2.5);
        }),
        child: CustomPaint(size: Size.infinite, painter: painter),
      ),
    );
  }
}

class _V {
  final double x, y, z;
  const _V(this.x, this.y, this.z);
}

class _Face {
  final List<Offset> points;
  final double depth;
  final Color color;
  final String? itemId;
  _Face(this.points, this.depth, this.color, this.itemId);
}

class _ScenePainter extends CustomPainter {
  final RoomSpec spec;
  final List<SceneItem> items;
  final String? selected;
  final double yaw, pitch, zoom;
  final ColorScheme colors;
  final List<(Path, String)> hits = [];
  String? itemAt(Offset p) {
    for (final (path, id) in hits.reversed) {
      if (path.contains(p)) return id;
    }
    return null;
  }

  _ScenePainter(
    this.spec,
    this.items,
    this.selected,
    this.yaw,
    this.pitch,
    this.zoom,
    this.colors,
  );
  @override
  void paint(Canvas canvas, Size size) {
    hits.clear();
    final distance = math.max(spec.width, spec.length) * 2.1 / zoom;
    final focal = math.min(size.width, size.height) * 1.45;
    _V view(_V v) {
      final x = v.x * math.cos(yaw) - v.z * math.sin(yaw),
          z = v.x * math.sin(yaw) + v.z * math.cos(yaw);
      return _V(
        x,
        v.y * math.cos(pitch) - z * math.sin(pitch),
        v.y * math.sin(pitch) + z * math.cos(pitch),
      );
    }

    Offset project(_V v) {
      final p = view(v), depth = math.max(100, distance - p.z);
      return Offset(
        size.width / 2 + p.x * focal / depth,
        size.height * .50 - p.y * focal / depth,
      );
    }

    final faces = <_Face>[];
    SceneItem? activeItem;
    void box(
      double x,
      double y,
      double z,
      double w,
      double h,
      double d,
      Color color,
    ) {
      var vertices = [
        _V(x, y, z),
        _V(x + w, y, z),
        _V(x + w, y + h, z),
        _V(x, y + h, z),
        _V(x, y, z + d),
        _V(x + w, y, z + d),
        _V(x + w, y + h, z + d),
        _V(x, y + h, z + d),
      ];
      final item = activeItem;
      if (item != null) {
        final originX = item.x - spec.width / 2,
            originZ = item.z - spec.length / 2;
        vertices = vertices.map((v) {
          final lx = v.x - originX, lz = v.z - originZ;
          final r = ((item.rotation.round() % 360) + 360) % 360;
          final p = switch (r) {
            90 => Offset(item.depth - lz, lx),
            180 => Offset(item.width - lx, item.depth - lz),
            270 => Offset(lz, item.width - lx),
            _ => Offset(lx, lz),
          };
          return _V(originX + p.dx, v.y, originZ + p.dy);
        }).toList();
      }
      const quads = [
        [0, 1, 2, 3],
        [4, 7, 6, 5],
        [0, 4, 5, 1],
        [3, 2, 6, 7],
        [0, 3, 7, 4],
        [1, 5, 6, 2],
      ];
      for (var f = 0; f < quads.length; f++) {
        final points = quads[f].map((n) => vertices[n]).toList();
        final shade = [.78, .92, .65, 1.0, .83, .9][f];
        final c = Color.fromRGBO(
          (color.r * 255 * shade).round(),
          (color.g * 255 * shade).round(),
          (color.b * 255 * shade).round(),
          1,
        );
        faces.add(
          _Face(
            points.map(project).toList(),
            points.fold<double>(0, (s, v) => s + view(v).z) / 4,
            c,
            activeItem?.id,
          ),
        );
      }
    }

    box(
      -spec.width / 2,
      -40,
      -spec.length / 2,
      spec.width,
      40,
      spec.length,
      colors.surfaceContainerHighest,
    );
    void drawFaces() {
      faces.sort((a, b) => a.depth.compareTo(b.depth));
      for (final f in faces) {
        final path = Path()..addPolygon(f.points, true);
        if (f.itemId != null) hits.add((path, f.itemId!));
        canvas.drawPath(path, Paint()..color = f.color);
        canvas.drawPath(
          path,
          Paint()
            ..color = colors.outline.withValues(alpha: .3)
            ..style = PaintingStyle.stroke
            ..strokeWidth = .5,
        );
      }
      faces.clear();
    }

    // The floor is behind all objects from the allowed above-floor camera angles.
    drawFaces();
    for (final item in items) {
      activeItem = item;
      final x = item.x - spec.width / 2, z = item.z - spec.length / 2;
      final w = item.width, d = item.depth, h = item.height;
      final color = itemColor(
        item,
        selected: item.id == selected,
        selectedColor: colors.primary,
      );
      if (item.category == 'sofa' ||
          item.category == 'chair' ||
          item.category == 'bed') {
        box(x, 0, z, w, h * .5, d, color);
        box(x, h * .5, z, w, h * .5, math.min(d * .2, 200), color);
      } else if (['table', 'desk', 'dining_table'].contains(item.category)) {
        box(x, h - 50, z, w, 50, d, color);
        for (final dx in [0.0, w - 55]) {
          for (final dz in [0.0, d - 55]) {
            box(x + dx, 0, z + dz, 55, h - 50, 55, color);
          }
        }
      } else if (item.category == 'lamp') {
        box(x + w * .4, 0, z + d * .4, w * .2, h * .85, d * .2, color);
        box(x, h * .85, z, w, h * .15, d, color);
      } else {
        box(x, 0, z, w, item.isRug ? 10 : h, d, color);
      }
    }
    drawFaces();
  }

  @override
  bool shouldRepaint(covariant _ScenePainter old) => true;
}

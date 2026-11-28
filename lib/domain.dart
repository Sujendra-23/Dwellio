import 'dart:convert';
import 'dart:math' as math;
import 'package:uuid/uuid.dart';

String newId() => const Uuid().v4();
bool validId(String id) => RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
).hasMatch(id);
bool validPhoto(String? id) =>
    id == null || RegExp(r'^[a-zA-Z0-9_-]+\.(jpg|jpeg|png|webp)$').hasMatch(id);
const designStyles = [
  'Scandinavian',
  'Japandi',
  'Modern',
  'Minimal',
  'Industrial',
  'Bohemian',
];
const roomTypes = ['Living room', 'Bedroom', 'Workspace', 'Dining room'];
String money(double? value, String country) => value == null
    ? 'Check retailer'
    : '${country == 'IN' ? '₹' : '\$'}${value == value.roundToDouble() ? value.toStringAsFixed(0) : value.toStringAsFixed(2)}';

class Product {
  final String id,
      name,
      category,
      country,
      color,
      currency,
      url,
      retailer,
      checkedAt;
  final String productKey;
  final double? width, depth, height, price;
  Product.fromJson(Map<String, dynamic> j)
    : id = j['id'],
      name = j['name'],
      category = j['category'],
      country = j['country'],
      color = j['color'] ?? '',
      currency = j['currency'],
      url = j['url'],
      retailer = j['retailer'],
      checkedAt = j['checkedAt'],
      productKey =
          j['productKey'] ??
          '${j['retailer']}:${(j['id'] as String).replaceFirst(RegExp(r'^(IN|US)-'), '')}',
      width = (j['width'] as num?)?.toDouble(),
      depth = (j['depth'] as num?)?.toDouble(),
      height = (j['height'] as num?)?.toDouble(),
      price = (j['price'] as num?)?.toDouble();
  bool get measured => width != null && depth != null && height != null;
  String get sizeLabel => measured
      ? '${(width! / 10).toStringAsFixed(0)} × ${(depth! / 10).toStringAsFixed(0)} × ${(height! / 10).toStringAsFixed(0)} cm'
      : 'Dimensions not verified';
}

class RoomSpec {
  final String name, type, country, postal, style, notes;
  final double width, length, height, budget, doorX, doorWidth, doorClearance;
  final bool doorMeasured;
  final String? photo;
  const RoomSpec({
    required this.name,
    this.type = 'Living room',
    this.country = 'IN',
    this.postal = '',
    this.style = 'Scandinavian',
    this.width = 4500,
    this.length = 3600,
    this.height = 2700,
    this.budget = 50000,
    this.notes = '',
    this.photo,
    this.doorMeasured = false,
    this.doorX = 0,
    this.doorWidth = 900,
    this.doorClearance = 900,
  });
  RoomSpec copy({
    String? name,
    String? type,
    String? country,
    String? postal,
    String? style,
    String? notes,
    String? photo,
    double? width,
    double? length,
    double? height,
    double? budget,
    bool? doorMeasured,
    double? doorX,
    double? doorWidth,
    double? doorClearance,
  }) => RoomSpec(
    name: name ?? this.name,
    type: type ?? this.type,
    country: country ?? this.country,
    postal: postal ?? this.postal,
    style: style ?? this.style,
    notes: notes ?? this.notes,
    photo: photo ?? this.photo,
    width: width ?? this.width,
    length: length ?? this.length,
    height: height ?? this.height,
    budget: budget ?? this.budget,
    doorMeasured: doorMeasured ?? this.doorMeasured,
    doorX: doorX ?? this.doorX,
    doorWidth: doorWidth ?? this.doorWidth,
    doorClearance: doorClearance ?? this.doorClearance,
  );
  Map<String, dynamic> toJson() => {
    'name': name,
    'type': type,
    'country': country,
    'postal': postal,
    'style': style,
    'notes': notes,
    'photo': photo,
    'width': width,
    'length': length,
    'height': height,
    'budget': budget,
    'doorMeasured': doorMeasured,
    'doorX': doorX,
    'doorWidth': doorWidth,
    'doorClearance': doorClearance,
  };
  factory RoomSpec.fromJson(Map<String, dynamic> j) {
    final spec = RoomSpec(
      name: j['name'],
      type: j['type'] ?? 'Living room',
      country: j['country'],
      postal: j['postal'] ?? '',
      style: j['style'],
      notes: j['notes'] ?? '',
      photo: j['photo'],
      width: (j['width'] as num).toDouble(),
      length: (j['length'] as num).toDouble(),
      height: (j['height'] as num).toDouble(),
      budget: (j['budget'] as num).toDouble(),
      doorMeasured: j['doorMeasured'] ?? false,
      doorX: (j['doorX'] as num? ?? 0).toDouble(),
      doorWidth: (j['doorWidth'] as num? ?? 900).toDouble(),
      doorClearance: (j['doorClearance'] as num? ?? 900).toDouble(),
    );
    spec.validate();
    return spec;
  }
  void validate() {
    if (!validPhoto(photo) || notes.length > 3000 || postal.length > 40) {
      throw const FormatException('Invalid photo reference or room notes.');
    }
    if (name.trim().isEmpty ||
        name.length > 120 ||
        !['IN', 'US'].contains(country) ||
        !roomTypes.contains(type) ||
        !designStyles.contains(style)) {
      throw const FormatException('Invalid room details.');
    }
    if ([
          width,
          length,
          height,
        ].any((v) => !v.isFinite || v < 100 || v > 100000) ||
        !budget.isFinite ||
        budget <= 0 ||
        budget > 100000000) {
      throw const FormatException(
        'Enter positive room measurements and a valid budget.',
      );
    }
    if (doorMeasured &&
        (!doorX.isFinite ||
            !doorWidth.isFinite ||
            !doorClearance.isFinite ||
            doorX < 0 ||
            doorWidth <= 0 ||
            doorClearance <= 0 ||
            doorX + doorWidth > width ||
            doorClearance > length)) {
      throw const FormatException(
        'The door and its clearance must stay inside the room.',
      );
    }
  }
}

class SceneItem {
  final String id, name, category, country;
  final String? productId;
  final double width, depth, height, x, z, rotation, hotspotX, hotspotY;
  final bool dimensionsVerified, locked, tagged;
  const SceneItem({
    required this.id,
    required this.name,
    required this.category,
    required this.country,
    this.productId,
    required this.width,
    required this.depth,
    required this.height,
    this.x = 100,
    this.z = 100,
    this.rotation = 0,
    this.hotspotX = .5,
    this.hotspotY = .5,
    this.dimensionsVerified = true,
    this.locked = false,
    this.tagged = false,
  });
  factory SceneItem.product(Product p, {double x = 100, double z = 100}) =>
      SceneItem(
        id: newId(),
        name: p.name,
        category: p.category,
        country: p.country,
        productId: p.id,
        width: p.width ?? 600,
        depth: p.depth ?? 600,
        height: p.height ?? 600,
        x: x,
        z: z,
        dimensionsVerified: p.measured,
      );
  double get footprintWidth => rotation.round() % 180 == 0 ? width : depth;
  double get footprintDepth => rotation.round() % 180 == 0 ? depth : width;
  bool get isRug => category == 'rug';
  SceneItem copy({
    double? x,
    double? z,
    double? rotation,
    double? hotspotX,
    double? hotspotY,
    bool? locked,
    bool? tagged,
  }) => SceneItem(
    id: id,
    name: name,
    category: category,
    country: country,
    productId: productId,
    width: width,
    depth: depth,
    height: height,
    x: x ?? this.x,
    z: z ?? this.z,
    rotation: rotation ?? this.rotation,
    hotspotX: hotspotX ?? this.hotspotX,
    hotspotY: hotspotY ?? this.hotspotY,
    dimensionsVerified: dimensionsVerified,
    locked: locked ?? this.locked,
    tagged: tagged ?? this.tagged,
  );
  SceneItem replace(Product p) => SceneItem(
    id: id,
    name: p.name,
    category: p.category,
    country: p.country,
    productId: p.id,
    width: p.width ?? width,
    depth: p.depth ?? depth,
    height: p.height ?? height,
    x: x,
    z: z,
    rotation: rotation,
    hotspotX: hotspotX,
    hotspotY: hotspotY,
    dimensionsVerified: p.measured,
    locked: locked,
    tagged: tagged,
  );
  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'category': category,
    'country': country,
    'productId': productId,
    'width': width,
    'depth': depth,
    'height': height,
    'x': x,
    'z': z,
    'rotation': rotation,
    'hotspotX': hotspotX,
    'hotspotY': hotspotY,
    'dimensionsVerified': dimensionsVerified,
    'locked': locked,
    'tagged': tagged,
  };
  factory SceneItem.fromJson(Map<String, dynamic> j) {
    double n(String k, double fallback) =>
        (j[k] as num? ?? fallback).toDouble();
    final i = SceneItem(
      id: j['id'],
      name: j['name'],
      category: j['category'],
      country: j['country'],
      productId: j['productId'],
      width: n('width', 600),
      depth: n('depth', 600),
      height: n('height', 600),
      x: n('x', 0),
      z: n('z', 0),
      rotation: n('rotation', 0),
      hotspotX: n('hotspotX', .5).clamp(0, 1),
      hotspotY: n('hotspotY', .5).clamp(0, 1),
      dimensionsVerified: j['dimensionsVerified'] ?? false,
      locked: j['locked'] ?? false,
      tagged: j['tagged'] ?? false,
    );
    if ([
          i.width,
          i.depth,
          i.height,
        ].any((v) => !v.isFinite || v <= 0 || v > 100000) ||
        [i.x, i.z, i.rotation].any((v) => !v.isFinite) ||
        i.rotation % 90 != 0 ||
        i.id.isEmpty ||
        i.id.length > 100 ||
        !i.hotspotX.isFinite ||
        !i.hotspotY.isFinite ||
        i.name.length > 200) {
      throw const FormatException('Invalid furniture geometry.');
    }
    return i;
  }
}

class DesignVersion {
  final String id, label, createdAt, notes;
  final RoomSpec spec;
  final List<SceneItem> items;
  final String? image;
  DesignVersion({
    String? id,
    required this.label,
    required this.spec,
    required List<SceneItem> items,
    this.image,
    this.notes = '',
    String? createdAt,
  }) : id = id ?? newId(),
       createdAt = createdAt ?? DateTime.now().toUtc().toIso8601String(),
       items = List.unmodifiable(items);
  Map<String, dynamic> toJson() => {
    'id': id,
    'label': label,
    'createdAt': createdAt,
    'notes': notes,
    'spec': spec.toJson(),
    'items': items.map((i) => i.toJson()).toList(),
    'image': image,
  };
  factory DesignVersion.fromJson(Map<String, dynamic> j) {
    if (j['id'] is! String ||
        !validId(j['id']) ||
        j['createdAt'] is! String ||
        DateTime.tryParse(j['createdAt']) == null ||
        !validPhoto(j['image']) ||
        (j['items'] as List).length > 100 ||
        (j['notes'] as String? ?? '').length > 12000) {
      throw const FormatException('Invalid design version.');
    }
    final version = DesignVersion(
      id: j['id'],
      label: j['label'],
      createdAt: j['createdAt'],
      notes: j['notes'] ?? '',
      image: j['image'],
      spec: RoomSpec.fromJson(Map<String, dynamic>.from(j['spec'])),
      items: (j['items'] as List)
          .map((i) => SceneItem.fromJson(Map<String, dynamic>.from(i)))
          .toList(),
    );
    if (version.items.map((i) => i.id).toSet().length != version.items.length) {
      throw const FormatException('Furniture IDs must be unique in a version.');
    }
    return version;
  }
}

class RoomProject {
  final String id, createdAt;
  final List<DesignVersion> versions;
  final List<String> path;
  final int cursor;
  final bool archived;
  final String? owner;
  RoomProject({
    String? id,
    String? createdAt,
    required List<DesignVersion> versions,
    required List<String> path,
    this.cursor = 0,
    this.archived = false,
    this.owner,
  }) : id = id ?? newId(),
       createdAt = createdAt ?? DateTime.now().toUtc().toIso8601String(),
       versions = List.unmodifiable(versions),
       path = List.unmodifiable(path);
  factory RoomProject.create(
    RoomSpec spec, {
    List<SceneItem> items = const [],
  }) {
    final v = DesignVersion(label: 'Original brief', spec: spec, items: items);
    return RoomProject(versions: [v], path: [v.id]);
  }
  DesignVersion get current => versions.firstWhere((v) => v.id == path[cursor]);
  bool get canUndo => cursor > 0;
  bool get canRedo => cursor < path.length - 1;
  RoomProject copy({
    List<DesignVersion>? versions,
    List<String>? path,
    int? cursor,
    bool? archived,
    String? owner,
  }) => RoomProject(
    id: id,
    createdAt: createdAt,
    versions: versions ?? this.versions,
    path: path ?? this.path,
    cursor: cursor ?? this.cursor,
    archived: archived ?? this.archived,
    owner: owner ?? this.owner,
  );
  RoomProject commit(DesignVersion version) => copy(
    versions: [...versions, version],
    path: [...path.take(cursor + 1), version.id],
    cursor: cursor + 1,
  );
  RoomProject undo() => canUndo ? copy(cursor: cursor - 1) : this;
  RoomProject redo() => canRedo ? copy(cursor: cursor + 1) : this;
  RoomProject restore(String versionId) {
    if (!versions.any((v) => v.id == versionId)) {
      throw const FormatException('Version not found.');
    }
    final index = path.indexOf(versionId);
    return index >= 0
        ? copy(cursor: index)
        : copy(path: [...path.take(cursor + 1), versionId], cursor: cursor + 1);
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'createdAt': createdAt,
    'versions': versions.map((v) => v.toJson()).toList(),
    'path': path,
    'cursor': cursor,
    'archived': archived,
    'owner': owner,
  };
  factory RoomProject.fromJson(Map<String, dynamic> j) {
    final versions = (j['versions'] as List)
        .map((v) => DesignVersion.fromJson(Map<String, dynamic>.from(v)))
        .toList();
    final path = List<String>.from(j['path']);
    final cursor = j['cursor'] as int;
    if (versions.isEmpty ||
        j['id'] is! String ||
        !validId(j['id']) ||
        j['createdAt'] is! String ||
        DateTime.tryParse(j['createdAt']) == null ||
        versions.map((v) => v.id).toSet().length != versions.length ||
        versions.length > 1000 ||
        path.isEmpty ||
        cursor < 0 ||
        cursor >= path.length ||
        path.any((id) => !versions.any((v) => v.id == id))) {
      throw const FormatException('Invalid project history.');
    }
    return RoomProject(
      id: j['id'],
      createdAt: j['createdAt'],
      versions: versions,
      path: path,
      cursor: cursor,
      archived: j['archived'] ?? false,
      owner: j['owner'],
    );
  }
  RoomProject clone() =>
      RoomProject.fromJson(jsonDecode(jsonEncode(toJson()))).copy();
}

/// Keep both devices' branches. The preferred device retains its active pointer.
RoomProject mergeProjects(RoomProject preferred, RoomProject other) {
  if (preferred.id != other.id) {
    throw const FormatException('Cannot merge different projects.');
  }
  final versions = {for (final v in other.versions) v.id: v};
  for (final v in preferred.versions) {
    final old = versions[v.id];
    if (old != null && jsonEncode(old.toJson()) != jsonEncode(v.toJson())) {
      throw const FormatException(
        'A saved version differs between devices. Export each project before resolving the conflict.',
      );
    }
    versions[v.id] = v;
  }
  if (versions.length > 1000) {
    throw const FormatException(
      'This project has reached its history limit. Export it and start a new room.',
    );
  }
  return preferred.copy(versions: versions.values.toList());
}

bool intersects(
  double ax,
  double az,
  double aw,
  double ad,
  double bx,
  double bz,
  double bw,
  double bd, {
  double gap = 0,
}) =>
    ax < bx + bw + gap &&
    ax + aw + gap > bx &&
    az < bz + bd + gap &&
    az + ad + gap > bz;

class FitReport {
  final List<String> conflicts, unknowns;
  FitReport(this.conflicts, this.unknowns);
  String get title => conflicts.isNotEmpty
      ? 'Layout conflicts'
      : unknowns.isNotEmpty
      ? 'Fit needs verification'
      : 'Basic geometry checks passed';
  bool get basicPass => conflicts.isEmpty && unknowns.isEmpty;
}

FitReport checkFit(RoomSpec spec, List<SceneItem> items) {
  final conflicts = <String>[], unknowns = <String>[];
  if (!spec.doorMeasured) {
    unknowns.add('Door position and clearance have not been entered.');
  }
  for (var n = 0; n < items.length; n++) {
    final a = items[n];
    if (!a.dimensionsVerified) {
      unknowns.add('${a.name}: dimensions are unverified.');
    }
    if (a.x < 0 ||
        a.z < 0 ||
        a.x + a.footprintWidth > spec.width ||
        a.z + a.footprintDepth > spec.length ||
        a.height > spec.height) {
      conflicts.add('${a.name} extends beyond the measured room.');
    }
    if (spec.doorMeasured &&
        !a.isRug &&
        intersects(
          a.x,
          a.z,
          a.footprintWidth,
          a.footprintDepth,
          spec.doorX,
          spec.length - spec.doorClearance,
          spec.doorWidth,
          spec.doorClearance,
        )) {
      conflicts.add('${a.name} blocks the entered door clearance.');
    }
    if (a.isRug) continue;
    for (final b in items.skip(n + 1)) {
      if (!b.isRug &&
          intersects(
            a.x,
            a.z,
            a.footprintWidth,
            a.footprintDepth,
            b.x,
            b.z,
            b.footprintWidth,
            b.footprintDepth,
          )) {
        conflicts.add('${a.name} overlaps ${b.name}.');
      }
    }
  }
  return FitReport(conflicts, unknowns);
}

List<SceneItem> planLayout(
  RoomSpec spec,
  List<Product> catalog, {
  List<SceneItem> existing = const [],
}) {
  spec.validate();
  final items = existing.where((i) => i.locked).toList();
  var remaining =
      spec.budget -
      items.fold<double>(
        0,
        (sum, i) =>
            sum +
            (catalog
                    .where(
                      (p) => p.id == i.productId && p.country == spec.country,
                    )
                    .firstOrNull
                    ?.price ??
                0),
      );
  final categories = spec.type == 'Workspace'
      ? ['desk', 'chair', 'shelf', 'lamp', 'rug']
      : spec.type == 'Dining room'
      ? ['dining_table', 'chair', 'chair', 'lamp', 'shelf']
      : spec.type == 'Bedroom'
      ? ['bed', 'table', 'lamp', 'shelf', 'rug']
      : ['sofa', 'table', 'chair', 'lamp', 'shelf', 'rug'];
  for (final category in categories) {
    final choices =
        catalog
            .where(
              (p) =>
                  p.country == spec.country &&
                  p.category == category &&
                  p.measured &&
                  p.price != null &&
                  p.price! <= remaining,
            )
            .toList()
          ..sort((a, b) => a.price!.compareTo(b.price!));
    var placed = false;
    for (final product in choices) {
      var item = SceneItem.product(product);
      final maxX = math.max(0.0, spec.width - item.width - 100),
          maxZ = math.max(0.0, spec.length - item.depth - 100);
      final positions = <List<double>>[
        [100, 100],
        [maxX, 100],
        [maxX, maxZ],
        [100, maxZ],
        [spec.width / 2 - item.width / 2, spec.length / 2 - item.depth / 2],
      ];
      final step = math.max(
        250.0,
        (math.max(spec.width, spec.length) / 24 / 50).ceil() * 50.0,
      );
      for (double z = 100; z <= maxZ; z += step) {
        for (double x = 100; x <= maxX; x += step) {
          positions.add([x, z]);
        }
      }
      for (final position in positions) {
        item = item.copy(
          x: position[0],
          z: position[1],
          hotspotX: (position[0] + item.width / 2) / spec.width,
          hotspotY: (position[1] + item.depth / 2) / spec.length,
        );
        if (checkFit(spec, [...items, item]).conflicts.isEmpty) {
          items.add(item);
          remaining -= product.price!;
          placed = true;
          break;
        }
      }
      if (placed) break;
    }
  }
  return List.unmodifiable(items);
}

class VoiceAction {
  final String intent, summary;
  final Map<String, dynamic> parameters;
  const VoiceAction(this.intent, this.summary, [this.parameters = const {}]);
}

VoiceAction? interpretCommand(String transcript) {
  final s = transcript.trim().toLowerCase();
  if (RegExp(r'^(undo|go back|previous design)[.!]?$').hasMatch(s)) {
    return const VoiceAction('undo', 'Undo the last change');
  }
  if (RegExp(r'^(redo|go forward|next design)[.!]?$').hasMatch(s)) {
    return const VoiceAction('redo', 'Redo the last undone change');
  }
  if (s.contains('fit') || s.contains('clearance')) {
    return const VoiceAction(
      'fit',
      'Check room bounds, overlap and door clearance',
    );
  }
  final budget = RegExp(
    r'(?:budget|under|below)\s*(?:to|of|is)?\s*[₹\$]?\s*([0-9][0-9,.]*)\s*(k|thousand)?',
  ).firstMatch(s);
  if (budget != null) {
    final n = double.tryParse(budget.group(1)!.replaceAll(',', ''));
    if (n != null && n > 0) {
      final amount = n * (budget.group(2) != null ? 1000 : 1);
      return VoiceAction(
        'budget',
        'Set the budget to ${amount.toStringAsFixed(0)}',
        {'budget': amount},
      );
    }
  }
  if (s.contains('replace') ||
      s.startsWith('find ') ||
      s.startsWith('show ') ||
      s.startsWith('search ')) {
    final query = s.replaceFirst(
      RegExp(r'^(replace|find|show|search for|search)\s*(the|me)?\s*'),
      '',
    );
    return VoiceAction(
      s.contains('replace') ? 'replace' : 'search',
      s.contains('replace')
          ? 'Choose a replacement for the selected item'
          : 'Search the product catalog',
      {'query': query},
    );
  }
  if (s.contains('retailer') || s.contains('seller')) {
    return const VoiceAction(
      'shop',
      'Open the selected product’s retailer page',
    );
  }
  if (s.contains('how much') || s.contains('price') || s.contains('details')) {
    return const VoiceAction(
      'details',
      'Show the selected product’s recorded details',
    );
  }
  if (s.contains('generate') ||
      s.contains('decorate') ||
      RegExp(r'create .*layout').hasMatch(s)) {
    final style = designStyles
        .where((x) => s.contains(x.toLowerCase()))
        .firstOrNull;
    return VoiceAction(
      'layout',
      'Create ${style == null ? 'a' : 'a $style'} layout',
      {'style': style},
    );
  }
  return null;
}

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:dwellio/domain.dart';
import 'package:dwellio/repository.dart';
import 'package:dwellio/app_store.dart';
import 'package:image/image.dart' as image;

Product offer(
  String id,
  String category,
  double price, {
  String country = 'IN',
  double width = 600,
}) => Product.fromJson({
  'id': id,
  'name': id,
  'category': category,
  'country': country,
  'currency': country == 'IN' ? 'INR' : 'USD',
  'price': price,
  'width': width,
  'depth': 600,
  'height': 800,
  'url': 'https://www.ikea.com/in/en/p/test/',
  'retailer': 'IKEA',
  'checkedAt': '2026-11-21T00:00:00Z',
});

void main() {
  const spec = RoomSpec(name: 'My room', budget: 500, doorMeasured: true);
  test(
    'undo, redo, branching and restore preserve every immutable version',
    () {
      final original = RoomProject.create(spec);
      final one = DesignVersion(label: 'One', spec: spec, items: []);
      final two = DesignVersion(label: 'Two', spec: spec, items: []);
      final edited = original.commit(one).commit(two);
      expect(edited.undo().redo().current.id, two.id);
      final branch = edited.undo().commit(
        DesignVersion(label: 'Branch', spec: spec, items: []),
      );
      expect(branch.canRedo, false);
      expect(branch.versions.map((v) => v.id), contains(two.id));
      expect(branch.restore(two.id).current.id, two.id);
      expect(original.versions.length, 1);
      expect(
        () => one.items.add(SceneItem.product(offer('x', 'chair', 10))),
        throwsUnsupportedError,
      );
      expect(
        RoomProject.fromJson(
          jsonDecode(jsonEncode(branch.toJson())),
        ).current.id,
        branch.current.id,
      );
    },
  );

  test(
    'fit catches rotation, room height, overlap, doorway and unknown dimensions',
    () {
      final chair = SceneItem.product(offer('chair', 'chair', 10));
      final tall = SceneItem.fromJson({
        ...chair.toJson(),
        'id': 'tall',
        'x': 2000,
        'height': 3000,
      });
      final door = chair.copy(x: 0, z: 3000);
      final unknown = SceneItem.fromJson({
        ...chair.toJson(),
        'id': 'unknown',
        'dimensionsVerified': false,
      });
      final report = checkFit(spec, [chair, tall, door, unknown]);
      expect(report.conflicts.any((x) => x.contains('overlaps')), true);
      expect(report.conflicts.any((x) => x.contains('beyond')), true);
      expect(report.conflicts.any((x) => x.contains('door')), true);
      expect(report.unknowns.any((x) => x.contains('unverified')), true);
      final wide = SceneItem.product(
        offer('wide', 'sofa', 10, width: 2000),
      ).copy(x: 3500, rotation: 90);
      expect(checkFit(spec, [wide]).conflicts, isEmpty);
      expect(checkFit(spec, [wide.copy(rotation: 0)]).conflicts, isNotEmpty);
      expect(checkFit(spec.copy(doorMeasured: false), []).basicPass, false);
    },
  );

  test('planner respects budget, country, fixed objects and door geometry', () {
    final catalog = [
      offer('sofa', 'sofa', 250, width: 1600),
      offer('chair', 'chair', 100),
      offer('table', 'table', 100),
      offer('expensive', 'lamp', 900),
      offer('US-only', 'shelf', 1, country: 'US'),
    ];
    final fixed = SceneItem.product(
      catalog[1],
    ).copy(x: 2000, z: 1500, locked: true);
    final plan = planLayout(spec, catalog, existing: [fixed]);
    expect(plan.where((x) => x.id == fixed.id).single.toJson(), fixed.toJson());
    expect(plan.every((x) => x.country == 'IN'), true);
    final total = plan.fold<double>(
      0,
      (sum, x) => sum + catalog.firstWhere((p) => p.id == x.productId).price!,
    );
    expect(total, lessThanOrEqualTo(spec.budget));
    expect(checkFit(spec, plan).conflicts, isEmpty);
  });

  test(
    'cross-device sync keeps divergent branches and rejects rewritten versions',
    () {
      final root = RoomProject.create(spec);
      final a = root.commit(
        DesignVersion(label: 'Device A', spec: spec, items: []),
      );
      final b = root.commit(
        DesignVersion(label: 'Device B', spec: spec, items: []),
      );
      final merged = mergeProjects(a, b);
      expect(merged.versions.length, 3);
      expect(merged.current.id, a.current.id);
      final bad = root.copy(
        versions: [
          DesignVersion(
            id: root.current.id,
            label: 'Tampered',
            spec: spec,
            items: [],
          ),
        ],
      );
      expect(() => mergeProjects(root, bad), throwsFormatException);
    },
  );

  test(
    'voice commands produce reviewable actions and reject unsupported text',
    () {
      expect(
        interpretCommand('set budget to 50k')?.parameters['budget'],
        50000,
      );
      expect(interpretCommand('undo')?.intent, 'undo');
      expect(
        interpretCommand('create a Japandi layout')?.parameters['style'],
        'Japandi',
      );
      expect(
        interpretCommand('find blue sofa')?.parameters['query'],
        'blue sofa',
      );
      expect(interpretCommand('erase everything'), isNull);
    },
  );

  test('malformed geometry and broken history are rejected on import', () {
    expect(
      () => spec.copy(width: double.nan).validate(),
      throwsFormatException,
    );
    final p = RoomProject.create(spec).toJson();
    p['cursor'] = 9;
    expect(() => RoomProject.fromJson(p), throwsFormatException);
    final item = SceneItem.product(offer('chair', 'chair', 10)).toJson();
    item['rotation'] = 45;
    expect(() => SceneItem.fromJson(item), throwsFormatException);
  });

  test(
    'complete prior save is recovered after an interrupted/corrupt write',
    () async {
      final directory = await Directory.systemTemp.createTemp('dwellio-test-');
      addTearDown(() => directory.delete(recursive: true));
      final repo = ProjectRepository(directory: directory);
      final p = RoomProject.create(spec);
      await repo.save({
        'projects': [p.toJson()],
      });
      await repo.save({
        'projects': [
          p
              .commit(DesignVersion(label: 'Second', spec: spec, items: []))
              .toJson(),
        ],
      });
      await File(
        '${directory.path}/projects.json',
      ).writeAsString('{incomplete');
      final restored = await repo.load();
      expect(RoomProject.fromJson(restored['projects'][0]).versions.length, 1);
      expect(() => repo.image('../../private.jpg'), throwsFormatException);
    },
  );

  test(
    'project import copies validated photos and regenerates project/history IDs',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'dwellio-import-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final repo = ProjectRepository(directory: directory);
      final jpeg = image.encodeJpg(image.Image(width: 16, height: 16));
      final original = RoomProject.create(spec.copy(photo: 'photo.jpg'));
      final file = Uint8List.fromList(
        utf8.encode(
          jsonEncode({
            'format': 'dwellio-project',
            'version': 1,
            'project': original.toJson(),
            'images': {'photo.jpg': base64Encode(jpeg)},
          }),
        ),
      );
      final imported = await repo.importProject(file);
      expect(imported.id, isNot(original.id));
      expect(imported.current.id, isNot(original.current.id));
      expect(imported.owner, isNull);
      expect(await repo.image(imported.current.spec.photo!).exists(), true);
      expect(
        () => validatePhoto(Uint8List.fromList([1, 2, 3])),
        throwsFormatException,
      );
    },
  );

  test(
    'store serializes saves and local layout edits remain available offline',
    () async {
      final store = AppStore.memory(products: [offer('chair', 'chair', 50)]);
      addTearDown(store.dispose);
      final p = await store.create(spec);
      await store.generateLayout(p.id);
      await store.commit(p.id, label: 'Budget', spec: spec.copy(budget: 100));
      final saved = await store.repo.load();
      final roundtrip = RoomProject.fromJson(saved['projects'][0]);
      expect(roundtrip.current.spec.budget, 100);
      expect(roundtrip.versions.length, 3);
    },
  );
}

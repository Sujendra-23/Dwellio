import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:dwellio/app_store.dart';
import 'package:dwellio/design_service.dart';
import 'package:dwellio/domain.dart';
import 'package:dwellio/repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => DesignService.restore({}));
  tearDown(() => DesignService.restore({}));
  test(
    'existing local rooms remain accessible without any account after migration',
    () async {
      final repo = MemoryRepository();
      final json = RoomProject.create(
        const RoomSpec(name: 'Saved room'),
      ).toJson();
      json['owner'] = 'legacy-account-id';
      repo.data = {
        'projects': [json],
        'jobs': {
          'legacy-account-id': {'jobId': 'retired-cloud-job'},
        },
      };
      final store = AppStore(repository: repo);
      addTearDown(store.dispose);
      await store.initialize();
      expect(store.loaded, true);
      expect(store.projects.single.current.spec.name, 'Saved room');
      expect(store.projects.single.owner, isNull);
      expect(store.pendingJob, isNull);
      expect(DesignService.enabled, false);
    },
  );
  test(
    'export and import transfer a project without exporting service credentials',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'dwellio-export-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final repo = ProjectRepository(directory: directory);
      final project = RoomProject.create(const RoomSpec(name: 'My local room'));
      await repo.save({
        'projects': [project.toJson()],
        'service': {
          'token': 'private-test-service-code',
          'url': 'https://processor.example',
        },
      });
      final path = await repo.exportProject(
        project,
        exportDirectory: directory,
      );
      final bytes = await File(path).readAsBytes();
      expect(utf8.decode(bytes), isNot(contains('private-test-service-code')));
      expect(utf8.decode(bytes), isNot(contains('processor.example')));
      final imported = await repo.importProject(bytes);
      expect(imported.current.spec.name, 'My local room');
      expect(imported.id, isNot(project.id));
      expect(imported.owner, isNull);
    },
  );
  test(
    'deleting a local room preserves other rooms and removes obsolete metadata backup',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'dwellio-delete-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final store = AppStore(
        repository: ProjectRepository(directory: directory),
      );
      addTearDown(store.dispose);
      final first = await store.create(const RoomSpec(name: 'Remove me'));
      final kept = await store.create(const RoomSpec(name: 'Keep me'));
      await store.deleteLocal(first.id);
      expect(store.projects.single.id, kept.id);
      final saved = await store.repo.load();
      expect((saved['projects'] as List).length, 1);
      expect(
        await File('${directory.path}/projects.backup.json').exists(),
        false,
      );
    },
  );
  test(
    'online AI is optional and provider keys cannot be used as service codes',
    () {
      expect(DesignService.canRender, false);
      expect(
        () => DesignService.configure(
          url: 'http://public.example',
          token: 'a' * 32,
          enabled: true,
        ),
        throwsFormatException,
      );
      expect(
        () => DesignService.configure(
          url: 'https://processor.example',
          token: 'sk-provider-secret-not-for-mobile',
          enabled: true,
        ),
        throwsFormatException,
      );
      DesignService.configure(
        url: 'https://processor.example',
        token: 'a' * 32,
        enabled: true,
      );
      expect(DesignService.canRender, true);
      DesignService.configure(
        url: 'https://processor.example',
        token: 'a' * 32,
        enabled: false,
      );
      expect(DesignService.canRender, false);
    },
  );
  test('saving rooms does not enable or submit online processing', () async {
    final store = AppStore.memory();
    addTearDown(store.dispose);
    final p = await store.create(const RoomSpec(name: 'Offline room'));
    await store.commit(
      p.id,
      label: 'Measured locally',
      spec: p.current.spec.copy(width: 5000),
    );
    expect(DesignService.enabled, false);
    expect(store.pendingJob, isNull);
    expect((await store.repo.load()).containsKey('jobs'), false);
  });
}

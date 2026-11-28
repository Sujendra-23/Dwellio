import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'domain.dart';
import 'repository.dart';
import 'design_service.dart';

class AppStore extends ChangeNotifier {
  final ProjectRepository repo;
  List<Product> catalog = [];
  List<RoomProject> allProjects = [];
  bool loaded = false;
  String? error;
  String theme = 'system', country = 'IN';
  Map<String, dynamic>? pendingJob;
  Future<void> _saveTail = Future.value();
  Timer? _pollTimer;
  bool polling = false;
  String? jobMessage;
  AppStore({ProjectRepository? repository})
    : repo = repository ?? ProjectRepository();
  AppStore.memory({List<Product> products = const []})
    : repo = MemoryRepository() {
    catalog = products;
    loaded = true;
  }
  List<RoomProject> get projects => List.unmodifiable(allProjects);
  List<RoomProject> get activeProjects =>
      projects.where((p) => !p.archived).toList();
  Future<void> initialize() async {
    if (loaded) return;
    try {
      catalog =
          (jsonDecode(await rootBundle.loadString('assets/catalog.json'))
                  as List)
              .map((p) => Product.fromJson(Map<String, dynamic>.from(p)))
              .toList();
      final data = await repo.load();
      allProjects = (data['projects'] as List? ?? []).map((p) {
        final json = Map<String, dynamic>.from(p);
        json['owner'] = null;
        return RoomProject.fromJson(json);
      }).toList();
      theme = data['theme'] ?? 'system';
      country = data['country'] ?? 'IN';
      DesignService.restore(Map<String, dynamic>.from(data['service'] ?? {}));
      pendingJob = data['pendingJob'] == null
          ? null
          : Map<String, dynamic>.from(data['pendingJob']);
      loaded = true;
      error = null;
      if (pendingJob != null && DesignService.canRender) startPolling();
    } catch (e) {
      error =
          'Could not load your projects. ${e is FormatException ? e.message : 'Try again without reinstalling the app.'}';
    }
    notifyListeners();
  }

  RoomProject project(String id) => allProjects.firstWhere((p) => p.id == id);
  Product? product(String? id) => catalog.where((p) => p.id == id).firstOrNull;
  Future<void> save() {
    final data = {
      'projects': allProjects.map((p) => p.toJson()).toList(),
      'theme': theme,
      'country': country,
      'service': DesignService.settings,
      'pendingJob': pendingJob == null
          ? null
          : jsonDecode(jsonEncode(pendingJob)),
    };
    _saveTail = _saveTail.catchError((_) {}).then((_) async {
      try {
        await repo.save(data);
        error = null;
      } catch (_) {
        error =
            'Changes could not be saved. Free some device storage and retry.';
        notifyListeners();
        rethrow;
      }
    });
    return _saveTail;
  }

  Future<void> update(RoomProject p) async {
    final index = allProjects.indexWhere((x) => x.id == p.id);
    if (index < 0) {
      allProjects = [p, ...allProjects];
    } else {
      allProjects = [
        for (final x in allProjects)
          if (x.id == p.id) p else x,
      ];
    }
    notifyListeners();
    await save();
  }

  Future<RoomProject> create(RoomSpec spec) async {
    spec.validate();
    final p = RoomProject.create(spec);
    await update(p);
    return p;
  }

  Future<RoomProject> sample() async {
    final spec = RoomSpec(
      name: 'Sample living room',
      country: country,
      budget: country == 'IN' ? 50000 : 1500,
      doorMeasured: true,
    );
    final p = RoomProject.create(spec).commit(
      DesignVersion(
        label: 'Sample layout',
        spec: spec,
        items: planLayout(spec, catalog),
        notes:
            'Illustrative room dimensions. Replace them with your measurements.',
      ),
    );
    await update(p);
    return p;
  }

  Future<void> commit(
    String id, {
    String label = 'Layout edited',
    RoomSpec? spec,
    List<SceneItem>? items,
    String? notes,
    String? image,
  }) async {
    final p = project(id);
    final v = p.current;
    await update(
      p.commit(
        DesignVersion(
          label: label,
          spec: spec ?? v.spec,
          items: items ?? v.items,
          notes: notes ?? v.notes,
          image: image,
        ),
      ),
    );
  }

  Future<void> generateLayout(String id, {RoomSpec? spec}) async {
    final p = project(id);
    final s = spec ?? p.current.spec;
    final items = planLayout(s, catalog, existing: p.current.items);
    await commit(
      id,
      label: '${s.style} layout',
      spec: s,
      items: items,
      notes: items.isEmpty
          ? 'No catalog items could be placed within this budget and room. Add items or adjust your brief.'
          : 'A measured layout study. Verify clearances and dimensions before purchasing.',
    );
  }

  Future<void> replace(
    String projectId,
    String itemId,
    Product replacement,
  ) async {
    final p = project(projectId);
    if (replacement.country != p.current.spec.country) {
      throw const FormatException('Choose an offer in the project’s market.');
    }
    await commit(
      projectId,
      label: 'Replaced furniture',
      items: p.current.items
          .map((i) => i.id == itemId ? i.replace(replacement) : i)
          .toList(),
    );
  }

  Future<void> switchMarket(String id, String market, String postal) async {
    final p = project(id);
    final current = p.current;
    final spec = current.spec.copy(
      country: market,
      postal: postal,
      budget: market == current.spec.country
          ? current.spec.budget
          : market == 'IN'
          ? 50000
          : 1500,
    );
    final items = current.items.map((i) {
      if (i.locked) return i;
      final candidates = catalog
          .where(
            (p) =>
                p.country == market && p.category == i.category && p.measured,
          )
          .toList();
      return candidates.isEmpty ? i : i.replace(candidates.first);
    }).toList();
    await commit(
      id,
      label: 'Changed shopping market',
      spec: spec,
      items: items,
      notes:
          'Offers were re-evaluated for $market. Check the new budget, product sizes and delivery. Earlier versions are preserved.',
    );
  }

  Future<void> requestRender(String id) async {
    if (pendingJob != null) {
      throw const FormatException('A preview is already in progress.');
    }
    final p = project(id), v = project(id).current;
    if (!DesignService.canRender || v.spec.photo == null) {
      throw const FormatException(
        'Connect the optional AI service and add a room photo first.',
      );
    }
    final proposed = DesignVersion(
      label: 'AI preview',
      spec: v.spec,
      items: v.items,
      notes: v.notes,
    );
    pendingJob = {
      'projectId': p.id,
      'version': proposed.toJson(),
      'baseVersionId': v.id,
    };
    await save();
    notifyListeners();
    startPolling();
  }

  void startPolling() {
    if (!DesignService.canRender) return;
    jobMessage = null;
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 3), (_) => pollJob());
    unawaited(pollJob());
  }

  Future<void> pollJob() async {
    if (polling || pendingJob == null || !DesignService.canRender) return;
    polling = true;
    try {
      final job = Map<String, dynamic>.from(pendingJob!);
      if (job['jobId'] == null) {
        final created = DateTime.parse(job['version']['createdAt']);
        if (DateTime.now().toUtc().difference(created.toUtc()) >
            const Duration(minutes: 30)) {
          pendingJob = null;
          _pollTimer?.cancel();
          await save();
          error =
              'The old preview request expired. Start a new preview when you are ready; your saved room is unchanged.';
          notifyListeners();
          return;
        }
        final submitted = await DesignService.requestPreview(
          project(job['projectId']),
          DesignVersion.fromJson(Map<String, dynamic>.from(job['version'])),
          repo,
        );
        pendingJob = {...job, ...submitted};
        await save();
        notifyListeners();
        return;
      }
      final data = await DesignService.poll(job['jobId']);
      if (data['status'] == 'COMPLETED') {
        final image = await DesignService.downloadPreview(job['jobId'], repo);
        final proposed = DesignVersion.fromJson(
          Map<String, dynamic>.from(job['version']),
        );
        final p = project(job['projectId']);
        final completed = DesignVersion(
          id: proposed.id,
          createdAt: proposed.createdAt,
          label: 'AI preview',
          spec: proposed.spec,
          items: proposed.items,
          image: image,
          notes: data['notes'] ?? proposed.notes,
        );
        pendingJob = null;
        _pollTimer?.cancel();
        await update(
          p.versions.any((v) => v.id == completed.id)
              ? p
              : p.current.id == job['baseVersionId']
              ? p.commit(completed)
              : p.copy(versions: [...p.versions, completed]),
        );
      } else if (data['status'] == 'FAILED') {
        pendingJob = null;
        _pollTimer?.cancel();
        await save();
        error =
            data['error'] ??
            'The AI preview failed. Your saved design is unchanged.';
        notifyListeners();
      }
    } catch (e) {
      jobMessage = e is FormatException
          ? e.message.toString()
          : 'Connection interrupted. Your request is saved on this phone. Resume when connected.';
      _pollTimer?.cancel();
      notifyListeners();
    } finally {
      polling = false;
    }
  }

  Future<void> preferences({String? newTheme, String? newCountry}) async {
    theme = newTheme ?? theme;
    country = newCountry ?? country;
    notifyListeners();
    await save();
  }

  Future<void> configureService({
    required String url,
    required String token,
    required bool enabled,
  }) async {
    if (pendingJob != null &&
        (url.trim().replaceFirst(RegExp(r'/+$'), '') != DesignService.apiUrl ||
            token.trim() != DesignService.token)) {
      throw const FormatException(
        'Finish or forget the saved preview request before changing services.',
      );
    }
    DesignService.configure(url: url, token: token, enabled: enabled);
    if (!enabled) {
      _pollTimer?.cancel();
    } else if (pendingJob != null) {
      startPolling();
    }
    await save();
    notifyListeners();
  }

  Future<void> forgetRequest() async {
    pendingJob = null;
    _pollTimer?.cancel();
    jobMessage = null;
    await save();
    notifyListeners();
  }

  Future<void> deleteLocal(String id) async {
    if (pendingJob?['projectId'] == id) {
      throw const FormatException(
        'Finish or forget this room’s preview request first.',
      );
    }
    allProjects = allProjects.where((p) => p.id != id).toList();
    await save();
    await repo.removeBackup();
    final retained = <String>{};
    for (final p in allProjects) {
      for (final v in p.versions) {
        if (v.spec.photo != null) retained.add(v.spec.photo!);
        if (v.image != null) retained.add(v.image!);
      }
    }
    await repo.initialize();
    final folder = Directory('${repo.directory!.path}/images');
    if (await folder.exists()) {
      await for (final file in folder.list()) {
        if (file is File && !retained.contains(file.uri.pathSegments.last)) {
          await file.delete();
        }
      }
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }
}

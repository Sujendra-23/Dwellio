import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:image/image.dart' as img;
import 'domain.dart';

String validatePhoto(Uint8List bytes) {
  if (bytes.isEmpty || bytes.length > 15 * 1024 * 1024) {
    throw const FormatException('Choose a photo smaller than 15 MB.');
  }
  final decoder = img.findDecoderForData(bytes);
  final info = decoder?.startDecode(bytes);
  if (info == null ||
      info.width <= 0 ||
      info.height <= 0 ||
      info.width * info.height > 20000000) {
    throw const FormatException(
      'Use a JPEG, PNG or WebP room photo up to 20 megapixels.',
    );
  }
  if (bytes[0] == 0xff && bytes[1] == 0xd8) return 'jpg';
  if (bytes[0] == 0x89 && bytes[1] == 0x50) return 'png';
  if (bytes.length > 12 &&
      String.fromCharCodes(bytes.sublist(0, 4)) == 'RIFF') {
    return 'webp';
  }
  throw const FormatException('Use a JPEG, PNG or WebP photo.');
}

class ProjectRepository {
  Directory? directory;
  bool _primaryValid = false;
  ProjectRepository({this.directory});
  Future<void> initialize() async {
    directory ??= Directory(
      '${(await getApplicationSupportDirectory()).path}/dwellio',
    );
    await Directory('${directory!.path}/images').create(recursive: true);
  }

  File image(String id) {
    if (!RegExp(r'^[a-zA-Z0-9_-]+\.(jpg|jpeg|png|webp)$').hasMatch(id)) {
      throw const FormatException('Invalid image reference.');
    }
    return File('${directory!.path}/images/$id');
  }

  Future<Map<String, dynamic>> load() async {
    await initialize();
    final file = File('${directory!.path}/projects.json');
    final backup = File('${directory!.path}/projects.backup.json');
    if (!await file.exists() && !await backup.exists()) return {};
    for (final candidate in [file, backup]) {
      if (!await candidate.exists()) continue;
      try {
        final j =
            jsonDecode(await candidate.readAsString()) as Map<String, dynamic>;
        for (final p in (j['projects'] as List? ?? [])) {
          RoomProject.fromJson(Map<String, dynamic>.from(p));
        }
        _primaryValid = candidate.path == file.path;
        return j;
      } catch (_) {
        /* Try the previous complete save. Never overwrite a damaged file here. */
      }
    }
    throw const FormatException(
      'Saved projects could not be read. Your files are still on this device.',
    );
  }

  Future<void> save(Map<String, dynamic> json) async {
    await initialize();
    final file = File('${directory!.path}/projects.json');
    final temp = File('${directory!.path}/projects.pending.json');
    if (_primaryValid && await file.exists()) {
      await file.copy('${directory!.path}/projects.backup.json');
    }
    await temp.writeAsString(jsonEncode(json), flush: true);
    await temp.rename(file.path);
    _primaryValid = true;
  }

  Future<String> savePhoto(Uint8List bytes) async {
    final extension = await compute(validatePhoto, bytes);
    await initialize();
    final id = '${newId()}.$extension';
    await image(id).writeAsBytes(bytes, flush: true);
    return id;
  }

  Future<String> exportProject(
    RoomProject project, {
    Directory? exportDirectory,
  }) async {
    final ids = <String>{};
    for (final v in project.versions) {
      if (v.spec.photo != null) ids.add(v.spec.photo!);
      if (v.image != null) ids.add(v.image!);
    }
    final photos = <String, String>{};
    var total = 0;
    for (final id in ids) {
      final file = image(id);
      if (await file.exists()) {
        final bytes = await file.readAsBytes();
        total += bytes.length;
        if (total > 24 * 1024 * 1024) {
          throw const FormatException(
            'This project exceeds the single-file export limit. Duplicate the current layout to export a smaller copy.',
          );
        }
        photos[id] = base64Encode(bytes);
      } else {
        throw const FormatException(
          'Some photos are missing from this phone. Import an earlier project backup before exporting.',
        );
      }
    }
    final file = File(
      '${(exportDirectory ?? await getTemporaryDirectory()).path}/${project.id}.dwellio',
    );
    await file.writeAsString(
      jsonEncode({
        'format': 'dwellio-project',
        'version': 1,
        'project': project.toJson(),
        'images': photos,
      }),
      flush: true,
    );
    return file.path;
  }

  Future<void> removeBackup() async {
    await initialize();
    final backup = File('${directory!.path}/projects.backup.json');
    if (await backup.exists()) await backup.delete();
  }

  Future<RoomProject> importProject(Uint8List bytes) async {
    if (bytes.length > 36 * 1024 * 1024) {
      throw const FormatException('The project file is too large.');
    }
    final data = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    if (data['format'] != 'dwellio-project' || data['version'] != 1) {
      throw const FormatException('Choose a Dwellio project export.');
    }
    final parsed = RoomProject.fromJson(
      Map<String, dynamic>.from(data['project']),
    );
    final photos = Map<String, dynamic>.from(data['images'] ?? {});
    final references = <String>{};
    for (final v in parsed.versions) {
      if (v.image != null) references.add(v.image!);
      if (v.spec.photo != null) references.add(v.spec.photo!);
    }
    if (photos.length > 100) {
      throw const FormatException('Too many images in this project.');
    }
    final replacements = <String, String>{};
    var total = 0;
    for (final id in references) {
      final encoded = photos[id];
      if (encoded is! String) continue;
      final photo = base64Decode(encoded);
      total += photo.length;
      if (total > 24 * 1024 * 1024) {
        throw const FormatException('The imported photos are too large.');
      }
      replacements[id] = await savePhoto(photo);
    }
    final json = parsed.toJson();
    json['id'] = newId();
    json['owner'] = null;
    json['archived'] = false;
    final versionIds = <String, String>{
      for (final v in parsed.versions) v.id: newId(),
    };
    for (final v in json['versions'] as List) {
      v['id'] = versionIds[v['id']];
      v['image'] = replacements[v['image']];
      v['spec']['photo'] = replacements[v['spec']['photo']];
    }
    json['path'] = parsed.path.map((id) => versionIds[id]).toList();
    return RoomProject.fromJson(json);
  }
}

class MemoryRepository extends ProjectRepository {
  Map<String, dynamic> data = {};
  @override
  Future<void> initialize() async {
    directory ??= await Directory.systemTemp.createTemp('dwellio-memory-');
    await Directory('${directory!.path}/images').create(recursive: true);
  }

  @override
  Future<Map<String, dynamic>> load() async => data;
  @override
  Future<void> save(Map<String, dynamic> json) async {
    data = jsonDecode(jsonEncode(json));
  }
}

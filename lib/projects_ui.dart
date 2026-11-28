import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'app_store.dart';
import 'domain.dart';
import 'camera_screen.dart';
import 'room_form.dart';
import 'editor.dart';
import 'room_canvas.dart';
import 'ui_common.dart';
import 'design.dart';

class ProjectsPage extends StatefulWidget {
  final AppStore store;
  const ProjectsPage({super.key, required this.store});
  @override
  State<ProjectsPage> createState() => _ProjectsPageState();
}

class _ProjectsPageState extends State<ProjectsPage> {
  bool busy = false;
  int preview = 0;
  @override
  void initState() {
    super.initState();
    widget.store.addListener(changed);
    if (!isIOS) unawaited(recoverPhoto());
  }

  void changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.store.removeListener(changed);
    super.dispose();
  }

  Future<void> recoverPhoto() async {
    try {
      final r = await ImagePicker().retrieveLostData();
      if (r.files?.isNotEmpty == true && mounted) {
        final bytes = await r.files!.first.readAsBytes();
        if (mounted) await create(photo: bytes);
      }
    } catch (_) {}
  }

  Future<void> create({Uint8List? photo}) async {
    final spec = await openPage<RoomSpec>(
      context,
      RoomForm(store: widget.store, photo: photo),
    );
    if (spec == null) return;
    try {
      final p = await widget.store.create(spec);
      if (mounted) {
        await openPage(
          context,
          RoomEditor(store: widget.store, projectId: p.id),
        );
      }
    } catch (e) {
      if (mounted) {
        await inform(context, 'Could not save this room', friendlyError(e));
      }
    }
  }

  Future<void> camera() async {
    final photo = await openPage<Uint8List>(
      context,
      const CameraScreen(captureEnabled: true),
    );
    if (photo != null) await create(photo: photo);
  }

  Future<void> gallery() async {
    try {
      final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 2560,
        maxHeight: 2560,
        imageQuality: 90,
        requestFullMetadata: false,
      );
      if (file != null) await create(photo: await file.readAsBytes());
    } catch (_) {
      if (mounted) {
        await inform(
          context,
          'Photo unavailable',
          'Choose a JPEG, PNG or WebP photo from your library.',
        );
      }
    }
  }

  Future<void> sample() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final p = await widget.store.sample();
      if (mounted) {
        await openPage(
          context,
          RoomEditor(store: widget.store, projectId: p.id),
        );
      }
    } catch (e) {
      if (mounted) {
        await inform(context, 'Could not create a sample', friendlyError(e));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store, colors = Theme.of(context).colorScheme;
    final projects = store.activeProjects;
    return AppPage(
      title: 'Dwellio AI',
      actions: [
        IconButton(
          tooltip: 'New room',
          icon: Icon(isIOS ? CupertinoIcons.add : Icons.add),
          onPressed: () => create(),
        ),
      ],
      child: CustomScrollView(
        slivers: [
          if (store.error != null)
            SliverToBoxAdapter(
              child: MaterialBanner(
                content: Text(store.error!),
                actions: [
                  TextButton(
                    onPressed: () async {
                      try {
                        await store.save();
                      } catch (_) {}
                    },
                    child: const Text('Retry save'),
                  ),
                ],
              ),
            ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const StudioTag(
                    'Saved on this phone',
                    icon: Icons.phone_android_outlined,
                  ),
                  const SizedBox(height: 18),
                  Text(
                    projects.isEmpty ? 'Start with your room' : 'Your rooms',
                    style: Theme.of(context).textTheme.headlineLarge,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    projects.isEmpty
                        ? 'A space to imagine. A plan to make it yours.'
                        : 'Pick up where you left off, or make room for a new idea.',
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 22),
                ],
              ),
            ),
          ),
          if (projects.isEmpty)
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    LayoutBuilder(
                      builder: (context, c) {
                        final spec = RoomSpec(
                          name: 'Sample living room',
                          country: store.country,
                          budget: store.country == 'IN' ? 50000 : 1500,
                          doorMeasured: true,
                        );
                        final items = planLayout(spec, store.catalog);
                        return Container(
                          height: c.maxWidth > 600 ? 320 : 252,
                          clipBehavior: Clip.antiAlias,
                          decoration: BoxDecoration(
                            color: colors.surfaceContainerLow,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Stack(
                            children: [
                              Positioned.fill(
                                child: Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    12,
                                    24,
                                    12,
                                    14,
                                  ),
                                  child: preview == 0
                                      ? Room3D(spec: spec, items: items)
                                      : FloorPlan(spec: spec, items: items),
                                ),
                              ),
                              Positioned(
                                top: 12,
                                left: 12,
                                child: StudioTag(
                                  'Sample living room',
                                  icon: Icons.weekend_outlined,
                                ),
                              ),
                              Positioned(
                                bottom: 12,
                                right: 12,
                                child: Material(
                                  color: colors.surfaceContainerLowest,
                                  borderRadius: BorderRadius.circular(10),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        IconButton(
                                          tooltip: 'Preview in 3D',
                                          isSelected: preview == 0,
                                          selectedIcon: Icon(
                                            Icons.view_in_ar,
                                            color: colors.primary,
                                          ),
                                          icon: const Icon(
                                            Icons.view_in_ar_outlined,
                                          ),
                                          onPressed: () =>
                                              setState(() => preview = 0),
                                        ),
                                        IconButton(
                                          tooltip: 'Preview floor plan',
                                          isSelected: preview == 1,
                                          selectedIcon: Icon(
                                            Icons.grid_view_rounded,
                                            color: colors.primary,
                                          ),
                                          icon: const Icon(
                                            Icons.grid_view_outlined,
                                          ),
                                          onPressed: () =>
                                              setState(() => preview = 1),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 20),
                    ActionButton('Open camera', onPressed: camera),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: gallery,
                      icon: const Icon(Icons.photo_library_outlined),
                      label: const Text('Choose room photo'),
                    ),
                    const SizedBox(height: 8),
                    ActionButton(
                      'Try a sample layout',
                      secondary: true,
                      onPressed: busy ? null : sample,
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Start with a photo or explore the sample. Measurements and furniture stay editable.',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (projects.isNotEmpty)
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              sliver: SliverToBoxAdapter(
                child: LayoutBuilder(
                  builder: (context, c) {
                    final wide = c.maxWidth >= 680;
                    final width = wide ? (c.maxWidth - 16) / 2 : c.maxWidth;
                    return Wrap(
                      spacing: 16,
                      runSpacing: 20,
                      children: [
                        for (final p in projects)
                          SizedBox(width: width, child: roomCard(p)),
                      ],
                    );
                  },
                ),
              ),
            ),
          if (projects.isNotEmpty)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
              sliver: SliverToBoxAdapter(
                child: ActionButton('New room', onPressed: () => create()),
              ),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 32)),
        ],
      ),
    );
  }

  Widget roomCard(RoomProject p) {
    final c = Theme.of(context).colorScheme, v = p.current;
    return Material(
      color: c.surfaceContainerLowest,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () =>
            openPage(context, RoomEditor(store: widget.store, projectId: p.id)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 1.65,
              child: ColoredBox(
                color: c.surfaceContainerLow,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: v.spec.photo != null
                          ? Image.file(
                              widget.store.repo.image(v.image ?? v.spec.photo!),
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => IgnorePointer(
                                child: Room3D(spec: v.spec, items: v.items),
                              ),
                            )
                          : IgnorePointer(
                              child: Room3D(spec: v.spec, items: v.items),
                            ),
                    ),
                    Positioned(
                      left: 12,
                      top: 12,
                      child: StudioTag(v.spec.style),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 8, 16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          v.spec.name,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '${v.spec.type} · ${(v.spec.width / 1000).toStringAsFixed(1)} × ${(v.spec.length / 1000).toStringAsFixed(1)} m',
                          style: TextStyle(color: c.onSurfaceVariant),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          '${p.versions.length} versions  ·  ${v.items.length} items',
                          style: Theme.of(context).textTheme.labelMedium
                              ?.copyWith(color: c.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  PopupMenuButton<String>(
                    tooltip: 'Room actions',
                    onSelected: (action) async {
                      if (action == 'archive') {
                        await widget.store.update(p.copy(archived: true));
                      } else {
                        final label = v.spec.name.length > 115
                            ? v.spec.name.substring(0, 115)
                            : v.spec.name;
                        final spec = v.spec.copy(name: '$label copy');
                        await widget.store.update(
                          RoomProject.create(spec, items: v.items).commit(
                            DesignVersion(
                              label: 'Duplicated layout',
                              spec: spec,
                              items: v.items,
                              image: v.image,
                              notes: v.notes,
                            ),
                          ),
                        );
                      }
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                        value: 'copy',
                        child: Text('Duplicate room'),
                      ),
                      PopupMenuItem(
                        value: 'archive',
                        child: Text('Archive room'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

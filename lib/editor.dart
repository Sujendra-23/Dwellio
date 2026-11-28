import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:share_plus/share_plus.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'app_store.dart';
import 'design_service.dart';
import 'domain.dart';
import 'catalog_ui.dart';
import 'room_canvas.dart';
import 'room_form.dart';
import 'settings_ui.dart';
import 'ui_common.dart';
import 'shopping.dart';

class RoomEditor extends StatefulWidget {
  final AppStore store;
  final String projectId;
  const RoomEditor({super.key, required this.store, required this.projectId});
  @override
  State<RoomEditor> createState() => _RoomEditorState();
}

class _RoomEditorState extends State<RoomEditor> {
  final tts = FlutterTts();
  final detailsScroll = ScrollController();
  String? selected;
  int view = 1;
  bool busy = false, tagging = false;
  double comparison = 1;
  AppStore get store => widget.store;
  RoomProject get project => store.project(widget.projectId);
  @override
  void dispose() {
    detailsScroll.dispose();
    unawaited(tts.stop());
    super.dispose();
  }

  void selectItem(String? id) {
    setState(() => selected = id);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !detailsScroll.hasClients) return;
      if (MediaQuery.disableAnimationsOf(context)) {
        detailsScroll.jumpTo(0);
      } else {
        unawaited(
          detailsScroll.animateTo(
            0,
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
          ),
        );
      }
    });
  }

  Future<void> shopItem(String id) async {
    final item = project.current.items.where((i) => i.id == id).firstOrNull;
    final product = store.product(item?.productId);
    if (product != null) {
      await openLowestPrice(
        context,
        product,
        store.catalog,
        market: project.current.spec.country,
        postal: project.current.spec.postal,
      );
    } else {
      selectItem(id);
    }
  }

  Future<void> action(Future<void> Function() task) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await task();
    } catch (e) {
      if (mounted) {
        await inform(
          context,
          'Could not complete that change',
          friendlyError(e),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> add({String? replace}) async {
    final current = project.current;
    final old = current.items.where((i) => i.id == replace).firstOrNull;
    final chosen = await openPage<Product>(
      context,
      CatalogPage(
        store: store,
        market: current.spec.country,
        category: old?.category,
        selecting: true,
      ),
    );
    if (chosen == null) return;
    if (replace != null) {
      await store.replace(project.id, replace, chosen);
      return;
    }
    var item = SceneItem.product(chosen);
    final positions = <List<double>>[];
    final step = math.max(
      250.0,
      (math.max(current.spec.width, current.spec.length) / 24 / 50).ceil() *
          50.0,
    );
    for (double z = 100; z < current.spec.length; z += step) {
      for (double x = 100; x < current.spec.width; x += step) {
        positions.add([x, z]);
      }
    }
    for (final p in positions) {
      final proposal = item.copy(x: p[0], z: p[1]);
      if (checkFit(current.spec, [
        ...current.items,
        proposal,
      ]).conflicts.isEmpty) {
        item = proposal;
        break;
      }
    }
    await store.commit(
      project.id,
      label: 'Added ${chosen.name}',
      items: [...current.items, item],
    );
    if (mounted) setState(() => selected = item.id);
  }

  Future<void> brief() async {
    final spec = await openPage<RoomSpec>(
      context,
      RoomForm(store: store, initial: project.current.spec),
    );
    if (spec != null) {
      if (spec.country != project.current.spec.country) {
        await store.switchMarket(project.id, spec.country, spec.postal);
      }
      await store.commit(project.id, label: 'Updated room brief', spec: spec);
    }
  }

  Future<void> fit() async {
    final report = checkFit(project.current.spec, project.current.items);
    await inform(
      context,
      report.title,
      [
        ...report.conflicts,
        ...report.unknowns,
        if (report.basicPass)
          'The entered rectangular footprints stay within the room without overlap.',
        'This checks entered geometry, not a purchase guarantee. Verify wall, doorway and walkway dimensions in person.',
      ].join('\n\n'),
    );
  }

  Future<void> render() async {
    if (!DesignService.canRender) {
      await openPage(context, ServiceSettingsPage(store: store));
      if (!DesignService.canRender || !mounted) return;
    }
    if (!await confirm(
      context,
      'Create an online AI preview?',
      'Only this room photo and design brief are sent for processing. Temporary service data expires within 30 minutes. Your saved room and history stay on this phone.',
      action: 'Create preview',
    )) {
      return;
    }
    await store.requestRender(project.id);
  }

  Future<void> execute(VoiceAction command) async {
    switch (command.intent) {
      case 'undo':
        await store.update(project.undo());
      case 'redo':
        await store.update(project.redo());
      case 'fit':
        await fit();
      case 'budget':
        await store.commit(
          project.id,
          label: 'Updated budget',
          spec: project.current.spec.copy(budget: command.parameters['budget']),
        );
      case 'layout':
        await store.generateLayout(
          project.id,
          spec: project.current.spec.copy(style: command.parameters['style']),
        );
      case 'search':
        await openPage(
          context,
          CatalogPage(
            store: store,
            market: project.current.spec.country,
            initialQuery: command.parameters['query'] ?? '',
          ),
        );
      case 'replace':
        if (selected == null) {
          await inform(
            context,
            'Select an item',
            'Tap furniture in the plan or the item list before replacing it.',
          );
        } else {
          await add(replace: selected);
        }
      case 'shop':
        if (selected != null) await shopItem(selected!);
        break;
      case 'details':
        final item = project.current.items
            .where((i) => i.id == selected)
            .firstOrNull;
        final product = store.product(item?.productId);
        if (product == null) {
          await inform(
            context,
            'Select a catalog item',
            'Choose a furniture item before opening its product page.',
          );
        } else {
          await openPage(
            context,
            ProductPage(product: product, catalog: store.catalog),
          );
        }
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: store,
    builder: (context, _) {
      final p = store.allProjects
          .where((p) => p.id == widget.projectId)
          .firstOrNull;
      if (p == null) {
        return const AppPage(
          title: 'Room removed',
          child: Center(child: Text('This room is no longer on this device.')),
        );
      }
      final v = p.current, s = v.spec;
      final report = checkFit(s, v.items);
      final item = v.items.where((i) => i.id == selected).firstOrNull;
      final total = v.items.fold<double>(
        0,
        (sum, i) =>
            sum +
            (store.product(i.productId)?.country == s.country
                ? store.product(i.productId)?.price ?? 0
                : 0),
      );
      return AppPage(
        title: s.name,
        actions: [
          IconButton(
            tooltip: 'Version history',
            icon: const Icon(Icons.history),
            onPressed: () =>
                openPage(context, HistoryPage(store: store, projectId: p.id)),
          ),
          IconButton(
            tooltip: 'Voice or text command',
            icon: const Icon(Icons.mic_none),
            onPressed: () async {
              final cmd = await openPage<VoiceAction>(
                context,
                const VoiceCommandPage(),
              );
              if (cmd != null) await action(() => execute(cmd));
            },
          ),
        ],
        child: Column(
          children: [
            if (store.pendingJob?['projectId'] == p.id)
              const LinearProgressIndicator(
                semanticsLabel: 'AI preview in progress',
              ),
            if (store.error != null || store.jobMessage != null)
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  store.jobMessage ?? store.error!,
                  semanticsLabel: store.jobMessage ?? store.error!,
                ),
              ),
            if (store.pendingJob?['projectId'] == p.id &&
                store.jobMessage != null)
              TextButton(
                onPressed: store.startPolling,
                child: const Text('Resume saved preview request'),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${s.style} · ${s.country}\n${money(total, s.country)} of ${money(s.budget, s.country)} budget',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Undo',
                    onPressed: !busy && p.canUndo
                        ? () => action(() => store.update(p.undo()))
                        : null,
                    icon: const Icon(Icons.undo),
                  ),
                  IconButton(
                    tooltip: 'Redo',
                    onPressed: !busy && p.canRedo
                        ? () => action(() => store.update(p.redo()))
                        : null,
                    icon: const Icon(Icons.redo),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: SizedBox(
                width: double.infinity,
                child: ViewModeControl(
                  value: view,
                  onChanged: (value) => setState(() => view = value),
                ),
              ),
            ),
            Expanded(
              flex: 5,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: ColoredBox(
                    color: Theme.of(context).colorScheme.surfaceContainerLow,
                    child: view == 0
                        ? photo(v)
                        : view == 1
                        ? FloorPlan(
                            spec: s,
                            items: v.items,
                            selected: selected,
                            onSelect: selectItem,
                            onActivate: (id) => action(() => shopItem(id)),
                            onMove: busy
                                ? null
                                : (items) => action(
                                    () => store.commit(
                                      p.id,
                                      label: 'Moved furniture',
                                      items: items,
                                    ),
                                  ),
                          )
                        : Room3D(
                            spec: s,
                            items: v.items,
                            selected: selected,
                            onActivate: (id) {
                              selectItem(id);
                              unawaited(action(() => shopItem(id)));
                            },
                          ),
                  ),
                ),
              ),
            ),
            if (view == 0 && v.image != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    const Text('Original'),
                    Expanded(
                      child: Slider(
                        value: comparison,
                        onChanged: (x) => setState(() => comparison = x),
                      ),
                    ),
                    const Text('AI preview'),
                  ],
                ),
              ),
            if (view == 2)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  'Drag to explore · Pinch to zoom · Approximate furniture shapes',
                  textAlign: TextAlign.center,
                ),
              ),
            Expanded(
              flex: 4,
              child: ListView(
                controller: detailsScroll,
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                children: [
                  Material(
                    color: report.conflicts.isNotEmpty
                        ? Theme.of(context).colorScheme.errorContainer
                        : Theme.of(context).colorScheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(14),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => action(fit),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
                        child: Row(
                          children: [
                            Icon(
                              report.conflicts.isNotEmpty
                                  ? Icons.warning_amber_rounded
                                  : Icons.straighten,
                              color: report.conflicts.isNotEmpty
                                  ? Theme.of(
                                      context,
                                    ).colorScheme.onErrorContainer
                                  : Theme.of(context).colorScheme.primary,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    report.title,
                                    style: Theme.of(
                                      context,
                                    ).textTheme.titleSmall,
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    'View measurements and clearances',
                                    style: Theme.of(
                                      context,
                                    ).textTheme.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: 'Read fit report',
                              onPressed: () => action(() async {
                                await tts.setLanguage(
                                  s.country == 'IN' ? 'en-IN' : 'en-US',
                                );
                                await tts.speak(
                                  '${report.title}. ${[...report.conflicts, ...report.unknowns].join('. ')}. Verify measurements before purchasing.',
                                );
                              }),
                              icon: const Icon(Icons.volume_up_outlined),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (total > s.budget)
                    Text(
                      'Recorded prices exceed this budget by ${money(total - s.budget, s.country)}.',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  if (v.items.any(
                    (i) =>
                        store.product(i.productId)?.country != s.country ||
                        store.product(i.productId)?.price == null,
                  ))
                    const Text(
                      'Some items have unverified prices in this market. The recorded subtotal excludes them.',
                    ),
                  if (item != null) selectedItem(item, v),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      ActionButton(
                        v.items.isEmpty ? 'Create layout' : 'Replan layout',
                        onPressed: busy
                            ? null
                            : () => action(() => store.generateLayout(p.id)),
                      ),
                      ActionButton(
                        'Add item',
                        secondary: true,
                        onPressed: busy ? null : () => action(() => add()),
                      ),
                      ActionButton(
                        'Existing furniture',
                        secondary: true,
                        onPressed: busy
                            ? null
                            : () => action(() async {
                                final item = await openPage<SceneItem>(
                                  context,
                                  ExistingItemPage(country: s.country),
                                );
                                if (item != null) {
                                  await store.commit(
                                    p.id,
                                    label: 'Added existing furniture',
                                    items: [...project.current.items, item],
                                  );
                                }
                              }),
                      ),
                      ActionButton(
                        'Room brief',
                        secondary: true,
                        onPressed: busy ? null : () => action(brief),
                      ),
                      ActionButton(
                        'AI photo preview',
                        secondary: true,
                        onPressed: busy || store.pendingJob != null
                            ? null
                            : () => action(render),
                      ),
                    ],
                  ),
                  if (v.image == null)
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: Text(
                        'Move and refine your layout. Online AI previews are optional; your saved project stays on this phone.',
                      ),
                    )
                  else
                    const Text(
                      'AI imagery is approximate. Catalog links identify planned products; their appearance and real-world fit need verification.',
                    ),
                  if (v.notes.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(v.notes),
                    ),
                  const SectionTitle('Furniture'),
                  if (v.items.isEmpty)
                    const Text(
                      'Create a layout or add catalog items. Every change is saved as a new version.',
                    ),
                  for (var n = 0; n < v.items.length; n++)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      selected: selected == v.items[n].id,
                      leading: CircleAvatar(
                        backgroundColor: itemColor(v.items[n]),
                        foregroundColor: Colors.white,
                        child: Text('${n + 1}'),
                      ),
                      title: Text(v.items[n].name),
                      subtitle: Text(
                        '${(v.items[n].width / 10).round()} × ${(v.items[n].depth / 10).round()} cm${v.items[n].locked ? ' · fixed' : ''}${v.items[n].dimensionsVerified ? '' : ' · unverified'}',
                      ),
                      onTap: () => action(() => shopItem(v.items[n].id)),
                      trailing: IconButton(
                        tooltip: 'Edit ${v.items[n].name}',
                        icon: const Icon(Icons.edit_outlined),
                        onPressed: () => selectItem(v.items[n].id),
                      ),
                    ),
                  Wrap(
                    spacing: 12,
                    children: [
                      ActionButton(
                        'Export project',
                        secondary: true,
                        onPressed: busy
                            ? null
                            : () => action(() async {
                                final path = await store.repo.exportProject(p);
                                await SharePlus.instance.share(
                                  ShareParams(
                                    files: [XFile(path)],
                                    text: 'Dwellio room project',
                                    sharePositionOrigin: Rect.fromLTWH(
                                      16,
                                      100,
                                      48,
                                      48,
                                    ),
                                  ),
                                );
                              }),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    },
  );

  Widget selectedItem(SceneItem i, DesignVersion v) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(i.name, style: Theme.of(context).textTheme.titleMedium),
      Wrap(
        spacing: 4,
        children: [
          TextButton(
            onPressed: busy || i.locked
                ? null
                : () => action(() => add(replace: i.id)),
            child: const Text('Replace'),
          ),
          TextButton(
            onPressed: busy || i.locked
                ? null
                : () => action(
                    () => store.commit(
                      project.id,
                      label: 'Rotated furniture',
                      items: v.items
                          .map(
                            (x) => x.id == i.id
                                ? x.copy(rotation: (x.rotation + 90) % 360)
                                : x,
                          )
                          .toList(),
                    ),
                  ),
            child: const Text('Rotate'),
          ),
          TextButton(
            onPressed: busy
                ? null
                : () => action(
                    () => store.commit(
                      project.id,
                      label: i.locked
                          ? 'Unlocked furniture'
                          : 'Kept existing furniture',
                      items: v.items
                          .map(
                            (x) => x.id == i.id ? x.copy(locked: !x.locked) : x,
                          )
                          .toList(),
                    ),
                  ),
            child: Text(i.locked ? 'Unlock' : 'Keep fixed'),
          ),
          TextButton(
            onPressed: busy
                ? null
                : () async {
                    final changed = await openPage<SceneItem>(
                      context,
                      ItemPositionPage(item: i),
                    );
                    if (changed != null) {
                      await action(
                        () => store.commit(
                          project.id,
                          label: 'Updated furniture position',
                          items: v.items
                              .map((x) => x.id == i.id ? changed : x)
                              .toList(),
                        ),
                      );
                    }
                  },
            child: const Text('Position / size'),
          ),
          TextButton(
            onPressed: busy
                ? null
                : () => action(() async {
                    if (await confirm(
                      context,
                      'Remove this item?',
                      'Earlier versions will keep it.',
                      action: 'Remove',
                    )) {
                      await store.commit(
                        project.id,
                        label: 'Removed furniture',
                        items: v.items.where((x) => x.id != i.id).toList(),
                      );
                    }
                  }),
            child: const Text('Remove'),
          ),
          if (store.product(i.productId) != null)
            TextButton(
              onPressed: () => action(() => shopItem(i.id)),
              child: const Text('Lowest price'),
            ),
          if (store.product(i.productId) != null)
            TextButton(
              onPressed: () => openPage(
                context,
                ProductPage(
                  product: store.product(i.productId)!,
                  catalog: store.catalog,
                ),
              ),
              child: const Text('Product details'),
            ),
          TextButton(
            onPressed: () {
              setState(() {
                view = 0;
                tagging = !tagging;
              });
            },
            child: Text(tagging ? 'Cancel tag' : 'Place photo tag'),
          ),
        ],
      ),
    ],
  );
  Widget photo(DesignVersion v) {
    final id = v.spec.photo;
    if (id == null) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Add a room photo in Room brief. The measured plan and 3D layout work without one.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, c) => GestureDetector(
        onTapDown: !tagging || selected == null
            ? null
            : (d) {
                final items = v.items
                    .map(
                      (i) => i.id == selected
                          ? i.copy(
                              hotspotX: (d.localPosition.dx / c.maxWidth).clamp(
                                0,
                                1,
                              ),
                              hotspotY: (d.localPosition.dy / c.maxHeight)
                                  .clamp(0, 1),
                              tagged: true,
                            )
                          : i,
                    )
                    .toList();
                setState(() => tagging = false);
                unawaited(
                  action(
                    () => store.commit(
                      project.id,
                      label: 'Placed product tag',
                      items: items,
                    ),
                  ),
                );
              },
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image.file(
              store.repo.image(id),
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => const Center(
                child: Text(
                  'This photo is missing from the phone. Import a project backup to restore it.',
                ),
              ),
            ),
            if (v.image != null)
              Opacity(
                opacity: comparison,
                child: Image.file(
                  store.repo.image(v.image!),
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => const Center(
                    child: Text('Preview image is not available.'),
                  ),
                ),
              ),
            for (var n = 0; n < v.items.length; n++)
              if (v.items[n].tagged)
                Positioned(
                  left: (v.items[n].hotspotX * c.maxWidth - 24).clamp(
                    0,
                    c.maxWidth - 48,
                  ),
                  top: (v.items[n].hotspotY * c.maxHeight - 24).clamp(
                    0,
                    c.maxHeight - 48,
                  ),
                  child: SizedBox(
                    width: 48,
                    height: 48,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        padding: EdgeInsets.zero,
                        shape: const CircleBorder(),
                      ),
                      onPressed: () => action(() => shopItem(v.items[n].id)),
                      child: Text('${n + 1}'),
                    ),
                  ),
                ),
            if (tagging)
              const Align(
                alignment: Alignment.topCenter,
                child: Material(
                  child: Padding(
                    padding: EdgeInsets.all(8),
                    child: Text(
                      'Tap the proposed position for the selected product.',
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class ExistingItemPage extends StatefulWidget {
  final String country;
  const ExistingItemPage({super.key, required this.country});
  @override
  State<ExistingItemPage> createState() => _ExistingItemPageState();
}

class _ExistingItemPageState extends State<ExistingItemPage> {
  final form = GlobalKey<FormState>();
  final name = TextEditingController();
  final dimensions = [
    TextEditingController(),
    TextEditingController(),
    TextEditingController(),
  ];
  String category = 'Existing furniture';
  @override
  void dispose() {
    name.dispose();
    for (final c in dimensions) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppPage(
    title: 'Existing furniture',
    child: Form(
      key: form,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text(
            'Add furniture you already own, or an obstacle to keep clear. Enter tape-measured sizes. It will stay fixed when you replan.',
          ),
          InputField(
            'Name',
            name,
            validator: (s) => s == null || s.trim().isEmpty || s.length > 120
                ? 'Enter a name up to 120 characters'
                : null,
          ),
          ChoiceField(
            'Type',
            value: category,
            choices: const ['Existing furniture', 'Obstacle'],
            onChanged: (v) => setState(() => category = v),
          ),
          for (var n = 0; n < 3; n++)
            InputField(
              ['Width (cm)', 'Depth (cm)', 'Height (cm)'][n],
              dimensions[n],
              keyboard: const TextInputType.numberWithOptions(decimal: true),
              validator: (s) {
                final value = double.tryParse(s ?? '');
                return value == null ||
                        !value.isFinite ||
                        value <= 0 ||
                        value > 10000
                    ? 'Enter a positive size up to 10000 cm'
                    : null;
              },
            ),
          const SizedBox(height: 20),
          ActionButton(
            'Add measured item',
            onPressed: () async {
              if (!form.currentState!.validate()) return;
              final item = SceneItem(
                id: newId(),
                name: name.text.trim(),
                category: category == 'Obstacle' ? 'obstacle' : 'existing',
                country: widget.country,
                width: double.parse(dimensions[0].text) * 10,
                depth: double.parse(dimensions[1].text) * 10,
                height: double.parse(dimensions[2].text) * 10,
                locked: true,
              );
              final positioned = await openPage<SceneItem>(
                context,
                ItemPositionPage(item: item),
              );
              if (positioned != null && context.mounted) {
                Navigator.pop(context, positioned);
              }
            },
          ),
        ],
      ),
    ),
  );
}

class ItemPositionPage extends StatefulWidget {
  final SceneItem item;
  const ItemPositionPage({super.key, required this.item});
  @override
  State<ItemPositionPage> createState() => _ItemPositionPageState();
}

class _ItemPositionPageState extends State<ItemPositionPage> {
  final form = GlobalKey<FormState>();
  late List<TextEditingController> fields;
  @override
  void initState() {
    super.initState();
    final i = widget.item;
    fields = [i.x, i.z, i.width, i.depth, i.height]
        .map((n) => TextEditingController(text: (n / 10).toStringAsFixed(1)))
        .toList();
  }

  @override
  void dispose() {
    for (final c in fields) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppPage(
    title: 'Position and size',
    child: Form(
      key: form,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(widget.item.name, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          const Text(
            'Distances are centimetres from the top-left corner of the plan. Enter independently checked furniture dimensions.',
          ),
          for (var n = 0; n < fields.length; n++)
            InputField(
              [
                'X position (cm)',
                'Z position (cm)',
                'Width (cm)',
                'Depth (cm)',
                'Height (cm)',
              ][n],
              fields[n],
              keyboard: const TextInputType.numberWithOptions(
                decimal: true,
                signed: true,
              ),
              validator: (s) {
                final v = double.tryParse(s ?? '');
                return v == null || !v.isFinite || (n > 1 && v <= 0)
                    ? 'Enter a valid measurement'
                    : null;
              },
            ),
          const SizedBox(height: 20),
          ActionButton(
            'Save measurements',
            onPressed: () {
              if (!form.currentState!.validate()) return;
              final j = widget.item.toJson();
              for (var n = 0; n < fields.length; n++) {
                j[['x', 'z', 'width', 'depth', 'height'][n]] =
                    double.parse(fields[n].text) * 10;
              }
              j['dimensionsVerified'] = true;
              try {
                Navigator.pop(context, SceneItem.fromJson(j));
              } catch (e) {
                inform(context, 'Check measurements', friendlyError(e));
              }
            },
          ),
        ],
      ),
    ),
  );
}

class HistoryPage extends StatelessWidget {
  final AppStore store;
  final String projectId;
  const HistoryPage({super.key, required this.store, required this.projectId});
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: store,
    builder: (context, _) {
      final p = store.allProjects.where((p) => p.id == projectId).firstOrNull;
      if (p == null) {
        return const AppPage(
          title: 'History removed',
          child: Center(child: Text('This room is no longer on this device.')),
        );
      }
      return AppPage(
        title: 'Design history',
        child: ListView(
          children: [
            const Padding(
              padding: EdgeInsets.all(20),
              child: Text(
                'Revisit a saved look. Your original room and later edits remain available.',
              ),
            ),
            for (final v in p.versions.reversed)
              ListTile(
                leading: Icon(
                  v.id == p.current.id ? Icons.check_circle : Icons.history,
                ),
                title: Text(v.label),
                subtitle: Text(
                  '${v.spec.country} · ${v.spec.style} · ${v.createdAt.substring(0, 16).replaceFirst('T', ' ')} UTC',
                ),
                trailing: Text(v.image == null ? 'Layout' : 'AI image'),
                onTap: () async {
                  await store.update(p.restore(v.id));
                  if (context.mounted) Navigator.pop(context);
                },
              ),
          ],
        ),
      );
    },
  );
}

class VoiceCommandPage extends StatefulWidget {
  const VoiceCommandPage({super.key});
  @override
  State<VoiceCommandPage> createState() => _VoiceCommandPageState();
}

class _VoiceCommandPageState extends State<VoiceCommandPage> {
  final speech = SpeechToText(), text = TextEditingController();
  bool listening = false;
  String? error;
  String locale = '';
  List<LocaleName> locales = [];
  @override
  void dispose() {
    unawaited(speech.cancel());
    text.dispose();
    super.dispose();
  }

  Future<void> toggle() async {
    if (listening) {
      await speech.stop();
      if (mounted) setState(() => listening = false);
      return;
    }
    try {
      final available = await speech.initialize(
        onStatus: (s) {
          if (mounted) setState(() => listening = s == 'listening');
        },
        onError: (e) {
          if (mounted) {
            setState(() {
              error =
                  'Speech recognition is unavailable. You can type the same command.';
              listening = false;
            });
          }
        },
      );
      if (!available) {
        if (mounted) {
          setState(
            () => error =
                'Microphone or speech access is unavailable. Type a command instead.',
          );
        }
        return;
      }
      locales = await speech.locales();
      locale = locale.isEmpty
          ? (await speech.systemLocale())?.localeId ?? 'en_US'
          : locale;
      if (mounted) {
        setState(() {
          listening = true;
          error = null;
        });
      }
      await speech.listen(
        listenOptions: SpeechListenOptions(localeId: locale),
        onResult: (r) {
          if (mounted) setState(() => text.text = r.recognizedWords);
        },
      );
    } catch (_) {
      if (mounted) {
        setState(
          () => error = 'Speech could not start. Type a command instead.',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final command = interpretCommand(text.text);
    return AppPage(
      title: 'Voice and text commands',
      child: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const Text(
            'Press to speak, review the transcript, then choose Run command. Your device’s speech service may process audio online. Dwellio does not save the recording.',
          ),
          const SizedBox(height: 20),
          ActionButton(
            listening ? 'Stop listening' : 'Start listening',
            onPressed: toggle,
          ),
          if (locales.isNotEmpty)
            ChoiceField(
              'Recognition language',
              value: locale,
              choices: locales.map((l) => l.localeId).toList(),
              onChanged: (v) => setState(() => locale = v),
            ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(error!),
            ),
          TextField(
            controller: text,
            minLines: 2,
            maxLines: 5,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Recognized or typed command',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            command?.summary ??
                'Try “undo”, “redo”, “set budget to 50000”, “create a Japandi layout”, “show sofas”, “replace the sofa” or “check fit”.',
          ),
          const SizedBox(height: 20),
          ActionButton(
            'Run command',
            onPressed: command == null
                ? null
                : () async {
                    await speech.stop();
                    if (context.mounted) Navigator.pop(context, command);
                  },
          ),
        ],
      ),
    );
  }
}

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'app_store.dart';
import 'design_service.dart';
import 'camera_screen.dart';
import 'ui_common.dart';

class SettingsPage extends StatelessWidget {
  final AppStore store;
  const SettingsPage({super.key, required this.store});
  @override
  Widget build(BuildContext context) => AppPage(
    title: 'Settings',
    child: ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.primaryContainer,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.phone_android_outlined,
                color: Theme.of(context).colorScheme.onPrimaryContainer,
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Your space. Your phone.',
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        color: Theme.of(context).colorScheme.onPrimaryContainer,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Room photos, layouts and design history are saved here. No account or cloud sync.',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onPrimaryContainer,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SectionTitle('Make it yours'),
        ChoiceField(
          'Shopping country',
          value: store.country == 'IN' ? 'India' : 'United States',
          choices: const ['India', 'United States'],
          onChanged: (v) =>
              store.preferences(newCountry: v == 'India' ? 'IN' : 'US'),
        ),
        ChoiceField(
          'Appearance',
          value: store.theme,
          choices: const ['system', 'light', 'dark'],
          onChanged: (v) => store.preferences(newTheme: v),
        ),
        const SectionTitle('Your projects'),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.file_open_outlined),
          title: const Text('Import a project'),
          subtitle: const Text(
            'Bring back photos, furniture and every saved version.',
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () async {
            try {
              final file = await openFile(
                acceptedTypeGroups: [
                  const XTypeGroup(
                    label: 'Dwellio project',
                    extensions: ['dwellio'],
                    uniformTypeIdentifiers: ['public.data'],
                  ),
                ],
              );
              if (file != null) {
                final project = await store.repo.importProject(
                  await file.readAsBytes(),
                );
                await store.update(project);
                if (context.mounted) {
                  await inform(
                    context,
                    'Project imported',
                    'You’ll find it in Your rooms.',
                  );
                }
              }
            } catch (e) {
              if (context.mounted) {
                await inform(
                  context,
                  'Could not import project',
                  friendlyError(e),
                );
              }
            }
          },
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.inventory_2_outlined),
          title: const Text('Archived rooms'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => openPage(context, ArchivePage(store: store)),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 12),
          child: Text(
            'Use Export project inside a room to keep your own backup or move it to another phone. Automatic device cloud backup is disabled for Dwellio.',
          ),
        ),
        const SectionTitle('Optional online tools'),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.auto_awesome_outlined),
          title: const Text('AI preview service'),
          subtitle: Text(
            DesignService.canRender
                ? 'Connected · previews start only when you ask'
                : 'Off · local layouts work without it',
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => openPage(context, ServiceSettingsPage(store: store)),
        ),
        const Text(
          'Only a requested AI preview sends the selected photo and brief for processing. Shopping links open a seller when tapped.',
        ),
        const SectionTitle('Device tools'),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.camera_alt_outlined),
          title: const Text('Camera test'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => openPage(context, const CameraScreen()),
        ),
        const ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(Icons.info_outline),
          title: Text('Dwellio 0.3'),
          subtitle: Text(
            'Measure, arrange, explore. Verify dimensions and seller details before buying.',
          ),
        ),
      ],
    ),
  );
}

class ServiceSettingsPage extends StatefulWidget {
  final AppStore store;
  const ServiceSettingsPage({super.key, required this.store});
  @override
  State<ServiceSettingsPage> createState() => _ServiceSettingsPageState();
}

class _ServiceSettingsPageState extends State<ServiceSettingsPage> {
  late final url = TextEditingController(text: DesignService.apiUrl),
      token = TextEditingController(text: DesignService.token);
  bool enabled = DesignService.enabled, busy = false;
  String? message;
  @override
  void initState() {
    super.initState();
    url.addListener(changed);
  }

  void changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    url.dispose();
    token.dispose();
    super.dispose();
  }

  Future<void> save({bool check = false}) async {
    setState(() => busy = true);
    try {
      await widget.store.configureService(
        url: url.text,
        token: token.text,
        enabled: enabled,
      );
      message = check
          ? await DesignService.checkConnection()
          : 'Saved on this phone.';
    } catch (e) {
      message = friendlyError(e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AppPage(
    title: 'AI preview service',
    child: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Icon(
          Icons.auto_awesome_outlined,
          size: 44,
          color: Theme.of(context).colorScheme.primary,
        ),
        const SizedBox(height: 20),
        Text(
          'A fresh view of your room',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 12),
        const Text(
          'Optional AI processing creates a visual preview from your photo. All projects, source photos, results and history are saved locally. No account or remote project library is used.',
        ),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          title: const Text('Enable online AI previews'),
          value: enabled,
          onChanged: busy ? null : (v) => setState(() => enabled = v),
        ),
        InputField('Service URL', url, keyboard: TextInputType.url),
        InputField('Access code', token, secret: true),
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 12),
          child: Text(
            'Use your design service’s access code, not your OpenAI API key. The service holds processing data temporarily for up to 30 minutes. The AI provider’s retention policy also applies.',
          ),
        ),
        ActionButton('Save service settings', onPressed: busy ? null : save),
        ActionButton(
          'Check connection',
          secondary: true,
          onPressed: busy || url.text.trim().isEmpty
              ? null
              : () => save(check: true),
        ),
        if (message != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Text(message!),
          ),
        if (widget.store.pendingJob != null) ...[
          const SectionTitle('Saved preview request'),
          ActionButton(
            'Resume request',
            secondary: true,
            onPressed: () {
              widget.store.startPolling();
              Navigator.pop(context);
            },
          ),
          ActionButton(
            'Forget request',
            secondary: true,
            onPressed: () async {
              if (await confirm(
                context,
                'Forget this request?',
                'This stops tracking it on this phone. A request already processing may still finish and incur an AI charge.',
                action: 'Forget request',
              )) {
                await widget.store.forgetRequest();
                if (mounted) setState(() {});
              }
            },
          ),
        ],
      ],
    ),
  );
}

class ArchivePage extends StatelessWidget {
  final AppStore store;
  const ArchivePage({super.key, required this.store});
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: store,
    builder: (context, _) {
      final projects = store.projects.where((p) => p.archived).toList();
      return AppPage(
        title: 'Archived rooms',
        child: projects.isEmpty
            ? const Center(child: Text('No archived rooms.'))
            : ListView(
                children: [
                  for (final p in projects)
                    ListTile(
                      title: Text(p.current.spec.name),
                      subtitle: Text('${p.versions.length} saved versions'),
                      trailing: Wrap(
                        children: [
                          TextButton(
                            onPressed: () =>
                                store.update(p.copy(archived: false)),
                            child: const Text('Restore'),
                          ),
                          IconButton(
                            tooltip: 'Delete permanently',
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () async {
                              if (await confirm(
                                context,
                                'Delete this room permanently?',
                                'Its photos and saved versions will be removed from this phone. Export a backup first if you want to keep a copy.',
                                action: 'Delete room',
                                destructive: true,
                              )) {
                                try {
                                  await store.deleteLocal(p.id);
                                } catch (e) {
                                  if (context.mounted) {
                                    await inform(
                                      context,
                                      'Could not delete room',
                                      friendlyError(e),
                                    );
                                  }
                                }
                              }
                            },
                          ),
                        ],
                      ),
                    ),
                ],
              ),
      );
    },
  );
}

import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'app_store.dart';
import 'camera_screen.dart';
import 'catalog_ui.dart';
import 'projects_ui.dart';
import 'settings_ui.dart';
import 'design.dart';

class DwellioApp extends StatefulWidget {
  final AppStore? store;
  const DwellioApp({super.key, this.store});
  @override
  State<DwellioApp> createState() => _DwellioAppState();
}

class _DwellioAppState extends State<DwellioApp> with WidgetsBindingObserver {
  late AppStore store;
  static const cameraTest =
      kDebugMode && bool.fromEnvironment('DWELLIO_OPEN_CAMERA');
  @override
  void initState() {
    super.initState();
    store = widget.store ?? AppStore();
    WidgetsBinding.instance.addObserver(this);
    store.addListener(changed);
    if (!cameraTest) {
      unawaited(store.initialize());
    }
  }

  void changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    store.removeListener(changed);
    if (widget.store == null) store.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && store.pendingJob != null) {
      store.startPolling();
    }
  }

  @override
  Widget build(BuildContext context) {
    final home = cameraTest
        ? const CameraScreen()
        : !store.loaded
        ? _Loading(store: store)
        : MainShell(store: store);
    final brightness = store.theme == 'system'
        ? null
        : store.theme == 'dark'
        ? Brightness.dark
        : Brightness.light;
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      return CupertinoApp(
        title: 'Dwellio AI',
        debugShowCheckedModeBanner: false,
        theme: CupertinoThemeData(
          brightness: brightness,
          primaryColor: const CupertinoDynamicColor.withBrightness(
            color: Color(0xff685585),
            darkColor: Color(0xffd5bde8),
          ),
          scaffoldBackgroundColor: const CupertinoDynamicColor.withBrightness(
            color: Color(0xfffaf8f5),
            darkColor: Color(0xff171519),
          ),
        ),
        localizationsDelegates: const [DefaultMaterialLocalizations.delegate],
        builder: (context, child) => Theme(
          data: dwellioTheme(
            CupertinoTheme.brightnessOf(context),
          ).copyWith(platform: TargetPlatform.iOS),
          child: Material(type: MaterialType.transparency, child: child!),
        ),
        home: home,
      );
    }
    return MaterialApp(
      title: 'Dwellio AI',
      debugShowCheckedModeBanner: false,
      theme: dwellioTheme(Brightness.light),
      darkTheme: dwellioTheme(Brightness.dark),
      themeMode: store.theme == 'system'
          ? ThemeMode.system
          : store.theme == 'dark'
          ? ThemeMode.dark
          : ThemeMode.light,
      home: home,
    );
  }
}

class _Loading extends StatelessWidget {
  final AppStore store;
  const _Loading({required this.store});
  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: store.error == null
              ? const CircularProgressIndicator()
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(store.error!, textAlign: TextAlign.center),
                    const SizedBox(height: 20),
                    FilledButton(
                      onPressed: () => store.initialize(),
                      child: const Text('Retry'),
                    ),
                  ],
                ),
        ),
      ),
    ),
  );
}

class MainShell extends StatefulWidget {
  final AppStore store;
  const MainShell({super.key, required this.store});
  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int index = 0;
  Widget page(int n) => AnimatedBuilder(
    animation: widget.store,
    builder: (context, _) => switch (n) {
      0 => ProjectsPage(store: widget.store),
      1 => CatalogPage(store: widget.store),
      _ => SettingsPage(store: widget.store),
    },
  );
  @override
  Widget build(BuildContext context) {
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      return CupertinoTabScaffold(
        tabBar: CupertinoTabBar(
          items: const [
            BottomNavigationBarItem(
              icon: Icon(CupertinoIcons.house),
              label: 'Rooms',
            ),
            BottomNavigationBarItem(
              icon: Icon(CupertinoIcons.search),
              label: 'Discover',
            ),
            BottomNavigationBarItem(
              icon: Icon(CupertinoIcons.settings),
              label: 'Settings',
            ),
          ],
        ),
        tabBuilder: (context, index) =>
            CupertinoTabView(builder: (_) => page(index)),
      );
    }
    if (MediaQuery.sizeOf(context).width >= 720) {
      return Scaffold(
        body: SafeArea(
          child: Row(
            children: [
              NavigationRail(
                selectedIndex: index,
                onDestinationSelected: (n) => setState(() => index = n),
                labelType: NavigationRailLabelType.all,
                destinations: const [
                  NavigationRailDestination(
                    icon: Icon(Icons.home_outlined),
                    selectedIcon: Icon(Icons.home),
                    label: Text('Rooms'),
                  ),
                  NavigationRailDestination(
                    icon: Icon(Icons.search),
                    label: Text('Discover'),
                  ),
                  NavigationRailDestination(
                    icon: Icon(Icons.settings_outlined),
                    label: Text('Settings'),
                  ),
                ],
              ),
              const VerticalDivider(width: 1),
              Expanded(
                child: IndexedStack(
                  index: index,
                  children: [page(0), page(1), page(2)],
                ),
              ),
            ],
          ),
        ),
      );
    }
    return Scaffold(
      body: IndexedStack(index: index, children: [page(0), page(1), page(2)]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: index,
        onDestinationSelected: (n) => setState(() => index = n),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            label: 'Rooms',
          ),
          NavigationDestination(icon: Icon(Icons.search), label: 'Discover'),
          NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            label: 'Settings',
          ),
        ],
      ),
    );
  }
}

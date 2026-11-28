import 'dart:convert';
import 'dart:io';
import 'package:dwellio/app.dart';
import 'package:dwellio/app_store.dart';
import 'package:dwellio/domain.dart';
import 'package:dwellio/room_form.dart';
import 'package:dwellio/ui_common.dart';
import 'package:dwellio/design_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';
import 'package:url_launcher_platform_interface/link.dart';

class CapturingLauncher extends UrlLauncherPlatform {
  String? opened;
  @override
  LinkDelegate? get linkDelegate => null;
  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    opened = url;
    return true;
  }
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'room layout, product replacement, 3D, history and offline restore',
    (tester) async {
      DesignService.restore({});
      final previousLauncher = UrlLauncherPlatform.instance;
      final launcher = CapturingLauncher();
      UrlLauncherPlatform.instance = launcher;
      addTearDown(() => UrlLauncherPlatform.instance = previousLauncher);
      final catalog =
          (jsonDecode(await rootBundle.loadString('assets/catalog.json'))
                  as List)
              .map((j) => Product.fromJson(Map<String, dynamic>.from(j)))
              .toList();
      final store = AppStore.memory(products: catalog);
      await tester.pumpWidget(DwellioApp(store: store));
      await tester.pumpAndSettle();
      if (Platform.isAndroid) await binding.convertFlutterSurfaceToImage();
      Future<void> screenshot(String name) async {
        await tester.pumpAndSettle();
        await binding.takeScreenshot(
          '${Platform.operatingSystem}-${const String.fromEnvironment('QA_VARIANT', defaultValue: 'phone')}-$name',
        );
      }

      await screenshot('home');
      await tester.scrollUntilVisible(
        find.text('Try a sample layout'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Try a sample layout'));
      await tester.pumpAndSettle();
      expect(store.activeProjects.length, 1);
      final p = store.activeProjects.single;
      expect(p.current.items, isNotEmpty);
      expect(find.text('Plan'), findsOneWidget);
      await screenshot('plan');
      await tester.tap(find.text('3D'));
      await tester.pumpAndSettle();
      await screenshot('3d');
      final originalItem = store.project(p.id).current.items.first;
      await tester.scrollUntilVisible(
        find.text(originalItem.name),
        180,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(find.text(originalItem.name).last);
      await tester.pumpAndSettle();
      expect(find.text('Lowest listed price'), findsOneWidget);
      expect(
        launcher.opened,
        catalog.firstWhere((p) => p.id == originalItem.productId).url,
      );
      await screenshot('shopping');
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Edit ${originalItem.name}'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Replace'));
      await tester.tap(find.text('Replace'));
      await tester.pumpAndSettle();
      final replacement = catalog.firstWhere(
        (x) =>
            x.category == originalItem.category &&
            x.country == 'IN' &&
            x.id != originalItem.productId,
      );
      await tester.tap(find.text(replacement.name).first);
      await tester.pumpAndSettle();
      await screenshot('product');
      await tester.scrollUntilVisible(
        find.text('Use this item'),
        180,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(find.text('Use this item'));
      await tester.pumpAndSettle();
      expect(store.project(p.id).current.items.first.productId, replacement.id);
      await tester.tap(find.byTooltip('Undo'));
      await tester.pumpAndSettle();
      expect(
        store.project(p.id).current.items.first.productId,
        originalItem.productId,
      );
      await tester.tap(find.byTooltip('Redo'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Version history'));
      await tester.pumpAndSettle();
      expect(find.text('Original brief'), findsOneWidget);
      await screenshot('history');
      await tester.tap(find.text('Original brief'));
      await tester.pumpAndSettle();
      expect(store.project(p.id).current.items, isEmpty);
      await tester.tap(find.byTooltip('Redo'));
      await tester.pumpAndSettle();
      expect(store.project(p.id).current.items, isNotEmpty);
      await tester.tap(find.text('Plan'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Room brief'));
      await tester.pumpAndSettle();
      expect(find.byType(RoomForm), findsOneWidget);
      await screenshot('brief');
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Existing furniture'));
      await tester.tap(find.text('Existing furniture'));
      await tester.pumpAndSettle();
      Future<void> enter(String label, String value) async {
        final field = find.descendant(
          of: find.byWidgetPredicate(
            (w) => w is InputField && w.label == label,
          ),
          matching: find.byType(EditableText),
        );
        await tester.ensureVisible(field);
        await tester.enterText(field, value);
      }

      await enter('Name', 'My existing desk');
      await enter('Width (cm)', '90');
      await enter('Depth (cm)', '50');
      await enter('Height (cm)', '75');
      await tester.ensureVisible(find.text('Add measured item'));
      await tester.tap(find.text('Add measured item'));
      await tester.pumpAndSettle();
      await enter('X position (cm)', '300');
      await enter('Z position (cm)', '200');
      await tester.ensureVisible(find.text('Save measurements'));
      await tester.tap(find.text('Save measurements'));
      await tester.pumpAndSettle();
      expect(
        store
            .project(p.id)
            .current
            .items
            .where((i) => i.name == 'My existing desk')
            .single
            .locked,
        true,
      );
      await store.preferences(newTheme: 'dark');
      await tester.pumpAndSettle();
      await screenshot('dark');
      // A constrained viewport and enlarged text catch inaccessible fixed rows.
      tester.platformDispatcher.textScaleFactorTestValue = 1.8;
      await tester.pumpAndSettle();
      await screenshot('large-text');
      expect(tester.takeException(), isNull);
      tester.platformDispatcher.clearTextScaleFactorTestValue();
      await tester.pumpAndSettle();
      expect(find.text('Sync project'), findsNothing);
      final saved = await store.repo.load();
      expect(RoomProject.fromJson(saved['projects'][0]).versions.length, 4);
      if (Platform.isIOS) {
        expect(
          await const MethodChannel(
            'dwellio/environment',
          ).invokeMethod<bool>('isLocalStorageExcludedFromBackup'),
          true,
        );
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      store.dispose();
    },
  );
}

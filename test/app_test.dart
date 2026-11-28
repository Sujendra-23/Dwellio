import 'dart:async';

import 'package:dwellio/main.dart';
import 'package:dwellio/app_store.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'Android launches with the Material app shell',
    (tester) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(DwellioApp(store: AppStore.memory()));
      expect(find.byType(MaterialApp), findsOneWidget);
      expect(find.text('Dwellio AI'), findsOneWidget);
      expect(find.text('Start with your room'), findsOneWidget);
      expect(find.text('Open camera'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'iOS launches with the Cupertino app shell',
    (tester) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(DwellioApp(store: AppStore.memory()));
      expect(find.byType(CupertinoApp), findsOneWidget);
      expect(find.text('Dwellio AI'), findsOneWidget);
      expect(find.text('Start with your room'), findsOneWidget);
      expect(find.text('Open camera'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  const cameraChannel = MethodChannel('plugins.flutter.io/camera');

  testWidgets(
    'camera failure shows recovery and returns to the home screen',
    (tester) async {
      var attempts = 0;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        cameraChannel,
        (call) async {
          if (call.method == 'availableCameras') {
            attempts++;
            return <Object>[];
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          cameraChannel,
          null,
        ),
      );

      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(DwellioApp(store: AppStore.memory()));
      await tester.ensureVisible(find.text('Open camera'));
      await tester.tap(find.text('Open camera'));
      await tester.pumpAndSettle();
      expect(find.text('Retry camera'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byType(CupertinoActivityIndicator), findsNothing);
      await tester.tap(find.text('Retry camera'));
      await tester.pumpAndSettle();
      expect(attempts, 2);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Start with your room'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.iOS,
    }),
  );

  testWidgets(
    'unresponsive camera discovery shows a timeout instead of waiting forever',
    (tester) async {
      final pending = Completer<Object?>();
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        cameraChannel,
        (_) => pending.future,
      );
      addTearDown(() {
        pending.complete(<Object>[]);
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          cameraChannel,
          null,
        );
      });
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(DwellioApp(store: AppStore.memory()));
      await tester.ensureVisible(find.text('Open camera'));
      await tester.tap(find.text('Open camera'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 9));
      await tester.pumpAndSettle();
      expect(find.textContaining('camera did not respond'), findsOneWidget);
      expect(find.text('Retry camera'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rapidnet/cast_controller.dart';
import 'package:rapidnet/main.dart';
import 'package:rapidnet/network/cast_server.dart';
import 'package:rapidnet/network/local_address.dart';

import 'cast_controller_test.dart' show FakeCapture;

void main() {
  testWidgets(
    'la pantalla se adapta a un celular pequeño y ofrece ayuda de conexión',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final controller = CastController(
        capture: FakeCapture(),
        server: CastServer(loadAsset: (path) => File(path).readAsString()),
        supported: false,
        discoverAddresses: () async => [
          const LocalAddress('ap0', '192.168.43.1'),
        ],
      );
      await tester.pumpWidget(RapidNetApp(controller: controller));
      await tester.pumpAndSettle();
      expect(find.text('RapidNet'), findsOneWidget);
      expect(tester.takeException(), isNull);
      tester.view.physicalSize = const Size(800, 360);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('Orientación de RapidNet'));
      await tester.pumpAndSettle();
      expect(find.text('Horizontal'), findsOneWidget);
      await tester.tap(find.text('Horizontal'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      tester.view.physicalSize = const Size(360, 800);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Conectar un televisor'),
        350,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Conectar un televisor'));
      await tester.pumpAndSettle();
      expect(find.text('Tu celular, en tu televisor'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('Cerrar guía de TV'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Cómo conectar'));
      await tester.pumpAndSettle();
      expect(find.text('Si la página no abre'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
    },
  );
}

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rapidnet/cast_controller.dart';
import 'package:rapidnet/main.dart';
import 'package:rapidnet/network/cast_server.dart';
import 'package:rapidnet/network/receiver_info.dart';

import 'cast_controller_test.dart' show FakeCapture;

class RemoteFixture extends CastController {
  RemoteFixture()
    : super(
        capture: FakeCapture(),
        server: CastServer(loadAsset: (path) => File(path).readAsString()),
        supported: false,
        discoverAddresses: () async => [],
      );

  List<ReceiverInfo> connected = [television('first', 'TV 1')];
  final commands = <String>[];

  static ReceiverInfo television(String id, String name) => ReceiverInfo(
    id: id,
    name: name,
    isTelevision: true,
    supportsRemote: true,
    state: const ReceiverRemoteState(
      volume: .65,
      muted: false,
      rotation: 0,
      fillScreen: false,
      controlsVisible: true,
      audioReady: true,
      audioAvailable: true,
    ),
  );

  @override
  List<ReceiverInfo> get televisions => connected;

  void replaceReceivers(List<ReceiverInfo> value) {
    connected = value;
    notifyListeners();
  }

  @override
  Future<RemoteControlResult> controlTelevision(
    String id,
    RemoteAction action, {
    Object? value,
  }) async {
    commands.add(id);
    return const RemoteControlResult(true);
  }
}

void main() {
  testWidgets(
    'el control cabe en el celular y no cambia de TV si la seleccionada se desconecta',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final controller = RemoteFixture();
      await tester.pumpWidget(RapidNetApp(controller: controller));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Usar celular como control'),
        350,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Usar celular como control'));
      await tester.pumpAndSettle();
      expect(find.text('Control de RapidNet'), findsOneWidget);
      expect(find.text('TV 1'), findsOneWidget);
      expect(tester.takeException(), isNull);
      controller.replaceReceivers([RemoteFixture.television('second', 'TV 2')]);
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(
        controller.commands,
        isEmpty,
        reason: 'No debe controlar otra TV sin seleccionarla',
      );
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('TV 2').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(controller.commands, ['second']);
      await tester.scrollUntilVisible(
        find.text('Desconectar esta TV'),
        350,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      tester.view.physicalSize = const Size(800, 360);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
    },
  );
}

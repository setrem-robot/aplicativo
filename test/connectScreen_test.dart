import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
// ignore: depend_on_referenced_packages
import 'package:flutter_blue_plus_platform_interface/flutter_blue_plus_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:robot_controller/screens/connectScreen.dart';

/// Um celular com o Bluetooth desligado, cuja dona recusa ligar.
base class _Desligado extends FlutterBluePlusPlatform {
  final _estado = StreamController<BmBluetoothAdapterState>.broadcast();
  final _resposta = StreamController<BmTurnOnResponse>.broadcast();

  @override
  Stream<BmBluetoothAdapterState> get onAdapterStateChanged => _estado.stream;

  @override
  Stream<BmTurnOnResponse> get onTurnOnResponse => _resposta.stream;

  @override
  Future<BmBluetoothAdapterState> getAdapterState(BmBluetoothAdapterStateRequest request) async =>
      BmBluetoothAdapterState(adapterState: BmAdapterStateEnum.off);

  @override
  Future<bool> turnOn(BmTurnOnRequest request) async => throw Exception('recusou');
}

void main() {
  const canal = MethodChannel('flutter.baseflow.com/permissions/methods');

  /// Abre a tela com as permissoes [negadas], num celular Android.
  Future<void> abrir(WidgetTester tester, List<Permission> negadas) async {
    FlutterBluePlusPlatform.instance = _Desligado();
    tester.view.physicalSize = const Size(600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final mensageiro = tester.binding.defaultBinaryMessenger;
    mensageiro.setMockMethodCallHandler(canal, (chamada) async {
      final recusadas = [for (final p in negadas) p.value];
      return {
        for (final p in chamada.arguments as List) p: recusadas.contains(p) ? 0 : 1,
      };
    });
    addTearDown(() => mensageiro.setMockMethodCallHandler(canal, null));

    await tester.pumpWidget(const MaterialApp(home: ConnectScreen()));
    // O plugin responde fora do relogio falso do teste: um respiro de verdade
    // entre os quadros deixa a resposta chegar.
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('permissao negada diz isso, e nao "nenhum robo"', (tester) async {
    await abrir(tester, [Permission.bluetoothScan]);
    expect(find.text('Nenhum robo encontrado'), findsNothing);
    expect(find.text('Sem permissão de Bluetooth'), findsOneWidget);
  });

  testWidgets('Bluetooth desligado diz isso, e nao "nenhum robo"', (tester) async {
    await abrir(tester, []);
    expect(FlutterBluePlus.isScanningNow, isFalse);
    expect(find.text('Nenhum robo encontrado'), findsNothing);
    expect(find.text('Bluetooth desligado'), findsOneWidget);
  });
}

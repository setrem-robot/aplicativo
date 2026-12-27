import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
// ignore: depend_on_referenced_packages
import 'package:flutter_blue_plus_platform_interface/flutter_blue_plus_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:robot_controller/screens/connectScreen.dart';
import 'package:robot_controller/screens/controlScreen.dart';
import 'package:robot_controller/services/robotConnection.dart';
import 'package:robot_controller/widgets/deviceTile.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Um celular com o Bluetooth ligado, que encontra [achados] robos por busca.
///
/// Fica fora de connectScreen_test.dart porque o plugin guarda o estado do
/// adaptador, e la ele esta desligado.
base class _Radio extends FlutterBluePlusPlatform {
  int achados = 0;
  int buscas = 0;
  final _anuncios = StreamController<BmScanResponse>.broadcast();

  @override
  Stream<BmScanResponse> get onScanResponse => _anuncios.stream;

  @override
  Future<BmBluetoothAdapterState> getAdapterState(BmBluetoothAdapterStateRequest request) async =>
      BmBluetoothAdapterState(adapterState: BmAdapterStateEnum.on);

  @override
  Future<bool> startScan(BmScanSettings request) async {
    buscas++;
    for (var i = 1; i <= achados; i++) {
      _anuncios.add(
        BmScanResponse.fromMap({
          'advertisements': [
            {'remote_id': '00:00:00:00:00:0$i', 'platform_name': 'Atlas $i', 'connectable': 1},
          ],
        }),
      );
    }
    return true;
  }

  @override
  Future<bool> stopScan(BmStopScanRequest request) async => true;

  // Daqui para baixo, o minimo para uma conexao inteira.
  final _estados = StreamController<BmConnectionStateResponse>.broadcast();
  final _servicos = StreamController<BmDiscoverServicesResult>.broadcast();
  final _escritas = StreamController<BmCharacteristicData>.broadcast();

  /// Canais que o plugin escuta e que aqui nunca falam. O padrao da plataforma e
  /// um stream ja encerrado, e ele trata isso como erro.
  final _adaptador = StreamController<BmBluetoothAdapterState>.broadcast();
  final _descritores = StreamController<BmDescriptorData>.broadcast();

  @override
  Stream<BmBluetoothAdapterState> get onAdapterStateChanged => _adaptador.stream;

  @override
  Stream<BmDescriptorData> get onDescriptorWritten => _descritores.stream;

  @override
  Stream<BmConnectionStateResponse> get onConnectionStateChanged => _estados.stream;

  @override
  Stream<BmDiscoverServicesResult> get onDiscoveredServices => _servicos.stream;

  @override
  Stream<BmCharacteristicData> get onCharacteristicWritten => _escritas.stream;

  void _avisar(DeviceIdentifier robo, BmConnectionStateEnum estado) => _estados.add(
    BmConnectionStateResponse(
      remoteId: robo,
      connectionState: estado,
      disconnectReasonCode: null,
      disconnectReasonString: null,
    ),
  );

  @override
  Future<bool> connect(BmConnectRequest request) async {
    _avisar(request.remoteId, BmConnectionStateEnum.connected);
    return true;
  }

  @override
  Future<bool> disconnect(BmDisconnectRequest request) async {
    _avisar(request.remoteId, BmConnectionStateEnum.disconnected);
    return true;
  }

  @override
  Future<bool> discoverServices(BmDiscoverServicesRequest request) async {
    BmBluetoothCharacteristic caracteristica(Guid uuid) => BmBluetoothCharacteristic(
      remoteId: request.remoteId,
      primaryServiceUuid: null,
      serviceUuid: RobotBleIds.serviceUuid,
      characteristicUuid: uuid,
      instanceId: 0,
      descriptors: [],
      properties: BmCharacteristicProperties.fromMap({}),
    );
    _servicos.add(
      BmDiscoverServicesResult(
        remoteId: request.remoteId,
        services: [
          BmBluetoothService(
            remoteId: request.remoteId,
            primaryServiceUuid: null,
            serviceUuid: RobotBleIds.serviceUuid,
            characteristics: [
              caracteristica(RobotBleIds.rxCharacteristicUuid),
              caracteristica(RobotBleIds.txCharacteristicUuid),
            ],
          ),
        ],
        success: true,
        errorCode: 0,
        errorString: '',
      ),
    );
    return true;
  }

  @override
  Future<bool> setNotifyValue(BmSetNotifyValueRequest request) async => false;

  @override
  Future<bool> writeCharacteristic(BmWriteCharacteristicRequest request) async {
    _escritas.add(
      BmCharacteristicData(
        remoteId: request.remoteId,
        primaryServiceUuid: request.primaryServiceUuid,
        serviceUuid: request.serviceUuid,
        characteristicUuid: request.characteristicUuid,
        instanceId: request.instanceId,
        value: request.value,
        success: true,
        errorCode: 0,
        errorString: '',
      ),
    );
    return true;
  }
}

void main() {
  // Um so: o plugin se prende ao primeiro que encontra.
  final radio = _Radio();
  const canal = MethodChannel('flutter.baseflow.com/permissions/methods');

  /// Deixa o tempo passar, com um respiro de verdade para o plugin responder.
  Future<void> passar(WidgetTester tester, Duration tempo) async {
    const quadro = Duration(milliseconds: 100);
    for (var t = Duration.zero; t < tempo; t += quadro) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 1)));
      await tester.pump(quadro);
    }
  }

  Future<void> abrir(
    WidgetTester tester, {
    required int achados,
    Size tela = const Size(600, 1100),
  }) async {
    FlutterBluePlusPlatform.instance = radio;
    radio
      ..achados = achados
      ..buscas = 0;
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = tela;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final mensageiro = tester.binding.defaultBinaryMessenger;
    mensageiro.setMockMethodCallHandler(
      canal,
      (chamada) async => {for (final p in chamada.arguments as List) p: 1},
    );
    addTearDown(() => mensageiro.setMockMethodCallHandler(canal, null));
    await tester.pumpWidget(const MaterialApp(home: ConnectScreen()));
    await passar(tester, const Duration(seconds: 2));
  }

  /// Desmonta a tela e deixa a busca terminar, para nao sobrar timer.
  Future<void> fechar(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await passar(tester, const Duration(seconds: 9));
  }

  testWidgets('busca que termina vazia diz "Nenhum robô encontrado"', (tester) async {
    await abrir(tester, achados: 0);
    expect(radio.buscas, 1);
    expect(find.text('Nenhum robô encontrado'), findsNothing, reason: 'ainda procurando');

    await passar(tester, const Duration(seconds: 8));
    expect(find.text('Nenhum robô encontrado'), findsOneWidget);
    await fechar(tester);
  });

  testWidgets('os robôs encontrados aparecem e continuam depois da busca', (tester) async {
    await abrir(tester, achados: 3);
    await passar(tester, const Duration(seconds: 8));
    for (var i = 1; i <= 3; i++) {
      expect(find.text('Atlas $i'), findsOneWidget);
    }
    expect(find.text('Nenhum robô encontrado'), findsNothing);
    await fechar(tester);
  });

  testWidgets('em 360x640 o primeiro robô aparece inteiro sem rolar', (tester) async {
    // A fonte de teste e bem mais larga que a do celular e quebraria linhas que
    // la nao quebram.
    final pasta = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
    final roboto = FontLoader('Roboto');
    for (final peso in ['Regular', 'Medium', 'Bold', 'Black']) {
      final bytes = File('$pasta/Roboto-$peso.ttf').readAsBytesSync();
      roboto.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await roboto.load();

    await abrir(tester, achados: 1, tela: const Size(360, 640));
    expect(tester.getRect(find.byType(DeviceTile)).bottom, lessThanOrEqualTo(640));
    await fechar(tester);
  });

  testWidgets('voltar do controle busca de novo, sem o robô que saiu', (tester) async {
    await abrir(tester, achados: 1);
    await tester.tap(find.text('Atlas 1'));
    await passar(tester, const Duration(seconds: 2));
    expect(find.byType(ControlScreen), findsOneWidget);

    radio.achados = 0;
    await tester.binding.handlePopRoute();
    await passar(tester, const Duration(seconds: 2));
    expect(find.byType(ControlScreen), findsNothing);
    expect(radio.buscas, 2);
    expect(find.text('Atlas 1'), findsNothing);

    // O fim da primeira busca nao encerra esta antes da hora.
    await passar(tester, const Duration(seconds: 5));
    expect(find.text('Nenhum robô encontrado'), findsNothing);
    await passar(tester, const Duration(seconds: 2));
    expect(find.text('Nenhum robô encontrado'), findsOneWidget);
    await fechar(tester);
  });
}

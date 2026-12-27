import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:robot_controller/models/robotCommand.dart';
import 'package:robot_controller/screens/controlScreen.dart';
import 'package:robot_controller/services/robotConnection.dart';
import 'package:robot_controller/widgets/appCard.dart';
import 'package:robot_controller/widgets/directionPad.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Um robo de mentira, do tamanho do que o [RobotConnection] usa.
///
/// A escrita imita o `flutter_blue_plus`: uma por vez, na ordem de chegada. Com
/// [segurar] ligado, cada uma so termina quando o teste chama [concluir] -- e
/// assim que se poe o radio "congestionado".
class _Rx extends Fake implements BluetoothCharacteristic {
  @override
  Guid get uuid => RobotBleIds.rxCharacteristicUuid;

  final enviados = <String>[];
  final _fila = <(String, Completer<void>)>[];
  bool segurar = false;
  bool falhar = false;

  @override
  Future<void> write(
    List<int> value, {
    bool withoutResponse = false,
    bool allowLongWrite = false,
    int timeout = 15,
  }) async {
    final linha = utf8.decode(value).trim();
    if (falhar) throw Exception('radio falhou');
    if (!segurar) {
      enviados.add(linha);
      return;
    }
    final fim = Completer<void>();
    _fila.add((linha, fim));
    return fim.future;
  }

  int get esperando => _fila.length;

  void concluir() {
    final (linha, fim) = _fila.removeAt(0);
    enviados.add(linha);
    fim.complete();
  }

  /// So as letras de direcao, sem o switch de IA que vai ao conectar.
  String get comandos => [
    for (final e in enviados)
      if (jsonDecode(e)['cmd'] != null) jsonDecode(e)['cmd'],
  ].join();
}

class _Tx extends Fake implements BluetoothCharacteristic {
  final _dados = StreamController<List<int>>.broadcast();

  @override
  Guid get uuid => RobotBleIds.txCharacteristicUuid;

  @override
  Future<bool> setNotifyValue(
    bool notify, {
    int timeout = 15,
    bool forceIndications = false,
  }) async {
    await prenderAssinatura?.future;
    return true;
  }

  /// Quando existe, a conexao para no ultimo passo ate ele terminar.
  Completer<void>? prenderAssinatura;

  @override
  Stream<List<int>> get onValueReceived => _dados.stream;

  bool get escutado => _dados.hasListener;
}

class _Servico extends Fake implements BluetoothService {
  _Servico(this.characteristics);

  @override
  final List<BluetoothCharacteristic> characteristics;

  @override
  Guid get uuid => RobotBleIds.serviceUuid;
}

class _Robo extends Fake implements BluetoothDevice {
  final rx = _Rx();
  final tx = _Tx();
  final estado = StreamController<BluetoothConnectionState>.broadcast();
  int desconexoes = 0;

  /// O que o robo ja tinha recebido quando o link foi fechado.
  String? comandosAoFechar;
  bool semServico = false;

  /// Quando existe, `disconnect` so termina junto com ele.
  Completer<void>? prenderDesconexao;

  @override
  String get platformName => 'Atlas';

  @override
  DeviceIdentifier get remoteId => const DeviceIdentifier('00:00:00:00:00:01');

  @override
  Stream<BluetoothConnectionState> get connectionState => estado.stream;

  @override
  Future<void> connect({
    required License license,
    Duration timeout = const Duration(seconds: 35),
    int? mtu = 512,
    bool autoConnect = false,
  }) async => prenderConexao?.future;

  /// Quando existe, `connect` so termina junto com ele.
  Completer<void>? prenderConexao;

  @override
  Future<List<BluetoothService>> discoverServices({
    bool subscribeToServicesChanged = true,
    int timeout = 15,
  }) async => semServico
      ? []
      : [
          _Servico([rx, tx]),
        ];

  @override
  Future<void> disconnect({
    int timeout = 35,
    bool queue = true,
    int androidDelay = 2000,
  }) async {
    desconexoes++;
    comandosAoFechar = rx.comandos;
    final fim = prenderDesconexao;
    // Concluido, nem espera: ele e do relogio falso do teste, que ja parou
    // quando o tearDown desconecta.
    if (fim != null && !fim.isCompleted) await fim.future;
  }

  void cair() => estado.add(BluetoothConnectionState.disconnected);
}

void main() {
  final conexao = RobotConnection.instance;
  late _Robo robo;

  // A fonte de teste e bem mais larga que a do celular e quebraria linhas que
  // la nao quebram.
  setUpAll(() async {
    final pasta = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
    final roboto = FontLoader('Roboto');
    for (final peso in ['Regular', 'Medium', 'Bold', 'Black']) {
      final bytes = File('$pasta/Roboto-$peso.ttf').readAsBytesSync();
      roboto.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await roboto.load();
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    robo = _Robo();
  });

  tearDown(() => conexao.disconnect());

  const passo = Duration(milliseconds: 300);

  testWidgets('segurar repete o comando; soltar para', (tester) async {
    await conexao.connect(robo);
    await conexao.send(RobotCommand.forward);
    await tester.pump(passo);
    await tester.pump(passo);
    expect(robo.rx.comandos, 'FFF');

    await conexao.send(RobotCommand.stop);
    await tester.pump(passo);
    await tester.pump(passo);
    await tester.pump(passo * 5);
    expect(robo.rx.comandos, 'FFFSSS', reason: 'dois reforcos e silencio');
    expect(conexao.lastCommand, RobotCommand.stop);
  });

  testWidgets('STOP com o FRENTE ainda no radio nao religa o movimento', (
    tester,
  ) async {
    await conexao.connect(robo);
    robo.rx.segurar = true;

    unawaited(conexao.send(RobotCommand.forward));
    await tester.pump();
    unawaited(conexao.send(RobotCommand.stop));
    await tester.pump();
    robo.rx.concluir(); // o F termina depois de o dedo ja ter subido
    await tester.pump();
    robo.rx.concluir(); // e o S em seguida
    await tester.pump();

    robo.rx.segurar = false;
    await tester.pump(passo * 5);
    expect(robo.rx.comandos, 'FSSS');
    expect(conexao.lastCommand, RobotCommand.stop);
  });

  testWidgets('queda no meio da escrita nao deixa movimento para a volta', (
    tester,
  ) async {
    await conexao.connect(robo);
    robo.rx.segurar = true;
    unawaited(conexao.send(RobotCommand.forward));
    await tester.pump();
    robo.cair();
    await tester.pump();
    robo.rx.concluir();
    await tester.pump();
    expect(conexao.isConnected, isFalse);

    final outro = _Robo();
    await conexao.connect(outro);
    await tester.pump(passo * 5);
    expect(outro.rx.comandos, isEmpty, reason: 'ninguem apertou nada');
  });

  testWidgets('radio lento nao empilha movimento na frente do STOP', (
    tester,
  ) async {
    await conexao.connect(robo);
    await conexao.send(RobotCommand.forward);
    robo.rx.segurar = true;

    // Tres segundos sem o radio concluir nada: so uma escrita pode esperar.
    for (var i = 0; i < 10; i++) {
      await tester.pump(passo);
    }
    expect(robo.rx.esperando, 1);

    unawaited(conexao.send(RobotCommand.stop));
    await tester.pump();
    robo.rx.concluir();
    await tester.pump();
    robo.rx.concluir();
    await tester.pump();
    expect(robo.rx.comandos, 'FFS');
    robo.rx.segurar = false;
    await conexao.disconnect();
  });

  testWidgets('toques durante uma escrita lenta: so o ultimo vai ao robo', (
    tester,
  ) async {
    await conexao.connect(robo);
    robo.rx.segurar = true;
    for (final c in [
      RobotCommand.forward,
      RobotCommand.stop,
      RobotCommand.left,
      RobotCommand.stop,
    ]) {
      unawaited(conexao.send(c));
      await tester.pump();
    }
    expect(robo.rx.esperando, 1);
    robo.rx.segurar = false;
    robo.rx.concluir();
    await tester.pump(passo * 5);
    expect(robo.rx.comandos, 'FSSS');
  });

  testWidgets('falha ao escrever fecha o link, para o robo saber e parar', (
    tester,
  ) async {
    await conexao.connect(robo);
    robo.rx.falhar = true;
    await conexao.send(RobotCommand.forward);
    await tester.pump();

    expect(conexao.isConnected, isFalse);
    expect(robo.desconexoes, 1);
  });

  testWidgets('escrita presa na conexao antiga nao atrapalha a nova', (
    tester,
  ) async {
    await conexao.connect(robo);
    robo.rx.segurar = true;
    unawaited(conexao.send(RobotCommand.forward));
    await tester.pump();
    robo.cair();
    await tester.pump();

    final outro = _Robo();
    await conexao.connect(outro);
    unawaited(conexao.send(RobotCommand.left));
    await tester.pump();
    expect(outro.rx.comandos, 'L');

    robo.rx.concluir(); // a velha termina so agora
    await tester.pump();
    unawaited(conexao.send(RobotCommand.stop));
    await tester.pump();
    expect(outro.rx.comandos, 'LS');
    expect(conexao.isConnected, isTrue);
    await conexao.disconnect();
  });

  testWidgets('tocar enquanto desconecta nao deixa movimento para a volta', (
    tester,
  ) async {
    await conexao.connect(robo);
    final fim = robo.prenderDesconexao = Completer<void>();
    unawaited(conexao.disconnect());
    await tester.pump();
    await conexao.send(RobotCommand.forward); // o link ainda esta fechando
    fim.complete();
    await tester.pump();
    await tester.pump();

    final outro = _Robo();
    await conexao.connect(outro);
    await tester.pump(passo * 5);
    expect(outro.rx.comandos, isEmpty, reason: 'ninguem apertou nada');
  });

  testWidgets('desconectar com a escrita presa espera so 300 ms pelo STOP', (
    tester,
  ) async {
    await conexao.connect(robo);
    robo.rx.segurar = true;
    unawaited(conexao.send(RobotCommand.forward));
    await tester.pump();
    unawaited(conexao.disconnect());
    expect(conexao.isConnected, isFalse, reason: 'a tela nao espera o radio');

    await tester.pump(const Duration(milliseconds: 299));
    final aos299 = robo.desconexoes;
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump();
    final aos300 = robo.desconexoes;

    // Solta o radio antes de conferir: preso, travaria os testes seguintes em
    // vez de deixar este falhar.
    robo.rx.segurar = false;
    while (robo.rx.esperando > 0) {
      robo.rx.concluir();
    }
    await tester.pump();
    await tester.pump();
    expect(aos299, 0);
    expect(aos300, 1);
  });

  testWidgets('STOP que falha na saida nao impede fechar o link', (
    tester,
  ) async {
    await conexao.connect(robo);
    robo.rx.falhar = true;
    await conexao.disconnect();
    expect(robo.desconexoes, 1);
  });

  testWidgets('conexao que falha no meio nao deixa escuta nem link aberto', (
    tester,
  ) async {
    robo.semServico = true;
    expect(await conexao.connect(robo), isFalse);
    await tester.pump();
    expect(robo.desconexoes, 1);
    expect(robo.estado.hasListener, isFalse);
    expect(conexao.lastError, isNotNull);
  });

  testWidgets('robo que cai no meio da conexao nao aparece conectado', (
    tester,
  ) async {
    final fim = robo.tx.prenderAssinatura = Completer<void>();
    bool? conectou;
    unawaited(conexao.connect(robo).then((ok) => conectou = ok));
    await tester.pump();
    expect(conexao.status, ConnectionStatus.connecting);

    robo.cair();
    await tester.pump();
    fim.complete();
    await tester.pump();
    await tester.pump();
    expect(conectou, isFalse);
    expect(conexao.isConnected, isFalse);
    expect(conexao.lastError, isNotNull);
    expect(robo.desconexoes, 1);
    expect(robo.estado.hasListener, isFalse);
    expect(robo.tx.escutado, isFalse);
  });

  testWidgets('reconectar espera o link anterior terminar de fechar', (
    tester,
  ) async {
    await conexao.connect(robo);
    final fim = robo.prenderDesconexao = Completer<void>();
    unawaited(conexao.disconnect());
    bool? voltou;
    unawaited(conexao.connect(robo).then((ok) => voltou = ok));
    await tester.pump();
    final antesDeFechar = conexao.status;

    // Solta o link antes de conferir, como no teste abaixo.
    fim.complete();
    await tester.pump();
    await tester.pump();
    expect(antesDeFechar, ConnectionStatus.connecting);
    expect(voltou, isTrue);
  });

  testWidgets('link que nunca fecha nao prende a reconexao', (tester) async {
    await conexao.connect(robo);
    final fim = robo.prenderDesconexao = Completer<void>();
    unawaited(conexao.disconnect());
    bool? voltou;
    unawaited(conexao.connect(robo).then((ok) => voltou = ok));
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    final aos5s = voltou;

    // Solta o link antes de conferir: preso, travaria os testes seguintes em
    // vez de deixar este falhar.
    fim.complete();
    await tester.pump();
    await tester.pump();
    expect(aos5s, isTrue);
  });

  testWidgets('conectar em outro robo fecha o anterior', (tester) async {
    await conexao.connect(robo);
    await conexao.send(RobotCommand.forward);

    final outro = _Robo();
    await conexao.connect(outro);
    await tester.pump(passo * 3);
    expect(robo.desconexoes, 1);
    expect(robo.estado.hasListener, isFalse);
    expect(robo.tx.escutado, isFalse);
    expect(outro.rx.comandos, isEmpty);
  });

  testWidgets('sair no meio da reconexao larga a tentativa e fecha o link', (
    tester,
  ) async {
    await conexao.connect(robo);
    robo.cair();
    await tester.pump();
    final fim = robo.tx.prenderAssinatura = Completer<void>();
    bool? voltou;
    unawaited(conexao.reconectar().then((ok) => voltou = ok));
    await tester.pump();
    await conexao.disconnect();

    // Outro robo entra enquanto a tentativa velha ainda nao terminou.
    final outro = _Robo();
    await conexao.connect(outro);
    fim.complete();
    await tester.pump();
    await tester.pump();
    expect(voltou, isFalse);
    expect(robo.desconexoes, greaterThan(1), reason: 'a queda e a tentativa largada');
    expect(conexao.isConnected, isTrue);
    expect(conexao.lastError, isNull);
    unawaited(conexao.send(RobotCommand.left));
    await tester.pump();
    expect(outro.rx.comandos, 'L');
    expect(robo.rx.comandos, isNot(contains('L')));
    await conexao.disconnect();
  });

  testWidgets('a tentativa largada nao vale nem com outra ainda em curso', (tester) async {
    final fim = robo.tx.prenderAssinatura = Completer<void>();
    final primeira = conexao.connect(robo);
    await tester.pump();
    final outro = _Robo();
    final fimOutro = outro.tx.prenderAssinatura = Completer<void>();
    final segunda = conexao.connect(outro);
    await tester.pump();

    fim.complete();
    expect(await primeira, isFalse);
    expect(conexao.isConnected, isFalse, reason: 'a segunda ainda nao terminou');
    fimOutro.complete();
    expect(await segunda, isTrue);
    unawaited(conexao.send(RobotCommand.left));
    await tester.pump();
    expect(outro.rx.comandos, 'L');
    expect(robo.rx.comandos, isEmpty);
    await conexao.disconnect();
  });

  testWidgets('a queda mostra o motivo; reconectar volta parado, mesmo com o dedo no botao', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await conexao.connect(robo);
    await tester.pumpWidget(const MaterialApp(home: ControlScreen()));
    expect(find.text('Reconectar'), findsNothing);

    final dedo = await tester.startGesture(
      tester.getCenter(find.byIcon(RobotCommand.forward.icon).first),
    );
    await tester.pump();
    robo.cair();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('O robô encerrou a conexão.'), findsOneWidget);

    // Sozinho o app nao volta.
    await tester.pump(const Duration(minutes: 1));
    expect(conexao.isConnected, isFalse);

    final antes = robo.rx.comandos;
    await tester.tap(find.text('Reconectar'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(conexao.isConnected, isTrue);
    expect(find.text('Reconectar'), findsNothing);
    await tester.pump(passo * 5);
    expect(robo.rx.comandos, antes, reason: 'ninguem apertou de novo');

    await dedo.up();
    await tester.pump(passo * 5);
    expect(robo.rx.comandos.substring(antes.length), isNot(contains('F')));
    await tester.pumpWidget(const SizedBox());
  });

  for (final (nome, sair) in <(String, Future<void> Function(WidgetTester))>[
    ('voltar do Android', (t) => t.binding.handlePopRoute()),
    ('botao da tela', (t) => t.tap(find.byIcon(Icons.bluetooth_disabled))),
  ]) {
    testWidgets('sair do controle pelo $nome manda STOP e desconecta', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(
        600,
        1000,
      ); // a fonte de teste e larga
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await conexao.connect(robo);
      final navegador = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(navigatorKey: navegador, home: const Text('inicio')),
      );
      unawaited(
        navegador.currentState!.push(
          MaterialPageRoute<void>(builder: (_) => const ControlScreen()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      // O dedo continua no botao enquanto a tela sai.
      final dedo = await tester.startGesture(
        tester.getCenter(find.byIcon(RobotCommand.forward.icon).first),
      );
      await tester.pump();
      expect(robo.rx.comandos, 'F');

      await sair(tester);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('inicio'), findsOneWidget);
      expect(conexao.isConnected, isFalse);
      expect(robo.desconexoes, 1);
      expect(robo.comandosAoFechar, endsWith('S'));
      await dedo.up();
      await tester.pump(passo * 5);
      expect(robo.rx.comandos, robo.comandosAoFechar);
    });
  }

  /// O celular pequeno de verdade: 360x640, com as barras do Android por cima.
  void celularPequeno(WidgetTester tester, double letra) {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 24, bottom: 48);
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = letra;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }

  Future<void> assentar(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('o estado no topo cabe com letra grande e diz o mesmo que o cartao', (
    tester,
  ) async {
    celularPequeno(tester, 1.3);
    await conexao.connect(robo);
    await tester.pumpWidget(const MaterialApp(home: ControlScreen()));

    void cabe(String estado) {
      final rota = find.ancestor(
        of: find.byIcon(Icons.route_rounded),
        matching: find.byType(AppCard),
      );
      expect(
        tester.getRect(find.text(estado)).right,
        lessThanOrEqualTo(tester.getRect(rota).left - 8),
        reason: estado,
      );
    }

    cabe('Conectado');
    robo.cair();
    await assentar(tester);
    cabe('Desconectado');
    expect(find.text('CONEXÃO PERDIDA'), findsOneWidget);

    robo.prenderConexao = Completer<void>();
    await tester.tap(find.text('Reconectar'));
    await assentar(tester);
    expect(find.text('RECONECTANDO…'), findsOneWidget);
    expect(find.text('Desconectado'), findsNothing);
    cabe('Reconectando…');

    robo.prenderConexao!.complete();
    await assentar(tester);
    cabe('Conectado');
    await tester.pumpWidget(const SizedBox());
  });

  for (final letra in [1.0, 1.3]) {
    testWidgets('em 360x640 com letra $letra a cruz tem botoes de 48 px e nada e cortado', (
      tester,
    ) async {
      celularPequeno(tester, letra);

      void conferir(String estado) {
        final cruz = find.byType(DirectionPad);
        // As quatro direcoes e o STOP.
        final botoes = find.descendant(of: cruz, matching: find.byType(AnimatedContainer));
        expect(botoes, findsNWidgets(5));
        for (var i = 0; i < 5; i++) {
          final lado = tester.getRect(botoes.at(i)).shortestSide;
          expect(lado, greaterThanOrEqualTo(48), reason: estado);
        }
        final area = tester.getRect(cruz);
        final cartaoIa = find.ancestor(of: find.byType(Switch), matching: find.byType(AppCard));
        expect(area.top - tester.getRect(cartaoIa).bottom, greaterThanOrEqualTo(8), reason: estado);
        expect(640 - 48 - area.bottom, greaterThanOrEqualTo(8), reason: estado);
        expect(find.text('ESQUERDA'), findsNothing, reason: 'a legenda da lugar a cruz');
      }

      await conexao.connect(robo);
      await tester.pumpWidget(const MaterialApp(home: ControlScreen()));
      conferir('conectado');

      robo.cair();
      await assentar(tester);
      conferir('em queda');

      robo.prenderConexao = Completer<void>();
      await tester.tap(find.text('Reconectar'));
      await assentar(tester);
      conferir('reconectando');

      robo.prenderConexao!.completeError(Exception('fora de alcance'));
      await assentar(tester);
      expect(find.textContaining('Falha ao conectar'), findsOneWidget);
      conferir('falha ao reconectar');
      await tester.pumpWidget(const SizedBox());
    });
  }
}

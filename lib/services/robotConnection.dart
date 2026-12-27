import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/iaModo.dart';
import '../models/robotCommand.dart';
import '../models/rotaSegura.dart';

/// Em que ponto da conexao o app esta.
enum ConnectionStatus { disconnected, connecting, connected }

/// UUIDs do servico BLE que o robo expoe (padrao Nordic UART Service).
/// Se mudar aqui, tem que mudar na ponte BLE do robo tambem
/// (RobotEye, `src/roboteye/ble/nus.py`).
class RobotBleIds {
  RobotBleIds._();

  static final serviceUuid = Guid('6e400001-b5a3-f393-e0a9-e50e24dcca9e');
  static final rxCharacteristicUuid = Guid(
    '6e400002-b5a3-f393-e0a9-e50e24dcca9e',
  ); // celular escreve aqui
  static final txCharacteristicUuid = Guid(
    '6e400003-b5a3-f393-e0a9-e50e24dcca9e',
  ); // o robo notifica aqui
}

/// Tudo que fala com o robo passa por aqui — as telas nunca conversam com o
/// Bluetooth diretamente. E um `ChangeNotifier` porque a conexao pode cair
/// sozinha (robo desligou, saiu do alcance); quando isso acontece,
/// `notifyListeners()` avisa as telas escutando, que se redesenham mostrando
/// "Desconectado" sem precisar de nenhum polling.
class RobotConnection extends ChangeNotifier {
  RobotConnection._() {
    // A escolha de IA e conveniencia local, como o filtro e o endereco da API:
    // carrega no arranque e, quando chega, avisa as telas para refletirem o
    // que a pessoa deixou marcado. Nunca lanca — um valor de versao antiga
    // vira o padrao.
    _restaurarIaModo();
  }

  /// So ha um robo e um radio Bluetooth por app.
  static final RobotConnection instance = RobotConnection._();

  /// Onde a preferencia de IA fica guardada entre sessoes.
  static const _chaveIaModo = 'ia_modo';

  BluetoothDevice? _device;
  BluetoothCharacteristic? _rxCharacteristic;
  StreamSubscription<BluetoothConnectionState>? _connectionSub;
  StreamSubscription<List<int>>? _notifySub;

  /// O ultimo robo que ficou conectado, para [reconectar].
  BluetoothDevice? _ultimo;

  /// O robo que [connect] esta tentando, ate a tentativa terminar ou ser largada.
  BluetoothDevice? _tentando;

  /// O numero da conexao em vigor. Conectar demora, e nesse meio-tempo a pessoa
  /// pode sair ou escolher outro robo; quem volta com um numero antigo desiste.
  int _tentativa = 0;

  /// O fechamento do link em andamento, se houver.
  Future<void>? _fechando;
  static const _limiteFechar = Duration(seconds: 5);

  ConnectionStatus _status = ConnectionStatus.disconnected;
  ConnectionStatus get status => _status;

  bool get isConnected => _status == ConnectionStatus.connected;

  String? _deviceName;
  String? get deviceName => _deviceName;

  RobotCommand _lastCommand = RobotCommand.stop;
  RobotCommand get lastCommand => _lastCommand;

  /// Qual IA o robo deve usar. Nasce em nuvem, mas o valor guardado da ultima
  /// vez sobrescreve isso assim que carrega. E enviado ao robo ao conectar e a
  /// cada troca no switch, para os dois lados nunca discordarem.
  IaModo _iaModo = IaModo.nuvem;
  IaModo get iaModo => _iaModo;

  /// Repete o comando de movimento enquanto o dedo estiver no botao. Ver
  /// [send] para o porque.
  Timer? _repeater;

  /// O numero do ultimo pedido de movimento. Uma escrita demora, e enquanto ela
  /// nao termina o dedo pode subir ou a conexao cair; quem volta dela com um
  /// numero antigo sabe que ja nao manda em nada.
  int _pedido = 0;

  /// A escrita de movimento em andamento, se houver. Nunca ha duas: ver [_write].
  Future<bool>? _escrevendo;

  /// De quanto em quanto tempo repetir. O lado do robo para os motores depois
  /// de 1 s sem noticias, entao isto da margem para tres repeticoes perdidas.
  static const _repeatInterval = Duration(milliseconds: 300);

  /// Quantas vezes o STOP vai de novo depois da primeira.
  static const _reforcosDoStop = 2;

  /// Quanto o fechamento do link espera pelo ultimo STOP.
  static const _limiteUltimoStop = Duration(milliseconds: 300);

  /// `null` = sem erro.
  String? _lastError;
  String? get lastError => _lastError;

  /// BLE nao usa pareamento previo do sistema como o Classic usava: escaneia
  /// e conecta direto em quem estiver anunciando o servico certo.
  Stream<List<ScanResult>> scan({
    Duration timeout = const Duration(seconds: 8),
  }) {
    FlutterBluePlus.startScan(
      withServices: [RobotBleIds.serviceUuid],
      timeout: timeout,
    );
    return FlutterBluePlus.scanResults;
  }

  Future<void> stopScan() => FlutterBluePlus.stopScan();

  Future<bool> isBluetoothOn() async {
    return await FlutterBluePlus.adapterState.first ==
        BluetoothAdapterState.on;
  }

  /// So funciona no Android — no iOS a Apple nao deixa apps ligarem o
  /// Bluetooth sozinhos, o usuario precisa ir nos Ajustes.
  Future<void> requestEnableBluetooth() async {
    if (defaultTargetPlatform == TargetPlatform.android) {
      await FlutterBluePlus.turnOn();
    }
  }

  Future<bool> connect(BluetoothDevice device) async {
    // Sobra de uma conexao anterior (escuta, repeticao) nao pode agir nesta.
    final anterior = _soltar();
    if (anterior != null && anterior != device) _fechar(anterior);
    final tentativa = _tentativa;
    void conferir() {
      if (tentativa != _tentativa) throw Exception('A tentativa foi largada.');
    }

    _tentando = device;
    _lastError = null;
    _status = ConnectionStatus.connecting;
    notifyListeners();

    try {
      // O fechamento atrasado derrubaria a conexao nova com o mesmo robo. Mas
      // com limite: um link que nao fecha nao pode prender a reconexao.
      await _fechando?.timeout(_limiteFechar, onTimeout: () {});
      await FlutterBluePlus.stopScan();
      conferir();
      // License.nonprofit: projeto academico sem fins lucrativos (PIE da
      // Setrem) -- exigido pela licenca do flutter_blue_plus.
      await device.connect(
        license: License.nonprofit,
        timeout: const Duration(seconds: 10),
      );
      conferir();

      // No BLE nao existe "onDone" de stream como no Classic; o estado da
      // conexao e o unico sinal confiavel de que o robo caiu.
      _connectionSub = device.connectionState.listen((state) {
        if (state == BluetoothConnectionState.disconnected) {
          _handleDrop('O robô encerrou a conexão.');
        }
      });

      final services = await device.discoverServices();
      conferir();
      final service = services.firstWhere(
        (s) => s.uuid == RobotBleIds.serviceUuid,
        orElse: () =>
            throw Exception('O robô não expõe o serviço BLE esperado.'),
      );

      _rxCharacteristic = service.characteristics.firstWhere(
        (c) => c.uuid == RobotBleIds.rxCharacteristicUuid,
        orElse: () =>
            throw Exception('Serviço BLE sem a característica de comando.'),
      );

      final txCharacteristic = service.characteristics.firstWhere(
        (c) => c.uuid == RobotBleIds.txCharacteristicUuid,
        orElse: () =>
            throw Exception('Serviço BLE sem a característica de resposta.'),
      );
      await txCharacteristic.setNotifyValue(true);
      // O robo pode ter caido no meio do caminho: `_soltar` ja limpou tudo, e
      // seguir daqui mostraria "conectado" sem conexao nenhuma.
      conferir();
      _notifySub = txCharacteristic.onValueReceived.listen(_onDataFromRobot);

      _tentando = null;
      _device = _ultimo = device;
      _deviceName = device.platformName.isNotEmpty
          ? device.platformName
          : device.remoteId.str;
      _lastCommand = RobotCommand.stop;
      _status = ConnectionStatus.connected;
      notifyListeners();
      // O robo sobe sempre em nuvem; se a pessoa tinha deixado "local"
      // marcado, os dois lados discordariam ate o primeiro toque no switch.
      // Empurrar a escolha atual aqui alinha os dois logo na conexao.
      await _enviarIaModo();
      return isConnected;
    } catch (e) {
      if (tentativa == _tentativa) {
        _soltar();
        _lastError = 'Falha ao conectar. Verifique se o robô está ligado.';
        notifyListeners();
      }
      // Uma tentativa mais nova com este mesmo robo ja e dona do link.
      if (_tentando != device && _device != device) _fechar(device);
      return false;
    }
  }

  /// Tenta de novo o ultimo robo. So a pessoa chama isto, tocando no botao: o
  /// app nunca reconecta sozinho, e a volta comeca sempre parada.
  Future<bool> reconectar() async {
    final device = _ultimo;
    if (device == null || _status != ConnectionStatus.disconnected) return false;
    return connect(device);
  }

  /// Manda o comando e, se for movimento, continua mandando ate parar. O STOP
  /// vai mais [_reforcosDoStop] vezes e se cala.
  ///
  /// A repeticao nao e capricho: o app manda o comando quando o dedo desce e
  /// `stop` quando o dedo sobe, e entre os dois nao passa nada. Se a conexao
  /// morrer justamente nesse intervalo -- o celular saiu de alcance, ficou sem
  /// bateria, o app foi fechado --, o `stop` nunca chega e o robo fica andando
  /// sozinho. Repetindo, o silencio passa a significar "pare": o servico de
  /// motores no Raspberry Pi para os motores quando fica 1 s sem receber nada
  /// (ver `motores/vigia.py` no repositorio do orquestrador).
  ///
  /// Payload `{"cmd":"F"}\n` -- a ponte BLE do robo espera exatamente esse
  /// formato; mudou aqui, muda la tambem.
  Future<void> send(RobotCommand command) async {
    _stopRepeating();
    final pedido = _pedido;

    // Espera a vez aqui, e nao na fila do Bluetooth: enquanto espera, um pedido
    // mais novo ainda pode tomar o lugar deste.
    while (_escrevendo != null) {
      await _escrevendo;
      if (pedido != _pedido) return;
    }

    final enviou = await _write(command);
    // Chegou um pedido mais novo durante a escrita (o STOP, quase sempre): sem
    // esta conferencia o FRENTE atrasado ligaria a repeticao depois dele, e o
    // robo seguiria andando com o dedo fora da tela.
    if (!enviou || pedido != _pedido) return;

    _lastCommand = command;
    notifyListeners();

    _repeater = Timer.periodic(_repeatInterval, (timer) {
      // A anterior ainda nao saiu: pula a vez em vez de entrar na fila.
      if (_escrevendo == null) _write(command);
      // O STOP tambem se repete, mas so um pouco: a escrita e sem confirmacao,
      // e um STOP perdido custaria ate 1 s de robo andando.
      if (command == RobotCommand.stop && timer.tick >= _reforcosDoStop) {
        timer.cancel();
      }
    });
  }

  /// Manda uma letra ao robo, no maximo uma por vez.
  ///
  /// O `flutter_blue_plus` poe as escritas em fila e espera ate 15 s por cada
  /// uma. Com o radio ruim, a repeticao a cada 300 ms encheria essa fila de
  /// FRENTE e o STOP sairia por ultimo -- com o robo andando ate la, porque
  /// cada FRENTE atrasado convence o vigia dos motores de que esta tudo bem.
  Future<bool> _write(RobotCommand command) {
    late final Future<bool> esta;
    esta = _writeRaw('{"cmd":"${command.code}"}').whenComplete(() {
      // So libera a vez se ela ainda for desta escrita: a de uma conexao que
      // caiu pode terminar com outra ja no lugar.
      if (identical(_escrevendo, esta)) _escrevendo = null;
    });
    return _escrevendo = esta;
  }

  /// Troca a IA do robo (switch da tela de controle).
  ///
  /// Guarda a escolha e avisa as telas na hora — o switch responde ao toque
  /// mesmo que o envio demore — e so entao manda ao robo. Desconectado, a
  /// preferencia fica guardada e vai junto na proxima conexao.
  Future<void> setIaModo(IaModo modo) async {
    _iaModo = modo;
    notifyListeners();
    await _salvarIaModo(modo);
    if (isConnected) await _enviarIaModo();
  }

  Future<bool> _enviarIaModo() =>
      _writeRaw('{"tipo":"ia","modo":"${_iaModo.code}"}');

  Future<void> _restaurarIaModo() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _iaModo = IaModo.fromCode(prefs.getString(_chaveIaModo));
      notifyListeners();
    } catch (_) {
      // Sem persistencia (primeira execucao, armazenamento indisponivel): fica
      // o padrao. Preferencia perdida nao pode impedir o app de abrir.
    }
  }

  Future<void> _salvarIaModo(IaModo modo) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_chaveIaModo, modo.code);
    } catch (_) {
      // Idem: guardar e conveniencia, nao requisito.
    }
  }

  /// Escreve uma linha JSON crua na caracteristica. Devolve false se nao deu.
  ///
  /// O `\n` final e o delimitador que a ponte BLE do robo usa para saber onde
  /// uma mensagem termina; por isso ele entra aqui, num lugar so, e nao em cada
  /// chamador.
  ///
  /// `withoutResponse` porque comando de direcao e sempre substituivel: o
  /// proximo ja esta a caminho, e esperar a confirmacao de cada um so
  /// adicionaria atraso entre o dedo e a roda.
  Future<bool> _writeRaw(String linhaJson) async {
    final characteristic = _rxCharacteristic;
    if (characteristic == null || !isConnected) return false;

    try {
      await characteristic.write(utf8.encode('$linhaJson\n'), withoutResponse: true);
      return true;
    } catch (e) {
      // Falha de uma conexao que ja foi trocada nao derruba a atual.
      if (identical(characteristic, _rxCharacteristic)) {
        _handleDrop('Não foi possível enviar o comando.');
      }
      return false;
    }
  }

  /// Envia a rota segura planejada no app, fatiada em linhas que cabem no limite
  /// BLE (ver [RotaSegura.paraMensagensBle]). Devolve false se a conexao caiu no
  /// meio — o chamador mostra o resultado.
  ///
  /// Um respiro entre as linhas evita empurrar varias mensagens no mesmo pacote
  /// e dar mais margem para o `withoutResponse` (que nao confirma entrega) sob
  /// congestionamento do radio. Como sao poucos pontos, o custo total e de
  /// fracao de segundo.
  Future<bool> enviarRota(RotaSegura rota) async {
    if (!isConnected) return false;
    for (final linha in rota.paraMensagensBle()) {
      if (!await _writeRaw(linha)) return false;
      await Future<void>.delayed(const Duration(milliseconds: 40));
    }
    return true;
  }

  /// Encerra o movimento em vigor, inclusive o que ainda esta sendo escrito.
  void _stopRepeating() {
    _pedido++;
    _repeater?.cancel();
    _repeater = null;
  }

  /// Larga o robo: manda um ultimo STOP e fecha o link.
  Future<void> disconnect() async {
    final rx = _rxCharacteristic;
    // Primeiro solta tudo, depois espera o radio: fechar o link pode levar
    // segundos, e um toque nesse meio-tempo ligaria uma repeticao que
    // sobreviveria ate a proxima conexao.
    // Uma tentativa em andamento conta: sair no meio dela tambem fecha o link.
    final tentando = _tentando;
    final device = _soltar() ?? tentando;
    notifyListeners();
    if (device != null) await _fechar(device, antes: _ultimoStop(rx));
  }

  /// O STOP de quem sai com o dedo no botao. Vai direto na caracteristica
  /// porque a conexao ja foi solta, e desiste em [_limiteUltimoStop]: com o
  /// radio preso, fechar o link logo e o que faz o robo parar.
  Future<void> _ultimoStop(BluetoothCharacteristic? rx) async {
    try {
      await rx
          ?.write(
            utf8.encode('{"cmd":"${RobotCommand.stop.code}"}\n'),
            withoutResponse: true,
          )
          .timeout(_limiteUltimoStop);
    } catch (e) {
      debugPrint('O ultimo STOP nao saiu: $e');
    }
  }

  /// Esquece a conexao atual, sem tocar no radio. Devolve o aparelho que
  /// estava em uso, para quem chamou fechar o link.
  BluetoothDevice? _soltar() {
    // Sem isto o timer continuaria acordando para escrever numa caracteristica
    // que nao existe mais, uma vez a cada 300 ms, para sempre.
    _stopRepeating();
    _tentativa++;
    _tentando = null;
    // A escrita presa era da conexao velha; a proxima nao espera por ela.
    _escrevendo = null;
    _notifySub?.cancel();
    _notifySub = null;
    _connectionSub?.cancel();
    _connectionSub = null;
    final device = _device;
    _device = null;
    _rxCharacteristic = null;
    _deviceName = null;
    _lastCommand = RobotCommand.stop;
    _status = ConnectionStatus.disconnected;
    return device;
  }

  /// Fecha o link de verdade. `queue: false` passa na frente das escritas
  /// presas, que esperariam ate 15 s. [antes] e o que ainda precisa sair por ele.
  Future<void> _fechar(BluetoothDevice device, {Future<void>? antes}) {
    late final Future<void> este;
    este = _desligar(device, antes).whenComplete(() {
      if (identical(_fechando, este)) _fechando = null;
    });
    return _fechando = este;
  }

  Future<void> _desligar(BluetoothDevice device, Future<void>? antes) async {
    try {
      if (antes != null) await antes;
      await device.disconnect(queue: false);
    } catch (e) {
      debugPrint('Falha ao fechar o link: $e');
    }
  }

  void _onDataFromRobot(List<int> data) {
    // So log de depuracao por enquanto; telemetria futura (bateria,
    // distancia) entraria aqui.
    if (kDebugMode) {
      debugPrint('Robo respondeu: ${utf8.decode(data, allowMalformed: true)}');
    }
  }

  void _handleDrop(String reason) {
    if (_status == ConnectionStatus.disconnected) return;
    // Soltar a referencia nao basta: com o link de pe, o robo nao percebe que
    // perdeu o controle (a ponte so manda a parada de emergencia quando o link
    // cai) e o app ja nao teria como mandar o STOP.
    final device = _soltar();
    if (device != null) _fechar(device);
    _lastError = reason;
    notifyListeners();
  }

  void clearError() {
    if (_lastError == null) return;
    _lastError = null;
    notifyListeners();
  }
}

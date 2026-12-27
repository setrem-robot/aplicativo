import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:robot_controller/models/robotCommand.dart';
import 'package:robot_controller/widgets/directionPad.dart';

/// Testes da cruz direcional.
///
/// Repare que estes testes NAO precisam de Bluetooth nem de celular: como o
/// DirectionPad so avisa "apertaram tal botao" em vez de falar com o robo
/// direto, da para testar ele sozinho, em milissegundos.
void main() {
  /// Monta o widget na tela de teste e devolve as listas onde os avisos
  /// disparados vao sendo anotados.
  Future<(List<RobotCommand>, List<void>)> pumpPad(
    WidgetTester tester, {
    bool enabled = true,
  }) async {
    final pressed = <RobotCommand>[];
    final released = <void>[];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DirectionPad(
            enabled: enabled,
            onPress: pressed.add,
            onRelease: () => released.add(null),
          ),
        ),
      ),
    );

    return (pressed, released);
  }

  testWidgets('apertar FRENTE avisa o comando forward', (tester) async {
    final (pressed, released) = await pumpPad(tester);

    final gesture = await tester.startGesture(
      tester.getCenter(find.byIcon(RobotCommand.forward.icon)),
    );
    await tester.pump();

    expect(pressed, [RobotCommand.forward]);
    expect(released, isEmpty, reason: 'ainda nao soltou o dedo');

    await gesture.up();
    await tester.pump();

    expect(released.length, 1, reason: 'soltar o dedo tem que parar o robo');
  });

  testWidgets('o botao STOP avisa que deve parar', (tester) async {
    final (pressed, released) = await pumpPad(tester);

    await tester.tap(find.text('STOP'));
    await tester.pump();

    expect(pressed, isEmpty);
    expect(released.length, 1);
  });

  testWidgets('desconectado, os botoes nao respondem', (tester) async {
    final (pressed, released) = await pumpPad(tester, enabled: false);

    await tester.tap(find.byIcon(RobotCommand.right.icon));
    await tester.tap(find.text('STOP'));
    await tester.pump();

    expect(pressed, isEmpty);
    expect(released, isEmpty);
  });

  testWidgets('a cruz sumir da tela com o dedo apertado conta como soltar', (
    tester,
  ) async {
    // O caso real: a tela e trocada, ou a cruz e retirada da arvore, enquanto
    // alguem segura uma direcao. Sem o aviso de "soltou", quem repete o comando
    // a cada 300 ms continua repetindo — com o robo andando e ninguem mais na
    // tela para mandar parar.
    final pressed = <RobotCommand>[];
    final released = <void>[];

    Widget montar({required bool mostrarCruz}) => MaterialApp(
      home: Scaffold(
        body: mostrarCruz
            ? DirectionPad(
                onPress: pressed.add,
                onRelease: () => released.add(null),
              )
            : const SizedBox.shrink(),
      ),
    );

    await tester.pumpWidget(montar(mostrarCruz: true));
    await tester.startGesture(
      tester.getCenter(find.byIcon(RobotCommand.forward.icon)),
    );
    await tester.pump();
    expect(pressed, [RobotCommand.forward]);
    expect(released, isEmpty);

    // A cruz sai da tela sem que o dedo tenha subido.
    await tester.pumpWidget(montar(mostrarCruz: false));
    await tester.pump();

    expect(
      released.length,
      1,
      reason: 'sumir com o dedo apertado tem que parar o robo',
    );
  });

  testWidgets('sumir sem ninguem apertando nao manda parar a toa', (
    tester,
  ) async {
    final released = <void>[];

    Widget montar({required bool mostrarCruz}) => MaterialApp(
      home: Scaffold(
        body: mostrarCruz
            ? DirectionPad(onPress: (_) {}, onRelease: () => released.add(null))
            : const SizedBox.shrink(),
      ),
    );

    await tester.pumpWidget(montar(mostrarCruz: true));
    await tester.pumpWidget(montar(mostrarCruz: false));
    await tester.pump();

    expect(released, isEmpty);
  });

  testWidgets('dedo que escorrega dentro do botao continua andando', (
    tester,
  ) async {
    final (pressed, released) = await pumpPad(tester);
    final gesture = await tester.startGesture(
      tester.getCenter(find.byIcon(RobotCommand.forward.icon)),
    );
    await tester.pump();
    await gesture.moveBy(const Offset(25, 0));
    await tester.pump();
    expect(pressed, [RobotCommand.forward]);
    expect(released, isEmpty);

    await gesture.up();
    expect(released.length, 1);
  });

  testWidgets('dedo que sai do botao para, uma vez so', (tester) async {
    final (pressed, released) = await pumpPad(tester);
    final gesture = await tester.startGesture(
      tester.getCenter(find.byIcon(RobotCommand.forward.icon)),
    );
    await gesture.moveBy(const Offset(60, 0));
    expect(released.length, 1);

    // Voltar sem levantar o dedo nao religa.
    await gesture.moveBy(const Offset(-60, 0));
    await gesture.up();
    await tester.pump();
    expect(pressed.length, 1);
    expect(released.length, 1);
  });

  testWidgets('toque cancelado pelo sistema para', (tester) async {
    final (_, released) = await pumpPad(tester);
    final gesture = await tester.startGesture(
      tester.getCenter(find.byIcon(RobotCommand.forward.icon)),
    );
    await gesture.cancel();
    await tester.pump();
    expect(released.length, 1);
  });

  testWidgets('o app sair da frente com o dedo apertado para o robo', (
    tester,
  ) async {
    final (_, released) = await pumpPad(tester);
    await tester.startGesture(
      tester.getCenter(find.byIcon(RobotCommand.forward.icon)),
    );
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    expect(released.length, 1);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
  });

  testWidgets('o app sumir direto, sem passar por inativo, para o robo', (
    tester,
  ) async {
    final (_, released) = await pumpPad(tester);
    await tester.startGesture(
      tester.getCenter(find.byIcon(RobotCommand.forward.icon)),
    );
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    expect(released.length, 1);
    // A volta passa por inativo, como o Flutter faz no celular.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
  });

  testWidgets('com o app inativo, direcao nao comeca, mas o STOP vale', (
    tester,
  ) async {
    final (pressed, released) = await pumpPad(tester);
    final frente = tester.getCenter(find.byIcon(RobotCommand.forward.icon));

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.tapAt(frente);
    expect(pressed, isEmpty);
    await tester.tap(find.text('STOP'));
    expect(released.length, 1);

    // De volta, anda normalmente.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.tapAt(frente);
    await tester.pump();
    expect(pressed, [RobotCommand.forward]);
    expect(released.length, 2);
  });

  testWidgets('levantar o dedo depois que a cruz sumiu nao da erro', (
    tester,
  ) async {
    final (_, released) = await pumpPad(tester);
    final gesture = await tester.startGesture(
      tester.getCenter(find.byIcon(RobotCommand.forward.icon)),
    );
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    await gesture.up();
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(released.length, 1, reason: 'parou ao sumir, e uma vez so');
  });
}

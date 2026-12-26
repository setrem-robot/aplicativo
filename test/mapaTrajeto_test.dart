import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:robot_controller/models/telemetria.dart';
import 'package:robot_controller/widgets/mapaTrajeto.dart';

/// Um metro para o norte, em graus.
const _metro = 1 / 110850;

Future<void> _mostrar(WidgetTester tester, List<PontoTrajeto> pontos) async {
  await tester.pumpWidget(MaterialApp(home: Scaffold(body: MapaTrajeto(pontos: pontos))));
  await tester.pump(const Duration(milliseconds: 100));
}

List<PontoTrajeto> _pontos(int n, double Function(int i) metros, {DateTime? fim}) {
  final ultimo = fim ?? DateTime.now();
  return [
    for (var i = 0; i < n; i++)
      PontoTrajeto(
        instante: ultimo.subtract(Duration(seconds: n - 1 - i)),
        lat: -27.77 + metros(i) * _metro,
        lon: -54.24,
      ),
  ];
}

/// O número grande do cartão, em metros.
int _percurso(WidgetTester tester) => tester
    .widgetList<Text>(find.byType(Text))
    .map((t) => int.tryParse(t.data ?? ''))
    .nonNulls
    .single;

void main() {
  testWidgets('devagar também conta: 100 passos de 40 cm são 40 m', (tester) async {
    await _mostrar(tester, _pontos(101, (i) => i * 0.4));
    expect(_percurso(tester), inInclusiveRange(38, 42));
  });

  testWidgets('parado, o tremor do GPS não vira percurso', (tester) async {
    await _mostrar(tester, _pontos(200, (i) => i.isEven ? 0.0 : 0.8));
    expect(_percurso(tester), 0);
  });

  testWidgets('último ponto de outro dia mostra a data', (tester) async {
    await _mostrar(tester, _pontos(2, (i) => i * 5, fim: DateTime(2026, 3, 7, 14, 5)));
    expect(find.textContaining('07/03 14:05'), findsOneWidget);
  });

  testWidgets('o pino só pulsa quando a posição é recente', (tester) async {
    await _mostrar(tester, _pontos(2, (i) => i * 5));
    expect(tester.hasRunningAnimations, isTrue);

    await tester.pumpWidget(const SizedBox());
    final ontem = DateTime.now().subtract(const Duration(days: 1));
    await _mostrar(tester, _pontos(2, (i) => i * 5, fim: ontem));
    await tester.pump(const Duration(seconds: 2));
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('o cartão fica do tamanho do texto, sem esticar', (tester) async {
    await _mostrar(tester, _pontos(2, (i) => i * 5));
    final cartao = find.ancestor(of: find.text('PERCURSO'), matching: find.byType(Container)).first;
    expect(tester.getSize(cartao).width, lessThan(500)); // a tela do teste tem 800
  });

  for (final letra in [1.0, 1.3, 2.0]) {
    testWidgets('com letra $letra, o cartão cabe na tela e não cobre o robô', (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.textScaleFactorTestValue = letra;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      // Sobe em diagonal para a esquerda: o robô para no canto do cartão.
      final ontem = DateTime.now().subtract(const Duration(days: 1));
      await _mostrar(tester, [
        for (var i = 0; i < 200; i++)
          PontoTrajeto(
            instante: ontem.add(Duration(seconds: i)),
            lat: -27.77 + i * _metro,
            lon: -54.24 - i * _metro / 2,
          ),
      ]);
      await tester.pump(const Duration(milliseconds: 100));

      final cartao = tester.getRect(
        find.ancestor(of: find.text('PERCURSO'), matching: find.byType(Container)).first,
      );
      expect(cartao.right, lessThanOrEqualTo(360 - 16));
      expect(cartao.overlaps(tester.getRect(find.byIcon(Icons.smart_toy_rounded))), isFalse);
    });
  }
}

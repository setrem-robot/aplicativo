import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:robot_controller/models/telemetria.dart';
import 'package:robot_controller/widgets/graficoSerie.dart';

final _inicio = DateTime(2026, 3, 7, 14, 5);

/// Um ponto por hora, nas horas pedidas.
List<PontoSerie> _pontos(Iterable<int> horas) => [
  for (final h in horas)
    PontoSerie(instante: _inicio.add(Duration(hours: h)), valor: 50.0 + h % 7),
];

Future<void> _mostrar(WidgetTester tester, List<PontoSerie> pontos) async {
  await tester.pumpWidget(
    MaterialApp(home: Scaffold(body: GraficoSerie(pontos: pontos, unidade: '%'))),
  );
  await tester.pump(const Duration(seconds: 1));
}

List<FlSpot> linhaDe(WidgetTester tester) =>
    tester.widget<LineChart>(find.byType(LineChart)).data.lineBarsData.single.spots;

void main() {
  testWidgets('leitura de outro dia mostra a data', (tester) async {
    await _mostrar(tester, _pontos([0, 1, 2]));
    expect(find.text('07/03 16:05'), findsOneWidget);
  });

  testWidgets('em 7 dias o eixo mostra dias, não a mesma hora repetida', (tester) async {
    await _mostrar(tester, _pontos(Iterable.generate(24 * 7)));
    expect(find.text('14/03'), findsOneWidget);
    expect(find.textContaining(RegExp(r'^\d\d:\d\d$')), findsNothing);
  });

  testWidgets('a série encolher com o dedo no gráfico não quebra', (tester) async {
    await _mostrar(tester, _pontos(Iterable.generate(20)));
    final area = tester.getRect(find.byType(LineChart));
    final dedo = await tester.startGesture(Offset(area.right - 40, area.center.dy));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('no ponto tocado'), findsOneWidget);

    await _mostrar(tester, _pontos([0, 1, 2]));
    expect(tester.takeException(), isNull);
    await dedo.up();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('mais recente'), findsOneWidget);
  });
}

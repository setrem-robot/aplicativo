import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:robot_controller/models/telemetria.dart';
import 'package:robot_controller/widgets/painelEstado.dart';

Future<void> _mostrar(WidgetTester tester, Map<String, dynamic> itens) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: PainelEstado(
          estado: EstadoRobo.fromJson({'gerado_em': '2026-12-26T12:00:00Z', 'itens': itens}),
        ),
      ),
    ),
  );
  await tester.pump(const Duration(seconds: 1));
}

Map<String, dynamic> _item(Object? idade, {String ts = '2026-12-26T12:00:00Z'}) => {
  'ts': ts,
  if (idade != null) 'idade_s': idade,
  'dados': <String, dynamic>{},
};

void main() {
  for (final tipo in ['sistema', 'escuta', 'ia', 'lidar']) {
    testWidgets('só $tipo chegando já conta como publicando', (tester) async {
      await _mostrar(tester, {tipo: _item(5), 'bateria': _item(90000)});
      expect(find.text('Atlas está publicando'), findsOneWidget);
    });
  }

  testWidgets('tudo velho: em silêncio', (tester) async {
    await _mostrar(tester, {'sistema': _item(90000)});
    expect(find.text('Atlas está em silêncio'), findsOneWidget);
  });
}

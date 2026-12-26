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

  testWidgets('sem a idade pronta, ela sai da hora da API', (tester) async {
    await _mostrar(tester, {'bateria': _item(null, ts: '2026-12-26T09:00:00Z')});
    expect(find.text('agora'), findsNothing);
    expect(find.text('há 3 h'), findsOneWidget);
    expect(find.text('Atlas está em silêncio'), findsOneWidget);
  });

  testWidgets('leitura com hora no futuro não vira "agora"', (tester) async {
    await _mostrar(tester, {'bateria': _item(-7200)});
    expect(find.text('agora'), findsNothing);
    expect(find.text('hora incerta'), findsOneWidget);
    expect(find.text('Atlas está publicando'), findsNothing);
  });

  testWidgets('segundos de desacerto entre relógios continuam "agora"', (tester) async {
    await _mostrar(tester, {'bateria': _item(-3)});
    expect(find.text('agora'), findsOneWidget);
  });

  testWidgets('em silêncio, fala da Atlas no feminino', (tester) async {
    await _mostrar(tester, {'sistema': _item(90000)});
    expect(find.text('os dados abaixo são o último que se soube dela'), findsOneWidget);
  });

  testWidgets('parado, o número recua e o rótulo não', (tester) async {
    await _mostrar(tester, {
      'sistema': {
        ..._item(90000),
        'dados': {
          'uptime_s': 7200,
          'cpu': {'uso_pct': 34},
        },
      },
    });
    double opacidade(String texto) => tester
        .widgetList<AnimatedOpacity>(
          find.ancestor(of: find.text(texto), matching: find.byType(AnimatedOpacity)),
        )
        .fold(1, (total, o) => total * o.opacity);

    expect(opacidade('34'), lessThan(1));
    expect(opacidade('2 h 0 min'), lessThan(1));
    expect(opacidade('CPU'), 1);
    expect(opacidade('ligado há'), 1);
    expect(find.text('CPU'), findsOneWidget);
    expect(find.text('ligado há'), findsOneWidget);
  });
}

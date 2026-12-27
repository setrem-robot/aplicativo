import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:robot_controller/models/telemetria.dart';
import 'package:robot_controller/services/telemetryApi.dart';
import 'package:robot_controller/widgets/carregando.dart';
import 'package:robot_controller/widgets/painelEstado.dart';

/// A rede do celular cai com a aba "Agora" aberta: a última leitura fica na
/// tela, mas não pode continuar dizendo que é de agora.
void main() {
  final inicio = DateTime(2026, 12, 26, 12);
  var passou = Duration.zero;
  setUp(() {
    passou = Duration.zero;
    Carregando.agora = () => inicio.add(passou);
  });
  tearDown(() => Carregando.agora = DateTime.now);

  final estado = EstadoRobo.fromJson({
    'gerado_em': '2026-12-26T12:00:00Z',
    'itens': {
      'bateria': {
        'ts': '2026-12-26T12:00:00Z',
        'idade_s': 1,
        'dados': {'percentual': 83},
      },
    },
  });

  testWidgets('sem rede, a idade anda, a faixa aparece e some na volta', (tester) async {
    var semRede = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Carregando<EstadoRobo>(
            buscar: () async => semRede ? throw const ErroApi('sem rede') : estado,
            atualizarACada: const Duration(seconds: 5),
            construir: (_, e, desde) => PainelEstado(estado: e.depoisDe(desde)),
          ),
        ),
      ),
    );
    Future<void> avancar(Duration tempo) async {
      passou += tempo;
      await tester.pump(const Duration(seconds: 5));
      await tester.pump();
    }

    await tester.pump();
    expect(find.text('agora'), findsOneWidget);
    expect(find.text('Atlas está publicando'), findsOneWidget);

    semRede = true;
    await avancar(const Duration(seconds: 5));
    expect(find.textContaining('sem atualizar'), findsNothing, reason: 'uma falha só');

    await avancar(const Duration(minutes: 12));
    expect(find.text('agora'), findsNothing);
    expect(find.text('há 12 min'), findsOneWidget);
    expect(find.text('sem atualizar há 12 min · sem rede'), findsOneWidget);
    // Quem está sem rede é o app; do robô não se sabe nada.
    expect(find.text('O app está sem contato'), findsOneWidget);
    expect(find.text('Atlas está em silêncio'), findsNothing);

    semRede = false;
    await avancar(const Duration(seconds: 5));
    expect(find.text('agora'), findsOneWidget);
    expect(find.textContaining('sem atualizar'), findsNothing);
  });

  testWidgets('em tela estreita com letra grande, o motivo aparece inteiro', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    const motivo = 'não consegui falar com a API: confira o endereço nos ajustes '
        'e se o celular está com internet';
    var semRede = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Carregando<EstadoRobo>(
            buscar: () async => semRede ? throw const ErroApi(motivo) : estado,
            atualizarACada: const Duration(seconds: 5),
            construir: (_, __, ___) => const SizedBox(),
          ),
        ),
      ),
    );
    await tester.pump();
    semRede = true;
    passou = const Duration(minutes: 12);
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();

    final texto = tester.renderObject<RenderParagraph>(find.textContaining(motivo));
    expect(texto.didExceedMaxLines, isFalse);
  });
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:robot_controller/screens/ajustesApiScreen.dart';
import 'package:robot_controller/services/telemetryApi.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Só estes endereços respondem, e só o token bom passa.
Future<http.Response> _nuvem(http.Request pedido) async {
  if (pedido.url.host == 'lenta.exemplo') throw TimeoutException('demorou');
  if (!{'boa.exemplo', 'nova.exemplo'}.contains(pedido.url.host)) throw http.ClientException('não achei');
  if (pedido.url.path == '/saude') return http.Response('{"banco": true}', 200);
  final aceito = pedido.headers['Authorization'] == 'Bearer bom';
  return http.Response('{}', aceito ? 200 : 401);
}

void main() {
  late TelemetryApi api;
  setUpAll(() {
    // O singleton cria o cliente HTTP no primeiro uso.
    api = http.runWithClient(() => TelemetryApi.instance, () => MockClient(_nuvem));
  });

  Future<List<String?>> gravado() async {
    final prefs = await SharedPreferences.getInstance();
    return [prefs.getString('atlas_api_url'), prefs.getString('atlas_api_token')];
  }

  testWidgets('ajuste que não passa no teste não apaga o que funcionava', (tester) async {
    SharedPreferences.setMockInitialValues({
      'atlas_api_url': 'https://boa.exemplo',
      'atlas_api_token': 'bom',
    });
    await tester.pumpWidget(const MaterialApp(home: AjustesApiScreen()));
    await tester.pump();

    Future<void> tentar(String url, String token) async {
      await tester.enterText(find.byType(TextField).first, url);
      await tester.enterText(find.byType(TextField).last, token);
      await tester.tap(find.byType(FilledButton));
      await tester.pump();
      await tester.pump();
    }

    for (final (url, token) in [
      ('https://errada.exemplo', ''),
      ('https://lenta.exemplo', ''),
      ('isto não é endereço', ''),
      ('', ''),
      ('https://boa.exemplo', 'errado'),
    ]) {
      await tentar(url, token);
      // Em linha propria: a mensagem de cima as vezes ja termina em "?".
      final aviso = tester.widget<Text>(find.textContaining('Nada foi gravado')).data!;
      expect(aviso.split('\n').last, 'Nada foi gravado.', reason: '$url $token');
      expect(api.url, 'https://boa.exemplo');
      expect(await gravado(), ['https://boa.exemplo', 'bom']);
    }
    await api.estado(); // o que está em uso continua respondendo

    // O que passa é gravado, sem a barra do fim e com o token que já valia.
    await tentar(' https://nova.exemplo/ ', '');
    expect(find.text('API respondendo e token aceito'), findsOneWidget);
    expect(api.url, 'https://nova.exemplo');
    expect(await gravado(), ['https://nova.exemplo', 'bom']);
  });
}

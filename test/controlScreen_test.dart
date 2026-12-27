import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:robot_controller/models/robotCommand.dart';
import 'package:robot_controller/screens/controlScreen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('em tela baixa a cruz cabe inteira', (tester) async {
    SharedPreferences.setMockInitialValues({});
    // Larga porque a fonte de teste e larga; o que importa aqui e a altura.
    tester.view.physicalSize = const Size(600, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: ControlScreen()));

    // Um estouro de layout ja reprova o teste sozinho.
    final re = tester.getRect(find.byIcon(RobotCommand.backward.icon).first);
    final legenda = tester.getRect(find.byIcon(RobotCommand.backward.icon).last);
    expect(re.bottom, lessThan(legenda.top));
    expect(legenda.bottom, lessThan(640));
  });
}

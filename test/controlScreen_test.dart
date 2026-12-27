import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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
    expect(re.bottom, lessThan(640));
  });

  testWidgets('em tela alta a legenda aparece, com os nomes inteiros', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(600, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // Bem maior que a coluna da legenda, para o nome ter de encolher.
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(const MaterialApp(home: ControlScreen()));

    final nome = find.text(RobotCommand.left.label);
    expect(tester.renderObject<RenderParagraph>(nome).size.width, greaterThan(100));
    expect(tester.getRect(nome).right, lessThan(tester.getRect(find.text(RobotCommand.right.label)).left));
  });
}

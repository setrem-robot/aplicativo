import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:robot_controller/app/theme.dart';
import 'package:robot_controller/widgets/frescor.dart';

double _contraste(Color a, Color b) {
  final (x, y) = (a.computeLuminance(), b.computeLuminance());
  return x > y ? (x + 0.05) / (y + 0.05) : (y + 0.05) / (x + 0.05);
}

/// Todo texto precisa de 4,5:1 no fundo mais claro em que aparece.
void main() {
  final textos = {
    'texto': AppColors.texto,
    'textoFraco': AppColors.textoFraco,
    'textoApagado': AppColors.textoApagado,
    for (final f in Frescor.values) 'idade ${f.name}': f.corTexto,
  };
  textos.forEach((nome, cor) {
    test('$nome se lê no fundo e nos cartões', () {
      for (final fundo in [AppColors.background, AppColors.surface, AppColors.surfaceAlta]) {
        expect(_contraste(cor, fundo), greaterThanOrEqualTo(4.5));
      }
    });
  });

  test('o apoio do cartão do mapa se lê sobre rua branca', () {
    final fundo = Color.alphaBlend(AppColors.background.withValues(alpha: 0.86), Colors.white);
    expect(_contraste(AppColors.textoFraco, fundo), greaterThanOrEqualTo(4.5));
  });
}

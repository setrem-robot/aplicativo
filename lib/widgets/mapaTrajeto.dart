import 'dart:math' show min;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../app/theme.dart';
import '../models/telemetria.dart';
import 'camadaOsm.dart';
import 'frescor.dart';

/// O percurso do robô desenhado sobre o mapa.
///
/// OpenStreetMap em vez do Google Maps: não exige chave de API nem conta de
/// faturamento. Um projeto de curso não deve precisar de um cartão de crédito
/// para abrir uma tela — e a atribuição no rodapé é o que a licença dos dados
/// (ODbL) pede em troca. Não a remova.
class MapaTrajeto extends StatefulWidget {
  const MapaTrajeto({super.key, required this.pontos});

  final List<PontoTrajeto> pontos;

  @override
  State<MapaTrajeto> createState() => _MapaTrajetoState();
}

class _MapaTrajetoState extends State<MapaTrajeto> {
  final MapController _controle = MapController();
  final GlobalKey _resumo = GlobalKey();

  /// Se a câmera já foi enquadrada no trajeto.
  ///
  /// Só uma vez, e é de propósito: reenquadrar a cada atualização arrancaria o
  /// mapa da mão de quem tivesse acabado de dar zoom para olhar um trecho.
  bool _enquadrou = false;

  @override
  Widget build(BuildContext context) {
    final caminho = widget.pontos.map((p) => LatLng(p.lat, p.lon)).toList();
    final ultimo = caminho.last;

    return Stack(
      children: [
        FlutterMap(
          mapController: _controle,
          options: MapOptions(
            initialCenter: ultimo,
            initialZoom: 17,
            backgroundColor: AppColors.background,
            onMapReady: () => _enquadrar(caminho),
          ),
          children: [
            camadaTilesOsm(),
            if (caminho.length > 1)
              PolylineLayer(
                polylines: [
                  Polyline(
                    points: caminho,
                    color: AppColors.primary,
                    strokeWidth: 4,
                    borderColor: Colors.black54,
                    borderStrokeWidth: 1,
                  ),
                ],
              ),
            MarkerLayer(
              markers: [
                if (caminho.length > 1)
                  Marker(
                    point: caminho.first,
                    width: 18,
                    height: 18,
                    child: const _Pino(cor: Colors.white70, icone: Icons.flag_rounded),
                  ),
                Marker(
                  point: ultimo,
                  // Maior que o pino para caber o anel do farol pulsando à
                  // volta — senão o anel seria recortado na borda do marcador.
                  width: 56,
                  height: 56,
                  child: _ehDeAgora(widget.pontos.last)
                      ? const _Farol()
                      : const Center(child: SizedBox.square(dimension: 24, child: _Robo())),
                ),
              ],
            ),
          ],
        ),
        Positioned(
          left: AppSpacing.medium,
          right: AppSpacing.medium,
          top: AppSpacing.medium,
          // O `Align` deixa o cartão do tamanho do texto; o `right` só impede
          // que ele passe da tela com letra grande.
          child: Align(
            alignment: Alignment.topLeft,
            child: _Resumo(key: _resumo, pontos: widget.pontos),
          ),
        ),
        Positioned(
          right: AppSpacing.medium,
          bottom: AppSpacing.large + 16,
          child: FloatingActionButton.small(
            heroTag: 'enquadrar',
            backgroundColor: AppColors.surface,
            foregroundColor: AppColors.primary,
            onPressed: () {
              _enquadrou = false;
              _enquadrar(caminho);
            },
            child: const Icon(Icons.center_focus_strong_rounded),
          ),
        ),
        const AtribuicaoOsm(),
      ],
    );
  }

  /// Ajusta a câmera para o trajeto inteiro caber na tela.
  void _enquadrar(List<LatLng> caminho) {
    if (_enquadrou || caminho.isEmpty) return;
    _enquadrou = true;

    if (caminho.length == 1) {
      _controle.move(caminho.first, 17);
      return;
    }
    // O trajeto começa abaixo do cartão, com espaço para meio marcador (28). O
    // cartão é medido porque cresce com a letra do celular; numa tela baixa, a
    // metade dela é o limite, para sobrar mapa.
    final cartao = _resumo.currentContext?.size?.height ?? 0;
    final topo = min(
      AppSpacing.medium + cartao + 28,
      _controle.camera.nonRotatedSize.height / 2,
    );
    _controle.fitCamera(
      CameraFit.bounds(
        bounds: LatLngBounds.fromPoints(caminho),
        padding: EdgeInsets.fromLTRB(48, topo, 48, 48),
      ),
    );
  }
}

/// O anel pulsando diz "ele está aqui agora"; numa posição antiga, mentiria.
/// Dez minutos, a mesma régua do painel para "parado".
bool _ehDeAgora(PontoTrajeto ponto) =>
    Frescor.da(DateTime.now().difference(ponto.instante)) != Frescor.parado;

class _Robo extends StatelessWidget {
  const _Robo();

  @override
  Widget build(BuildContext context) =>
      const _Pino(cor: AppColors.parado, icone: Icons.smart_toy_rounded);
}

/// O robô na sua última posição, como um farol: o pino fixo no centro e um anel
/// que cresce e some, repetindo. Puxa o olho para "onde ele está agora" sem
/// precisar de legenda — é o único ponto do mapa que se move.
class _Farol extends StatefulWidget {
  const _Farol();

  @override
  State<_Farol> createState() => _FarolState();
}

class _FarolState extends State<_Farol> with SingleTickerProviderStateMixin {
  late final AnimationController _controle = AnimationController(
    vsync: this,
    // Lento de propósito: um pulso rápido vira estroboscópio numa tela que
    // fica minutos aberta. Este é o mesmo ritmo do radar da tela de conexão.
    duration: const Duration(milliseconds: 2200),
  )..repeat();

  @override
  void dispose() {
    _controle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controle,
      builder: (context, child) {
        final t = _controle.value;
        return Stack(
          alignment: Alignment.center,
          children: [
            // O anel: cresce de 40% a 100% do quadro e desvanece nesse caminho.
            Container(
              width: 56 * (0.4 + 0.6 * t),
              height: 56 * (0.4 + 0.6 * t),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: AppColors.primary.withValues(alpha: (1 - t) * 0.6),
                  width: 2,
                ),
              ),
            ),
            child!,
          ],
        );
      },
      child: const _Pino(cor: AppColors.primary, icone: Icons.smart_toy_rounded),
    );
  }
}

class _Pino extends StatelessWidget {
  const _Pino({required this.cor, required this.icone});

  final Color cor;
  final IconData icone;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: cor,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.black45, width: 2),
      ),
      child: Icon(icone, size: 14, color: AppColors.background),
    );
  }
}

class _Resumo extends StatelessWidget {
  const _Resumo({super.key, required this.pontos});

  final List<PontoTrajeto> pontos;

  @override
  Widget build(BuildContext context) {
    final ultimo = pontos.last;
    final distancia = _distanciaTotalMetros(pontos);

    // A distância é o número que interessa aqui — é ela que responde "quanto
    // ele andou". Vai grande; a contagem de pontos e a hora ficam de apoio.
    final metros = distancia >= 1000
        ? (distancia / 1000).toStringAsFixed(2)
        : distancia.round().toString();
    final unidade = distancia >= 1000 ? 'km' : 'm';

    return Container(
      padding: const EdgeInsets.fromLTRB(13, 9, 14, 10),
      decoration: BoxDecoration(
        // Mais opaco que antes: sobre o mapa claro da OSM, 92% deixava as ruas
        // passarem por baixo do texto e tirava a legibilidade justamente do
        // número que o cartão existe para mostrar.
        color: AppColors.background.withValues(alpha: 0.86),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('PERCURSO', style: AppText.sobrancelha),
          const SizedBox(height: 6),
          Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(metros, style: AppText.valor.copyWith(fontSize: 26)),
              const SizedBox(width: 3),
              Text(unidade, style: AppText.unidade.copyWith(fontSize: 13)),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            '${pontos.length} pontos · último: ${horaOuData(ultimo.instante)}',
            // O mapa claro passa um pouco por baixo do cartão: o tom de `meta`
            // ficaria abaixo de 4,5:1 aqui.
            style: AppText.meta.copyWith(color: AppColors.textoFraco),
          ),
        ],
      ),
    );
  }
}

/// Quanto o robô andou, em metros.
///
/// `Distance()` do latlong2 usa a fórmula de Haversine — leva em conta a
/// curvatura da Terra. Numa volta de campus a diferença para o cálculo plano é
/// de centímetros, mas usar a certa não custa nada e não vira uma surpresa se
/// um dia o robô andar quilômetros.
double _distanciaTotalMetros(List<PontoTrajeto> pontos) {
  const calculo = Distance(roundResult: false);
  // Mede de dois em dois metros, e não de ponto em ponto. O GPS manda uma
  // posição por segundo: a passo lento cada trecho tem centímetros (o padrão do
  // latlong2 arredondava todos para zero), e parado o ponto treme no lugar e
  // somaria metros que ninguém andou.
  const passo = 2.0;
  var total = 0.0;
  var ancora = LatLng(pontos.first.lat, pontos.first.lon);
  for (final ponto in pontos.skip(1)) {
    final aqui = LatLng(ponto.lat, ponto.lon);
    final trecho = calculo.as(LengthUnit.Meter, ancora, aqui);
    if (trecho < passo) continue;
    total += trecho;
    ancora = aqui;
  }
  return total;
}

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../app/theme.dart';
import '../models/telemetria.dart';
import 'frescor.dart';

/// Um campo da telemetria ao longo do tempo.
///
/// O eixo X é o instante em milissegundos desde a época, porque é isso que o
/// `fl_chart` sabe desenhar — mas ninguém lê milissegundos, então os rótulos
/// são convertidos de volta para hora. Foi por causa disso que os pontos
/// precisam vir ordenados da API: um eixo de tempo fora de ordem desenha a
/// linha indo e voltando, e parece dado corrompido quando é só ordenação.
///
/// É `Stateful` por causa do toque: arrastar o dedo na linha atualiza a
/// **leitura no topo** — o valor e a hora do ponto embaixo do dedo. Antes o
/// toque só mostrava um balão flutuante com um ponto grosso, que tapava a
/// própria linha e saía da tela nas bordas; a leitura fixa no topo não tem
/// nenhum dos dois problemas, e deixa comparar dois instantes sem tirar o dedo.
class GraficoSerie extends StatefulWidget {
  const GraficoSerie({
    super.key,
    required this.pontos,
    required this.unidade,
    this.cor = AppColors.primary,
    this.minimoY,
    this.maximoY,
  });

  final List<PontoSerie> pontos;
  final String unidade;

  /// A cor da linha. Vem da fonte da grandeza (`AppColors.fonte`), para que
  /// dois gráficos empilhados — temperatura rosa, velocidade azul — se
  /// identifiquem sozinhos, sem legenda e sem ler o título de cada um.
  final Color cor;

  /// Fixar a escala é o que torna dois gráficos comparáveis.
  ///
  /// Bateria vai de 0 a 100 sempre. Sem isso, uma variação de 82% a 84% ocupa
  /// a altura inteira e parece um tombo — o gráfico estaria certo e a leitura,
  /// errada.
  final double? minimoY;
  final double? maximoY;

  @override
  State<GraficoSerie> createState() => _GraficoSerieState();
}

class _GraficoSerieState extends State<GraficoSerie> {
  /// O ponto embaixo do dedo, ou `null` quando ninguém está tocando. O ponto, e
  /// não o índice: a série se renova sozinha, e com o dedo na tela o índice
  /// passaria a ser de outro ponto, ou de nenhum.
  PontoSerie? _tocado;

  /// O ponto da série atual no instante [x], ou `null`. Logo depois de uma
  /// atualização, o gráfico ainda pode responder com um ponto que já saiu.
  PontoSerie? _pontoEm(double? x) {
    for (final ponto in widget.pontos) {
      if (ponto.instante.millisecondsSinceEpoch == x) return ponto;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final pontos = widget.pontos;
    final amostras = [
      for (final ponto in pontos)
        FlSpot(ponto.instante.millisecondsSinceEpoch.toDouble(), ponto.valor),
    ];

    final linha = _comLacunas(amostras);
    final sozinhos = _isolados(linha);

    final valores = pontos.map((p) => p.valor);
    final menor = widget.minimoY ?? (valores.reduce(_menor) - _folga(valores));
    final maior = widget.maximoY ?? (valores.reduce(_maior) + _folga(valores));
    final cor = widget.cor;
    // A ponta mais clara do degradê: a mesma cor puxada para o branco, e não
    // uma segunda cor — é o que mantém a linha reconhecível como "a rosa".
    final corClara = Color.lerp(cor, Colors.white, 0.3)!;

    return Column(
      children: [
        _Leitura(
          ponto: _tocado ?? pontos.last,
          unidade: widget.unidade,
          acompanhando: _tocado != null,
          cor: cor,
        ),
        _TiraEstatisticas(pontos: pontos, unidade: widget.unidade),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.small,
              AppSpacing.small,
              AppSpacing.large,
              AppSpacing.small,
            ),
            child: LineChart(
              LineChartData(
                minY: menor,
                maxY: maior,
                lineBarsData: [
                  LineChartBarData(
                    spots: linha,
                    gradient: LinearGradient(colors: [corClara, cor]),
                    barWidth: 2.5,
                    // Curva suave, e não reta entre pontos: os valores já são
                    // médias de uma faixa de tempo, então a linha entre duas
                    // médias é uma interpolação de qualquer jeito — e a curva
                    // mente menos sobre haver um degrau exatamente ali.
                    isCurved: true,
                    curveSmoothness: 0.2,
                    preventCurveOverShooting: true,
                    // Só o ponto sem vizinho ganha bolinha: sem linha para
                    // ligar, ele não apareceria.
                    dotData: FlDotData(
                      checkToShowDot: (ponto, _) => sozinhos.contains(ponto.x),
                      getDotPainter: (_, __, ___, ____) =>
                          FlDotCirclePainter(radius: 2.5, color: cor, strokeWidth: 0),
                    ),
                    belowBarData: BarAreaData(
                      show: true,
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          cor.withValues(alpha: 0.22),
                          cor.withValues(alpha: 0.0),
                        ],
                      ),
                    ),
                  ),
                ],
                gridData: FlGridData(
                  show: true,
                  drawVerticalLine: false,
                  getDrawingHorizontalLine: (_) =>
                      const FlLine(color: Colors.white10, strokeWidth: 1),
                ),
                borderData: FlBorderData(show: false),
                titlesData: FlTitlesData(
                  topTitles:
                      const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  rightTitles:
                      const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 44,
                      getTitlesWidget: (valor, meta) {
                        // O fl_chart também rotula as pontas, fora do passo
                        // ("66" colado no "65"); e com passo de 0,5 o rótulo
                        // inteiro repetia "3, 3, 2, 2" no eixo de segundos.
                        final passo = meta.appliedInterval;
                        final razao = valor / passo;
                        if ((razao - razao.roundToDouble()).abs() > 0.01) {
                          return const SizedBox.shrink();
                        }
                        return Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: Text(
                            valor.toStringAsFixed(passo < 1 ? 1 : 0),
                            style: const TextStyle(color: AppColors.textoApagado, fontSize: 10),
                            textAlign: TextAlign.right,
                          ),
                        );
                      },
                    ),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 28,
                      // Quatro marcas no eixo: mais que isso e os rótulos de
                      // hora encostam uns nos outros numa tela de celular.
                      interval: _intervaloDoEixo(amostras),
                      // O `fl_chart` desenha as marcas nos múltiplos do
                      // intervalo e, por cima, nas duas pontas. A da esquerda
                      // sai: ela caía a milímetros do primeiro múltiplo e as
                      // duas horas se sobrepunham ("1414:0048"). A da direita
                      // fica — é a hora mais recente, a que mais se lê.
                      minIncluded: false,
                      getTitlesWidget: (valor, meta) {
                        // Um múltiplo colado na ponta direita também sairia
                        // por cima da hora final; some quando está a menos de
                        // um décimo da janela dela.
                        final perto = (meta.max - valor).abs() < (meta.max - meta.min) * 0.1;
                        if (perto && valor != meta.max) return const SizedBox.shrink();
                        return Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            _marca(valor, meta.max - meta.min),
                            style: const TextStyle(color: AppColors.textoApagado, fontSize: 10),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                lineTouchData: LineTouchData(
                  // O balão flutuante sai de cena: quem mostra o valor agora é a
                  // leitura no topo. Deixá-lo ligado seria a mesma informação em
                  // dois lugares, um deles tapando a linha.
                  touchTooltipData: LineTouchTooltipData(
                    getTooltipItems: (tocados) =>
                        List<LineTooltipItem?>.filled(tocados.length, null),
                    getTooltipColor: (_) => Colors.transparent,
                  ),
                  // A linha vertical fina + um ponto pequeno: o suficiente para
                  // marcar onde o dedo está, sem o disco grosso do padrão.
                  getTouchedSpotIndicator: (barData, indices) => [
                    for (final _ in indices)
                      TouchedSpotIndicatorData(
                        const FlLine(color: Colors.white30, strokeWidth: 1),
                        FlDotData(
                          getDotPainter: (spot, __, ___, ____) =>
                              FlDotCirclePainter(
                            radius: 4,
                            color: corClara,
                            strokeColor: AppColors.background,
                            strokeWidth: 2,
                          ),
                        ),
                      ),
                  ],
                  touchCallback: (evento, resposta) {
                    final x = resposta?.lineBarSpots?.first.x;
                    // Ao soltar, a leitura volta para o último ponto — o estado
                    // de repouso é "o valor mais recente", não o último tocado.
                    final solto = !evento.isInterestedForInteractions;
                    setState(() => _tocado = solto ? null : _pontoEm(x));
                  },
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// A leitura no topo: o valor grande e a hora. Muda de rótulo conforme o dedo
/// arrasta; em repouso, mostra o ponto mais recente.
class _Leitura extends StatelessWidget {
  const _Leitura({
    required this.ponto,
    required this.unidade,
    required this.acompanhando,
    required this.cor,
  });

  final PontoSerie ponto;
  final String unidade;
  final bool acompanhando;
  final Color cor;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.large,
        AppSpacing.medium,
        AppSpacing.large,
        AppSpacing.small,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text(ponto.valor.toStringAsFixed(1), style: AppText.valor),
          const SizedBox(width: 4),
          Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: Text(unidade, style: AppText.unidade),
          ),
          const Spacer(),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                acompanhando ? 'no ponto tocado' : 'mais recente',
                style: const TextStyle(color: AppColors.textoApagado, fontSize: 11),
              ),
              const SizedBox(height: 2),
              Text(
                horaOuData(ponto.instante),
                style: TextStyle(
                  color: acompanhando ? cor : AppColors.textoFraco,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A leitura analítica do período: mínimo, média, máximo e variação.
///
/// É o que transforma o gráfico de "uma linha bonita" em análise: a linha
/// mostra a forma, os números embaixo respondem "quão quente chegou?", "qual
/// foi a média?", "quanto oscilou?". A variação é máximo − mínimo, o intervalo
/// que o valor percorreu na janela.
class _TiraEstatisticas extends StatelessWidget {
  const _TiraEstatisticas({required this.pontos, required this.unidade});

  final List<PontoSerie> pontos;
  final String unidade;

  @override
  Widget build(BuildContext context) {
    final valores = pontos.map((p) => p.valor);
    final minimo = valores.reduce(_menor);
    final maximo = valores.reduce(_maior);
    final media = valores.reduce((a, b) => a + b) / pontos.length;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.large,
        0,
        AppSpacing.large,
        AppSpacing.small,
      ),
      child: Row(
        children: [
          _Estatistica(rotulo: 'mín', valor: minimo, unidade: unidade),
          _Estatistica(rotulo: 'média', valor: media, unidade: unidade),
          _Estatistica(rotulo: 'máx', valor: maximo, unidade: unidade),
          _Estatistica(rotulo: 'variação', valor: maximo - minimo, unidade: unidade),
        ],
      ),
    );
  }
}

class _Estatistica extends StatelessWidget {
  const _Estatistica({
    required this.rotulo,
    required this.valor,
    required this.unidade,
  });

  final String rotulo;
  final double valor;
  final String unidade;

  @override
  Widget build(BuildContext context) {
    // Casas conforme a grandeza do número: sem elas, "média 66" e "média 66.4"
    // pareceriam iguais; com muitas, "1500.0 MHz" só faz ruído.
    final casas = valor.abs() >= 100 ? 0 : 1;
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(rotulo, style: const TextStyle(color: AppColors.textoApagado, fontSize: 10.5)),
          const SizedBox(height: 2),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Flexible(
                child: Text(
                  valor.toStringAsFixed(casas),
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.texto,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              if (unidade.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(left: 2),
                  child: Text(
                    unidade,
                    style: const TextStyle(color: AppColors.textoApagado, fontSize: 10.5),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

double _menor(double a, double b) => a < b ? a : b;
double _maior(double a, double b) => a > b ? a : b;

/// Margem acima e abaixo da linha, para ela não encostar na borda.
///
/// Proporcional à variação, com um mínimo: uma série constante teria folga
/// zero e a linha ficaria colada no meio, sem escala visível.
double _folga(Iterable<double> valores) {
  final amplitude = valores.reduce(_maior) - valores.reduce(_menor);
  return amplitude < 1 ? 1 : amplitude * 0.15;
}

/// A linha com um corte onde faltam dados.
///
/// A API devolve uma média por faixa de tempo e pula as vazias. Ligar os dois
/// lados desenharia valores para as horas em que o robô estava desligado. O
/// passo é a menor distância entre dois pontos.
List<FlSpot> _comLacunas(List<FlSpot> amostras) {
  if (amostras.length < 3) return amostras;
  var passo = double.infinity;
  for (var i = 1; i < amostras.length; i++) {
    passo = _menor(passo, amostras[i].x - amostras[i - 1].x);
  }
  return [
    for (var i = 0; i < amostras.length; i++) ...[
      if (i > 0 && amostras[i].x - amostras[i - 1].x > passo * 1.5) FlSpot.nullSpot,
      amostras[i],
    ],
  ];
}

/// O instante dos pontos sem vizinho nos dois lados.
Set<double> _isolados(List<FlSpot> linha) => {
  for (var i = 0; i < linha.length; i++)
    if (linha[i].isNotNull() &&
        (i == 0 || linha[i - 1].isNull()) &&
        (i == linha.length - 1 || linha[i + 1].isNull()))
      linha[i].x,
};

double? _intervaloDoEixo(List<FlSpot> amostras) {
  if (amostras.length < 2) return null;
  final duracao = amostras.last.x - amostras.first.x;
  return duracao <= 0 ? null : duracao / 4;
}

/// O rótulo do eixo: hora até um dia de janela; acima disso a mesma hora se
/// repete, e o que distingue as marcas é o dia.
String _marca(double valor, double janela) {
  final momento = DateTime.fromMillisecondsSinceEpoch(valor.toInt());
  return janela > const Duration(hours: 25).inMilliseconds ? diaMes(momento) : _hora(momento);
}

String _hora(DateTime momento) =>
    '${momento.hour.toString().padLeft(2, '0')}:${momento.minute.toString().padLeft(2, '0')}';

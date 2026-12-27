import 'package:flutter/material.dart';

import '../app/theme.dart';
import '../models/iaModo.dart';
import '../models/robotCommand.dart';
import '../services/robotConnection.dart';
import 'rotaSeguraScreen.dart';
import '../widgets/appCard.dart';
import '../widgets/brandGlow.dart';
import '../widgets/directionPad.dart';

/// SEGUNDA TELA DO APP: o controle do robo.
///
/// Ela e envolvida por um [ListenableBuilder] que escuta a [RobotConnection].
/// Sempre que a conexao muda de estado — inclusive quando cai sozinha — esta
/// tela se redesenha. E por isso que o indicador "Conectado / Desconectado"
/// agora fala a verdade.
class ControlScreen extends StatelessWidget {
  const ControlScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final robot = RobotConnection.instance;
    // Em tela baixa a legenda sai e as folgas encolhem: a altura vai para a
    // cruz, que precisa de botoes de pelo menos 48 px. As barras do Android ja
    // estao descontadas.
    final tela = MediaQuery.of(context);
    final baixa = tela.size.height - tela.padding.vertical < 720;

    return ListenableBuilder(
      listenable: robot,
      builder: (context, _) {
        return PopScope(
          // Sair da tela por qualquer caminho -- o botao daqui, o voltar do
          // Android, o gesto do iOS -- larga o robo. Sem isto o link ficava de
          // pe sem ninguem com o STOP na mao.
          onPopInvokedWithResult: (saiu, _) {
            if (saiu) robot.disconnect();
          },
          child: Scaffold(
            body: Stack(
              children: [
                const BrandGlow(alignment: Alignment(0, 0.35)),
                SafeArea(
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: AppSpacing.large,
                      vertical: baixa ? AppSpacing.small : 20,
                    ),
                    child: Column(
                      children: [
                        _TopBar(robot: robot),
                        SizedBox(height: baixa ? 12 : 20),
                        _StatusCard(robot: robot),
                        SizedBox(height: baixa ? 8 : 14),
                        _IaSwitchCard(robot: robot),
                        // Em celular baixo a cruz encolhe: sem isto a re ficava
                        // cortada embaixo. Rolar nao serve, porque o dedo que
                        // segura um botao arrastaria a tela.
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: AppSpacing.small,
                            ),
                            child: Center(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: DirectionPad(
                                  enabled: robot.isConnected,
                                  onPress: robot.send,
                                  onRelease: () =>
                                      robot.send(RobotCommand.stop),
                                ),
                              ),
                            ),
                          ),
                        ),
                        if (!baixa) ...[
                          const _CommandLegend(),
                          const SizedBox(height: AppSpacing.medium),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Barra superior: botao de desconectar, nome do robo e o selo da marca.
class _TopBar extends StatelessWidget {
  const _TopBar({required this.robot});

  final RobotConnection robot;

  @override
  Widget build(BuildContext context) {
    final connected = robot.isConnected;
    // As mesmas palavras e cores do [_StatusCard], logo abaixo.
    final (estado, cor) = switch (robot.status) {
      ConnectionStatus.connected => ('Conectado', AppColors.success),
      ConnectionStatus.connecting => ('Reconectando…', AppColors.atencao),
      ConnectionStatus.disconnected => ('Desconectado', Colors.redAccent),
    };

    return Row(
      children: [
        AppCard(
          // Volta para a tela de conexao, que continua viva por baixo; quem
          // desconecta e o PopScope da tela.
          onTap: () => Navigator.of(context).maybePop(),
          padding: const EdgeInsets.all(10),
          child: const Icon(
            Icons.bluetooth_disabled,
            color: Colors.redAccent,
            size: 20,
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                robot.deviceName ?? 'Robô',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Row(
                children: [
                  _StatusDot(connected: connected, cor: cor),
                  const SizedBox(width: 5),
                  // AnimatedDefaultTextStyle: a cor viaja de ciano a vermelho
                  // quando a conexao cai, em vez de trocar num quadro so.
                  // Com letra grande ele encolhe, em vez de passar por baixo do
                  // botao de rota.
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: AnimatedDefaultTextStyle(
                        duration: AppDurations.swap,
                        style: TextStyle(color: cor, fontSize: 12),
                        child: Text(estado),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(width: AppSpacing.small),
        AppCard(
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const RotaSeguraScreen()),
          ),
          padding: const EdgeInsets.all(10),
          child: const Icon(Icons.route_rounded, color: AppColors.primary, size: 20),
        ),
        const SizedBox(width: 14),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            gradient: AppColors.brandGradient,
            borderRadius: BorderRadius.circular(20),
          ),
          child: const Text(
            'ATLAS v2',
            style: TextStyle(
              // Escuro, e nao branco: este selo e pintado com o degrade da
              // marca, que agora e ciano claro nas duas pontas. Texto branco
              // em cima dele sumia.
              color: AppColors.onBrand,
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.5,
            ),
          ),
        ),
      ],
    );
  }
}

/// Cartao que mostra o ultimo comando enviado — ou o aviso de queda de conexao.
class _StatusCard extends StatelessWidget {
  const _StatusCard({required this.robot});

  final RobotConnection robot;

  @override
  Widget build(BuildContext context) {
    final connected = robot.isConnected;
    final reconectando = robot.status == ConnectionStatus.connecting;
    final motivo = robot.lastError;
    final isMoving = connected && robot.lastCommand != RobotCommand.stop;

    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Row(
            children: [
              IconBadge(
                icon: connected ? Icons.sports_esports : Icons.link_off,
                size: 40,
                color: connected ? AppColors.primary : Colors.redAccent,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Na queda, o motivo embaixo ocupa o lugar deste rotulo: a tela
                    // nao tem altura sobrando em celular pequeno.
                    if (connected) ...[
                      const Text(
                        'STATUS ATUAL',
                        style: TextStyle(
                          color: Colors.white38,
                          fontSize: 10,
                          letterSpacing: 1.5,
                        ),
                      ),
                      const SizedBox(height: 2),
                    ],
                    // O rotulo muda a cada toque na cruz. Trocar o texto seco
                    // fazia a linha "piscar"; com o switcher ele se dissolve.
                    // Numa linha so: a segunda tiraria altura da cruz.
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: AnimatedSwitcher(
                        duration: AppDurations.press,
                        child: Text(
                          connected
                              ? robot.lastCommand.label
                              : reconectando
                                  ? 'RECONECTANDO…'
                                  : 'CONEXÃO PERDIDA',
                          // A key e o proprio texto: sem ela o switcher acha que e
                          // o mesmo widget e nao anima a troca.
                          key: ValueKey(
                            connected ? robot.lastCommand : robot.status,
                          ),
                          style: TextStyle(
                            color: reconectando
                                ? AppColors.atencao
                                : !connected
                                ? Colors.redAccent
                                : isMoving
                                    ? AppColors.primary
                                    : Colors.white54,
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1,
                          ),
                        ),
                      ),
                    ),
                    if (!connected && motivo != null)
                      Text(
                        motivo,
                        style: const TextStyle(color: AppColors.textoFraco, fontSize: 12),
                      ),
                  ],
                ),
              ),
            ],
          ),
          // Embaixo, e nao ao lado: com letra grande o titulo nao caberia.
          // Sem motivo foi a pessoa que saiu, e a tela ja esta fechando.
          if (!connected && !reconectando && motivo != null)
            TextButton(
              onPressed: robot.reconectar,
              style: TextButton.styleFrom(foregroundColor: AppColors.primary),
              child: const Text('Reconectar'),
            ),
        ],
      ),
    );
  }
}

/// Switch entre a IA local (modelo no proprio robo) e a de nuvem (modelo na
/// rede). A escolha vale mesmo desconectado: fica guardada e vai ao robo na
/// proxima conexao. Ver [IaModo] e `core/controle.py` no RobotEye.
class _IaSwitchCard extends StatelessWidget {
  const _IaSwitchCard({required this.robot});

  final RobotConnection robot;

  @override
  Widget build(BuildContext context) {
    // Sem nenhum Icon aqui, de proposito: manter o card livre de glyphs novos
    // na fonte para o switch chegar por patch OTA (ver iaModo.dart).
    final naNuvem = robot.iaModo == IaModo.nuvem;

    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'INTELIGÊNCIA',
            style: TextStyle(
              color: Colors.white38,
              fontSize: 10,
              letterSpacing: 1.5,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _RotuloIa(texto: IaModo.local.label, ativo: !naNuvem),
              Switch(
                value: naNuvem,
                onChanged: (nuvem) =>
                    robot.setIaModo(nuvem ? IaModo.nuvem : IaModo.local),
                activeThumbColor: AppColors.primary,
              ),
              _RotuloIa(texto: IaModo.nuvem.label, ativo: naNuvem),
            ],
          ),
          const SizedBox(height: 8),
          // A descricao muda com a escolha; o switcher dissolve o texto em vez
          // de troca-lo seco.
          AnimatedSwitcher(
            duration: AppDurations.press,
            child: Text(
              robot.iaModo.descricao,
              key: ValueKey(robot.iaModo),
              style: const TextStyle(color: Colors.white38, fontSize: 11),
            ),
          ),
        ],
      ),
    );
  }
}

/// Um dos dois rotulos ("IA Local" / "IA Nuvem") ao lado do interruptor. O
/// lado ativo acende; o outro fica apagado.
class _RotuloIa extends StatelessWidget {
  const _RotuloIa({required this.texto, required this.ativo});

  final String texto;
  final bool ativo;

  @override
  Widget build(BuildContext context) {
    return Flexible(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: AnimatedDefaultTextStyle(
          duration: AppDurations.swap,
          style: TextStyle(
            color: ativo ? AppColors.primary : Colors.white38,
            fontSize: 12,
            fontWeight: ativo ? FontWeight.w700 : FontWeight.w500,
          ),
          child: Text(texto),
        ),
      ),
    );
  }
}

/// Rodape com a tabela "letra -> movimento". Serve de referencia rapida para
/// quem for mexer no lado do robo.
class _CommandLegend extends StatelessWidget {
  const _CommandLegend();

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.all(14),
      borderColor: Colors.white.withValues(alpha: 0.05),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        // A legenda e montada a partir do proprio enum: adicionou um comando
        // novo em RobotCommand, ele aparece aqui sozinho.
        children: RobotCommand.values.map((command) {
          // Expanded divide a largura em partes iguais: assim a legenda nunca
          // "estoura" a tela, mesmo num celular estreito.
          return Expanded(
            child: Column(
              children: [
                Icon(command.icon, color: Colors.white30, size: 18),
                const SizedBox(height: 2),
                Text(
                  command.code,
                  style: const TextStyle(
                    color: AppColors.primary,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    command.label,
                    style: const TextStyle(color: Colors.white24, fontSize: 9),
                  ),
                ),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }
}

/// O pontinho ao lado de "Conectado".
///
/// Quando conectado ele respira devagar; caido, fica parado. Um
/// ponto que pulsa diz "o link esta vivo agora" -- um ponto ciano parado
/// poderia ser so uma tela congelada.
class _StatusDot extends StatefulWidget {
  const _StatusDot({required this.connected, required this.cor});

  final bool connected;
  final Color cor;

  @override
  State<_StatusDot> createState() => _StatusDotState();
}

class _StatusDotState extends State<_StatusDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  @override
  void initState() {
    super.initState();
    if (widget.connected) _controller.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(_StatusDot old) {
    super.didUpdateWidget(old);
    if (widget.connected == old.connected) return;
    if (widget.connected) {
      _controller.repeat(reverse: true);
    } else {
      // Volta ao brilho cheio antes de parar: congelar no meio do ciclo
      // deixaria o ponto vermelho apagado pela metade.
      _controller.animateTo(0, duration: AppDurations.swap);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.cor;

    return AnimatedBuilder(
      animation: _controller,
      builder: (_, __) {
        // O halo cresce e some junto com o ciclo.
        final t = _controller.value;
        return Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: color.withValues(alpha: 0.5 * (1 - t)),
                blurRadius: 4 + 6 * t,
                spreadRadius: 1 + 2 * t,
              ),
            ],
          ),
        );
      },
    );
  }
}

import 'package:flutter_test/flutter_test.dart';
import 'package:robot_controller/services/atualizacao.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart';

class _Updater extends Fake implements ShorebirdUpdater {
  _Updater(this.checar);

  final Future<UpdateStatus> Function() checar;

  @override
  bool get isAvailable => true;

  @override
  Future<Patch?> readCurrentPatch() async => const Patch(number: 3);

  @override
  Future<UpdateStatus> checkForUpdate({UpdateTrack? track}) => checar();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('sem resposta do servidor, não diz que está atualizada', () async {
    final servico = AtualizacaoService(updater: _Updater(() async => throw Exception('sem rede')));
    await servico.verificar();
    expect(servico.estado, EstadoAtualizacao.desconhecido);
  });

  test('servidor confirmou: atualizada', () async {
    final servico = AtualizacaoService(updater: _Updater(() async => UpdateStatus.upToDate));
    await servico.verificar();
    expect(servico.estado, EstadoAtualizacao.atualizada);
  });
}

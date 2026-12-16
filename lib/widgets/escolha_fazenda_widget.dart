import 'package:flutter/material.dart';

import '../utils/estilo_app.dart';

/// Escolha da fazenda no início das telas (Resumo Diário, Chuva, Mapa de
/// Gado): "Olá <primeiro nome>!" e "Selecione uma Fazenda!" fixos no topo e
/// as fazendas como botões grandes, que rolam (um toque escolhe). Fundo
/// azul bem claro, o mesmo da tarja. Usado só com mais de uma fazenda: com
/// uma só, a tela já começa com ela escolhida.
///
/// Ocupa o espaço que sobrar (pôr dentro de um Column/Expanded).
class EscolhaFazendaWidget extends StatelessWidget {
  /// Fazendas da conta, como vêm de `userFazendas` (mapas com id e nome).
  final List<dynamic> fazendas;

  /// Nome do usuário (`userName`); só o primeiro nome aparece.
  final String? nomeUsuario;

  /// Id da fazenda tocada (como texto, igual ao `id` da lista).
  final ValueChanged<String> onEscolher;

  const EscolhaFazendaWidget({
    super.key,
    required this.fazendas,
    required this.nomeUsuario,
    required this.onEscolher,
  });

  /// Azul a 10% sobre o branco (o mesmo da tarja das telas).
  static final fundo = Color.alphaBlend(
    Colors.blue.withValues(alpha: 0.1),
    Colors.white,
  );

  static TextStyle _textoMedio(double tamanho, Color cor) => TextStyle(
    fontSize: tamanho,
    color: cor,
    shadows: [Shadow(color: cor, offset: const Offset(0.3, 0))],
  );

  static TextStyle _negrito(double tamanho, Color cor) => TextStyle(
    fontFamily: 'FuturaStdMedium',
    fontSize: tamanho,
    color: cor,
    shadows: [Shadow(color: cor, offset: const Offset(0.4, 0))],
  );

  @override
  Widget build(BuildContext context) {
    final primeiroNome = (nomeUsuario ?? '').trim().split(RegExp(r'\s+')).first;
    return Container(
      color: fundo,
      child: Column(
        children: [
          // saudação e pergunta fixas no topo; só os botões rolam
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(24, 28, 24, 0),
            child: Text.rich(
              TextSpan(
                style: _textoMedio(20, EstiloApp.azulBarra),
                children: [
                  const TextSpan(text: 'Olá '),
                  TextSpan(
                    text: primeiroNome,
                    style: _negrito(20, EstiloApp.azulBarra),
                  ),
                  const TextSpan(text: '!'),
                ],
              ),
            ),
          ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(24, 6, 24, 14),
            child: Text(
              'Selecione uma Fazenda!',
              style: _textoMedio(18, EstiloApp.azulBarra),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.only(top: 4, bottom: 24),
              children: [
                for (final f in fazendas)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                    child: Material(
                      color: Colors.white,
                      elevation: 1,
                      borderRadius: BorderRadius.circular(10),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => onEscolher((f as Map)['id'].toString()),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 16,
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.home_work_outlined,
                                color: EstiloApp.azulIcone,
                                size: 26,
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Text(
                                  '${(f as Map)['nome']}'.toUpperCase(),
                                  style: _negrito(14, EstiloApp.azulBarra),
                                ),
                              ),
                              const Icon(
                                Icons.chevron_right,
                                color: EstiloApp.azulIcone,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

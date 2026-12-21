import 'package:flutter/material.dart';

import '../repositories/chuva_repository.dart';
import '../utils/estilo_app.dart';

/// Modal "Chuvas Registradas" da tela de Chuva: os dias de chuva de um mês
/// (data, dia da semana e volume), com as setas ‹ › para trocar de mês e o
/// toque no "Mês / Ano" para pular direto (lista dentro do próprio modal).
///
/// Lê só do aparelho (chuva_cache, os últimos anos já baixados) — funciona
/// sem internet. O registro feito sem internet e ainda não enviado aparece
/// com a nuvem.
///
/// Com [podeCorrigir], tocar num dia fecha o modal devolvendo a data e o
/// volume, que vão para o "Registrar Precipitação" para corrigir (o Gravar
/// de sempre: grava no aparelho e sobe quando tiver internet).
class ChuvasRegistradasModal extends StatefulWidget {
  final String bd;
  final String fazendaId;
  final String nomeFazenda;
  final DateTime mesInicial;
  final bool podeCorrigir;

  const ChuvasRegistradasModal({
    super.key,
    required this.bd,
    required this.fazendaId,
    required this.nomeFazenda,
    required this.mesInicial,
    this.podeCorrigir = true,
  });

  @override
  State<ChuvasRegistradasModal> createState() => _ChuvasRegistradasModalState();
}

class _ChuvasRegistradasModalState extends State<ChuvasRegistradasModal> {
  static const _meses = [
    'Janeiro',
    'Fevereiro',
    'Março',
    'Abril',
    'Maio',
    'Junho',
    'Julho',
    'Agosto',
    'Setembro',
    'Outubro',
    'Novembro',
    'Dezembro',
  ];
  static const _mesesAbrev = [
    'Jan',
    'Fev',
    'Mar',
    'Abr',
    'Mai',
    'Jun',
    'Jul',
    'Ago',
    'Set',
    'Out',
    'Nov',
    'Dez',
  ];
  static const _semana = [
    'Segunda-feira',
    'Terça-feira',
    'Quarta-feira',
    'Quinta-feira',
    'Sexta-feira',
    'Sábado',
    'Domingo',
  ];
  static const _azul = EstiloApp.azulBarra;

  late int _ano;
  late int _mes;
  List<Map<String, Object?>>? _linhas;

  /// Escolha rápida de mês/ano aberta (no lugar da lista).
  bool _escolhendo = false;
  late int _anoEscolha;

  static final _hoje = DateTime.now();

  /// Mesmo limite do calendário da Chuva (10 anos para trás).
  static final _anoMinimo = DateTime.now().year - 10;

  @override
  void initState() {
    super.initState();
    _ano = widget.mesInicial.year;
    _mes = widget.mesInicial.month;
    _anoEscolha = _ano;
    _carregar();
  }

  Future<void> _carregar() async {
    setState(() => _linhas = null);
    final ano = _ano;
    final mes = _mes;
    final linhas = await ChuvaRepository.instance.chuvasDoMes(
      bd: widget.bd,
      fazendaId: widget.fazendaId,
      ano: ano,
      mes: mes,
    );
    // trocou de mês no meio da leitura: vale só a última
    if (!mounted || ano != _ano || mes != _mes) return;
    setState(() => _linhas = linhas);
  }

  bool get _ehMesAtual => _ano == _hoje.year && _mes == _hoje.month;
  bool get _ehMesMinimo => _ano == _anoMinimo && _mes == 1;

  void _trocarMes(int delta) {
    var mes = _mes + delta;
    var ano = _ano;
    if (mes < 1) {
      mes = 12;
      ano--;
    } else if (mes > 12) {
      mes = 1;
      ano++;
    }
    setState(() {
      _mes = mes;
      _ano = ano;
    });
    _carregar();
  }

  void _irPara(int ano, int mes) {
    setState(() {
      _ano = ano;
      _mes = mes;
      _escolhendo = false;
    });
    _carregar();
  }

  static String _doisDigitos(int n) => n.toString().padLeft(2, '0');

  static DateTime? _lerData(Object? v) => DateTime.tryParse('${v ?? ''}');

  static double _lerVolume(Object? v) =>
      v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;

  static String _mm(double v) => v == v.roundToDouble()
      ? v.toStringAsFixed(0)
      : v.toStringAsFixed(1).replaceAll('.', ',');

  /// ‹ Mês / Ano › — o meio abre (ou fecha) a escolha rápida.
  Widget _navegacao() {
    Widget seta(IconData icone, VoidCallback? aoTocar) => IconButton(
      onPressed: aoTocar,
      icon: Icon(icone),
      color: _azul,
      disabledColor: Colors.grey[400],
      iconSize: 28,
    );
    return Row(
      children: [
        seta(
          Icons.chevron_left,
          _escolhendo || _ehMesMinimo ? null : () => _trocarMes(-1),
        ),
        Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => setState(() {
              _escolhendo = !_escolhendo;
              _anoEscolha = _ano;
            }),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Flexible(
                    child: Text(
                      '${_meses[_mes - 1]} / $_ano',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: _azul,
                      ),
                    ),
                  ),
                  Icon(
                    _escolhendo ? Icons.arrow_drop_up : Icons.arrow_drop_down,
                    color: _azul,
                  ),
                ],
              ),
            ),
          ),
        ),
        seta(
          Icons.chevron_right,
          _escolhendo || _ehMesAtual ? null : () => _trocarMes(1),
        ),
      ],
    );
  }

  /// Escolha rápida: ‹ ano › e os 12 meses (futuros desativados).
  Widget _escolhaMesAno() {
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                onPressed: _anoEscolha <= _anoMinimo
                    ? null
                    : () => setState(() => _anoEscolha--),
                icon: const Icon(Icons.chevron_left),
                color: _azul,
                disabledColor: Colors.grey[400],
              ),
              Text(
                '$_anoEscolha',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: _azul,
                ),
              ),
              IconButton(
                onPressed: _anoEscolha >= _hoje.year
                    ? null
                    : () => setState(() => _anoEscolha++),
                icon: const Icon(Icons.chevron_right),
                color: _azul,
                disabledColor: Colors.grey[400],
              ),
            ],
          ),
          GridView.count(
            crossAxisCount: 4,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 6,
            crossAxisSpacing: 6,
            childAspectRatio: 1.8,
            children: [
              for (var m = 1; m <= 12; m++)
                Builder(
                  builder: (_) {
                    final futuro = _anoEscolha == _hoje.year && m > _hoje.month;
                    final escolhido = _anoEscolha == _ano && m == _mes;
                    return InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: futuro ? null : () => _irPara(_anoEscolha, m),
                      child: Container(
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: escolhido
                              ? const Color(0xFFD6E8FA)
                              : const Color(0xFFF5F7FA),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          _mesesAbrev[m - 1],
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: escolhido
                                ? FontWeight.bold
                                : FontWeight.normal,
                            color: futuro ? Colors.grey[400] : _azul,
                          ),
                        ),
                      ),
                    );
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }

  /// Lista do mês: Data (com o dia da semana) | mm, e o total embaixo;
  /// só os registros rolam.
  Widget _lista() {
    final linhas = _linhas;
    if (linhas == null) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 30),
        child: Center(
          child: CircularProgressIndicator(color: _azul, strokeWidth: 3),
        ),
      );
    }
    if (linhas.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 30),
        child: Center(
          child: Text(
            'Nenhuma chuva registrada neste mês.',
            style: TextStyle(
              color: Colors.grey[600],
              fontStyle: FontStyle.italic,
            ),
          ),
        ),
      );
    }
    const cabecalho = TextStyle(
      fontSize: 12,
      color: Colors.grey,
      fontWeight: FontWeight.w600,
    );
    const valor = TextStyle(fontSize: 14, color: Color(0xFF333333));
    var total = 0.0;
    var dias = 0;
    final itens = <Widget>[];
    for (final l in linhas) {
      final data = _lerData(l['data']);
      if (data == null) continue;
      final volume = _lerVolume(l['volume']);
      total += volume;
      // mesma conta dos gráficos: dia de chuva é o que tem volume > 0
      if (volume > 0) dias++;
      final pendente = '${l['sincronizado']}' == '0';
      itens.add(
        InkWell(
          onTap: widget.podeCorrigir
              ? () => Navigator.pop(context, (data: data, volume: volume))
              : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
            child: Row(
              children: [
                Text(
                  '${_doisDigitos(data.day)}/${_doisDigitos(data.month)}/'
                  '${data.year}',
                  maxLines: 1,
                  softWrap: false,
                  style: valor.copyWith(fontWeight: FontWeight.bold),
                ),
                // dia da semana menor e afastado da data
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    _semana[data.weekday - 1],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: valor.copyWith(
                      fontSize: 12,
                      color: Colors.grey[700],
                    ),
                  ),
                ),
                // feito sem internet, ainda não foi para o servidor
                if (pendente)
                  const Padding(
                    padding: EdgeInsets.only(right: 4),
                    child: Icon(
                      Icons.cloud_upload_outlined,
                      size: 16,
                      color: Colors.orange,
                    ),
                  ),
                SizedBox(
                  width: 52,
                  child: Text(
                    _mm(volume),
                    textAlign: TextAlign.right,
                    style: valor.copyWith(fontWeight: FontWeight.bold),
                  ),
                ),
                if (widget.podeCorrigir)
                  const Padding(
                    padding: EdgeInsets.only(left: 6),
                    child: Icon(
                      Icons.edit,
                      size: 16,
                      color: EstiloApp.azulPrimario,
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
      itens.add(Divider(height: 1, color: Colors.grey[200]));
    }
    final temPendente = linhas.any((l) => '${l['sincronizado']}' == '0');
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 10, 6, 6),
            child: Row(
              children: [
                const Expanded(child: Text('Data', style: cabecalho)),
                const SizedBox(
                  width: 52,
                  child: Text(
                    'mm',
                    textAlign: TextAlign.right,
                    style: cabecalho,
                  ),
                ),
                if (widget.podeCorrigir) const SizedBox(width: 22),
              ],
            ),
          ),
          Divider(height: 1, color: Colors.grey[300]),
          // só os registros rolam: o cabeçalho (acima) e o total (abaixo)
          // ficam parados
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: itens,
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(6, 10, 6, 10),
            decoration: const BoxDecoration(
              color: Color(0xFFF5F7FA),
              borderRadius: BorderRadius.vertical(bottom: Radius.circular(10)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Total: $dias ${dias == 1 ? 'dia' : 'dias'} de chuva',
                    style: valor.copyWith(fontWeight: FontWeight.bold),
                  ),
                ),
                Text(
                  '${_mm(total)} mm',
                  style: valor.copyWith(
                    fontWeight: FontWeight.bold,
                    color: _azul,
                  ),
                ),
                if (widget.podeCorrigir) const SizedBox(width: 22),
              ],
            ),
          ),
          if (temPendente)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 2),
              child: Row(
                children: [
                  const Icon(
                    Icons.cloud_upload_outlined,
                    size: 14,
                    color: Colors.orange,
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      'Ainda não enviado ao servidor (vai quando tiver internet).',
                      style: TextStyle(fontSize: 11, color: Colors.grey[600]),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.fromLTRB(16, 72, 16, 24),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // folga em cima e à direita: o (x) fica inteiro dentro da área
          // que aceita toque (antes só um quarto dele respondia)
          Padding(
            padding: const EdgeInsets.only(top: 10, right: 10),
            child: Container(
              decoration: BoxDecoration(
                color: Colors.grey[200],
                borderRadius: BorderRadius.circular(12),
              ),
              // título, fazenda e mês parados; só a lista rola (ver _lista)
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 16, 12, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'Chuvas Registradas',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w900,
                        color: _azul,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      widget.nomeFazenda,
                      style: TextStyle(fontSize: 12, color: Colors.grey[700]),
                    ),
                    const SizedBox(height: 6),
                    _navegacao(),
                    const SizedBox(height: 6),
                    Flexible(
                      child: _escolhendo
                          ? SingleChildScrollView(child: _escolhaMesAno())
                          : _lista(),
                    ),
                  ],
                ),
              ),
            ),
          ),
          // (x) no canto: fecha sem mudar nada
          Positioned(
            top: 0,
            right: 0,
            child: Material(
              color: _azul,
              shape: const CircleBorder(
                side: BorderSide(color: Colors.white, width: 2),
              ),
              elevation: 3,
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: () => Navigator.pop(context),
                child: const Padding(
                  padding: EdgeInsets.all(6),
                  child: Icon(Icons.close, color: Colors.white, size: 22),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

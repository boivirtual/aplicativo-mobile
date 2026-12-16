import 'package:flutter/material.dart';
import '../utils/calendario_pt_br.dart';
import '../utils/estilo_app.dart';
import 'package:flutter/services.dart';

import '../data/daos/mapa_gado_dao.dart';
import '../services/mapa_gado_sync_service.dart';
import '../utils/app_alert.dart';
import '../widgets/campo_da_vez_widget.dart';
import '../widgets/campo_topo_widget.dart';
import '../widgets/seletor_campo_widget.dart';
import 'composicao_descricao_lote_screen.dart' show perguntarSimNao;

/// "Nutrição" — botão Nutrição da tela do pasto, igual ao
/// modal do web (form_mapa_gados_movimentacao.php): Situação do Cocho,
/// Data, Produto, Quantidade, Und, "Confirmar" e a tabela das
/// nutrições do pasto na data, com a lixeira.
///
/// Funciona offline: as listas e as nutrições recentes vêm do cache local;
/// incluir/excluir aparecem na tabela na hora e entram na fila do mapa
/// (mesma regra de gravar_nutricao.php, repetida no servidor quando a fila
/// é enviada). Com internet, ao trocar a data a tabela é buscada no
/// servidor.
class NutricaoPastoModal extends StatefulWidget {
  final String bd;
  final int fazendaId;
  final String nomeFazenda;
  final int pastoId;
  final String nomePasto;

  /// Animais ativos no pasto (vai para "Qtd Animais" da nutrição).
  final int totalAnimais;
  final String? usuario;

  const NutricaoPastoModal({
    super.key,
    required this.bd,
    required this.fazendaId,
    required this.nomeFazenda,
    required this.pastoId,
    required this.nomePasto,
    required this.totalAnimais,
    required this.usuario,
  });

  @override
  State<NutricaoPastoModal> createState() => _NutricaoPastoModalState();
}

class _NutricaoPastoModalState extends State<NutricaoPastoModal> {
  static const _azulTitulo = Color(0xFF18385F);
  static const _verde = Color(0xFF4CAF50);
  static const _azulVoltar = Color(0xFF4BBAEB);
  static final Color _corRotulo = Colors.blueGrey.shade800;

  final _qtdController = TextEditingController();

  List<MapEntry<int, String>> _cochos = [];
  List<Map<String, dynamic>> _produtos = [];
  List<Map<String, Object?>> _itens = [];

  int? _cocho;
  int? _produto;
  DateTime _data = _hoje();
  bool _gravando = false;

  /// Hoje — ou, aberto pelo Resumo Diário, o dia do resumo (hoje ou ontem):
  /// é a data do registro e o limite das datas da tela.
  static DateTime _hoje() {
    final resumo = MapaGadoSyncService.instance.diaResumo;
    if (resumo != null) return resumo;
    final a = DateTime.now();
    return DateTime(a.year, a.month, a.day);
  }

  static String _br(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/'
      '${d.month.toString().padLeft(2, '0')}/${d.year}';

  static String _iso(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  /// 1234.5 -> "1.234,50" (number_format(x, 2, ",", ".") do web).
  static String _decimal(num valor) {
    final fixo = valor.abs().toStringAsFixed(2).split('.');
    final inteiro = fixo[0].replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (_) => '.',
    );
    return '${valor < 0 ? '-' : ''}$inteiro,${fixo[1]}';
  }

  String get _unidade {
    final p = _produtos.where((p) => p['id'] == _produto).firstOrNull;
    return (p?['unidade'] ?? '').toString();
  }

  @override
  void initState() {
    super.initState();
    // A fila enviou algo (ex: a inclusão ganhou o id do servidor): relê.
    MapaGadoSyncService.instance.versaoFila.addListener(_lerItens);
    _carregar();
  }

  @override
  void dispose() {
    MapaGadoSyncService.instance.versaoFila.removeListener(_lerItens);
    _qtdController.dispose();
    super.dispose();
  }

  Future<void> _carregar() async {
    final dao = MapaGadoDao.instance;
    final cochos = await dao.scoresCocho(widget.bd);
    final produtos = await dao.produtosNutricao(widget.bd);
    if (!mounted) return;
    setState(() {
      _cochos = cochos;
      _produtos = produtos;
    });
    await _lerNutricao();
  }

  Future<void> _lerItens() async {
    final itens = await MapaGadoDao.instance.nutricoesDoPasto(
      widget.bd,
      widget.pastoId,
      _iso(_data),
    );
    if (mounted) setState(() => _itens = itens);
  }

  /// lerNutricao() do web: a tabela da data escolhida. Mostra o que está
  /// no aparelho e, com internet, confere no servidor.
  Future<void> _lerNutricao() async {
    await _lerItens();
    final data = _data;
    final ok = await MapaGadoSyncService.instance.buscarNutricoesDoDia(
      bd: widget.bd,
      fazenda: widget.fazendaId,
      pasto: widget.pastoId,
      data: _iso(data),
    );
    if (ok && mounted && data == _data) await _lerItens();
  }

  Future<void> _escolherData() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final d = await showDatePicker(
      context: context,
      initialDate: _data,
      firstDate: DateTime(2000),
      lastDate: _hoje(), // a data não pode ser maior que a data atual
      helpText: 'Data',
      builder: calendarioPtBr,
    );
    if (d == null || !mounted) return;
    setState(() {
      _data = d;
      _mexeu('data');
    });
    await _lerNutricao();
  }

  Future<void> _confirmarInclusao() async {
    if (_gravando) return;
    FocusManager.instance.primaryFocus?.unfocus();

    final quantidade = double.tryParse(
      _qtdController.text.trim().replaceAll(',', '.'),
    );
    final cocho = _cocho;
    final produto = _produtos.where((p) => p['id'] == _produto).firstOrNull;
    // um campo por vez, na ordem da digitação: a mensagem fala do campo e
    // ele fica com a borda vermelha
    final falta = cocho == null
        ? ('cocho', 'Selecione a Situação do Cocho!')
        : _data.isAfter(_hoje())
        ? ('data', 'A Data não pode ser maior que a data atual!')
        : produto == null
        ? ('produto', 'Selecione a Mistura p/ Nutrição!')
        : quantidade == null || quantidade <= 0
        ? ('qtde', 'Informe a Qtde!')
        : _unidade.isEmpty
        ? ('und', 'A Mistura escolhida não tem a Unidade no cadastro!')
        : null;
    if (falta != null) {
      setState(() => _campoErro = falta.$1);
      await AppAlert.erro(context, falta.$2);
      return;
    }
    if (cocho == null || produto == null || quantidade == null) return;
    setState(() => _campoErro = null);

    setState(() => _gravando = true);
    try {
      await MapaGadoSyncService.instance.incluirNutricao(
        bd: widget.bd,
        fazenda: widget.fazendaId,
        pasto: widget.pastoId,
        data: _iso(_data),
        produto: produto['id'] as int,
        produtoDescricao: (produto['descricao'] ?? '').toString(),
        unidade: _unidade,
        quantidade: quantidade,
        qtdAnimais: widget.totalAnimais,
        cocho: cocho,
        usuario: widget.usuario,
      );
      if (!mounted) return;
      await AppAlert.sucesso(context, 'Registro gravado com sucesso.');
      if (!mounted) return;
      // fecharNutricao() do web: limpa os campos (a data fica).
      setState(() {
        _cocho = null;
        _produto = null;
        _qtdController.clear();
      });
      await _lerItens();
    } finally {
      if (mounted) setState(() => _gravando = false);
    }
  }

  Future<void> _excluir(Map<String, Object?> item) async {
    final ok = await perguntarSimNao(
      context,
      titulo: 'Mapa de Gado - Nutrição',
      mensagem: 'Tem certeza que deseja enviar o registro para a lixeira?',
    );
    if (!ok || !mounted) return;
    await MapaGadoSyncService.instance.excluirNutricao(
      bd: widget.bd,
      chave: (item['chave'] ?? '').toString(),
      id: (item['id'] as int?) ?? 0,
      usuario: widget.usuario,
    );
    if (!mounted) return;
    await _lerItens();
    if (!mounted) return;
    await AppAlert.sucesso(context, 'Registro excluido com sucesso.');
  }

  // ---------------------------------------------------------------------
  // Layout — padrão dos modais do aplicativo (Morte, Composição do Lote)
  // ---------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.viewInsetsOf(context).bottom == 0) {
      _campoDaVez = _campoDaVezAgora;
    }
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 24),
      child: SingleChildScrollView(
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.grey[200],
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Nutrição',
                textAlign: TextAlign.center,
                style: EstiloApp.negrito(18, _azulTitulo),
              ),
              const SizedBox(height: 10),
              _tarja(),
              const SizedBox(height: 10),
              // Linha 1: Situação do Cocho | Data
              Row(
                children: [
                  Expanded(
                    flex: 5,
                    child: _vermelho(
                      'cocho',
                      SeletorCampoWidget<int>(
                        rotulo: '* Situação Cocho',
                        altura: _alturaCampo,
                        destaque: true,
                        corRotulo: _corRotulo,
                        valor: _cocho,
                        opcoes: _cochos,
                        onChanged: (v) => setState(() {
                          _cocho = v;
                          _mexeu('cocho');
                        }),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(flex: 4, child: _vermelho('data', _campoData())),
                ],
              ),
              const SizedBox(height: 8),
              // Linha 2: Produto (mesma largura da Situação) | Qtde | Und
              Row(
                children: [
                  Expanded(
                    flex: 5,
                    child: _vermelho(
                      'produto',
                      SeletorCampoWidget<int>(
                        rotulo: '* Mistura p/ Nutrição',
                        altura: _alturaCampo,
                        destaque: true,
                        corRotulo: _corRotulo,
                        valor: _produto,
                        opcoes: [
                          for (final p in _produtos)
                            MapEntry(p['id'] as int, p['descricao'].toString()),
                        ],
                        onChanged: (v) => setState(() {
                          _produto = v;
                          _mexeu('produto');
                          _mexeu('und');
                        }),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 4,
                    child: Row(
                      children: [
                        Expanded(
                          flex: 11,
                          child: _vermelho('qtde', _campoQtde()),
                        ),
                        const SizedBox(width: 6),
                        // Und vem do produto — não é digitável.
                        Expanded(
                          flex: 8,
                          child: _vermelho('und', _campoFixo('Und', _unidade)),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    flex: 5,
                    child: _botao('Confirmar', _verde, _confirmarInclusao),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 3,
                    child: _botao(
                      'Voltar',
                      _azulVoltar,
                      () => Navigator.pop(context),
                    ),
                  ),
                ],
              ),
              if (_itens.isNotEmpty) ...[const SizedBox(height: 12), _tabela()],
            ],
          ),
        ),
      ),
    );
  }

  /// Fazenda e pasto na mesma linha (a fonte encolhe um pouco se o nome for
  /// comprido).
  Widget _tarja() => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
    decoration: BoxDecoration(
      color: Colors.blue.withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(8),
    ),
    child: FittedBox(
      fit: BoxFit.scaleDown,
      // nome do pasto em negrito
      child: EstiloApp.textoTarjaPasto(widget.nomeFazenda, widget.nomePasto),
    ),
  );

  /// Campo da mensagem de falta (cocho, data, produto, qtde, und): fica com a
  /// borda vermelha até ser mexido.
  String? _campoErro;

  /// "Campo da vez" (borda azul): o próximo campo obrigatório vazio, na
  /// ordem da digitação. Com o teclado aberto fica parado (não pula enquanto
  /// digita a Qtde); ao fechar, vai para o próximo.
  String? _campoDaVez;

  String? get _campoDaVezAgora => _cocho == null
      ? 'cocho'
      : _produto == null
      ? 'produto'
      : (double.tryParse(_qtdController.text.trim().replaceAll(',', '.')) ??
                0) <=
            0
      ? 'qtde'
      : null;

  /// Borda vermelha (2 px, como no Resumo Diário) no campo da mensagem; senão
  /// a azul do campo da vez.
  Widget _vermelho(String campo, Widget filho) => _campoErro != campo
      ? CampoDaVez(ativo: _campoDaVez == campo, child: filho)
      : DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFFE53935), width: 2),
          ),
          child: filho,
        );

  /// Mexeu no campo: a borda vermelha dele sai.
  void _mexeu(String campo) {
    if (_campoErro == campo) _campoErro = null;
  }

  /// Mesma altura do campo "Nº do Animal" da tela de itens da Pesagem.
  static const _alturaCampo = 80.0;

  // Mesmo componente dos campos da Morte, Nascimento e Mudar Animais de
  // Pasto (rótulo no topo e valor em negrito), na altura da Pesagem.

  Widget _campoQtde() => CampoTextoTopo(
    rotulo: '* Qtde',
    corRotulo: _corRotulo,
    controller: _qtdController,
    altura: _alturaCampo,
    // digitou: a borda vermelha sai e o campo da vez acompanha
    onChanged: (_) => setState(() => _mexeu('qtde')),
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
  );

  Widget _campoData() => CampoValorTopo(
    rotulo: '* Data',
    corRotulo: _corRotulo,
    valor: _br(_data),
    altura: _alturaCampo,
    // aberto pelo Resumo Diário: a data é a do resumo, sem trocar
    icone: MapaGadoSyncService.instance.diaResumo != null
        ? Icon(Icons.lock_outline, color: _corRotulo, size: 18)
        : Icon(Icons.calendar_month, color: _corRotulo, size: 18),
    onTap: MapaGadoSyncService.instance.diaResumo != null
        ? null
        : _escolherData,
  );

  /// Campo só de leitura (Und vem do produto, como no web).
  Widget _campoFixo(String rotulo, String valor) => CampoValorTopo(
    rotulo: rotulo,
    corRotulo: _corRotulo,
    valor: valor,
    altura: _alturaCampo,
  );

  Widget _botao(String texto, Color cor, VoidCallback aoTocar) => SizedBox(
    height: 45,
    child: ElevatedButton(
      style: ElevatedButton.styleFrom(
        backgroundColor: cor,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
      onPressed: aoTocar,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          texto,
          style: const TextStyle(fontSize: 15, color: Colors.white),
        ),
      ),
    ),
  );

  // Tabela: Data | Produto | Quantidade | Und | Qtd Animais | Média/Cabeças
  static const _larguras = <int, TableColumnWidth>{
    0: FixedColumnWidth(60),
    1: FlexColumnWidth(),
    2: FixedColumnWidth(44),
    3: FixedColumnWidth(24),
    4: FixedColumnWidth(40),
    5: FixedColumnWidth(44),
    6: FixedColumnWidth(26),
  };

  Widget _tabela() {
    // Cada texto encolhe para caber na própria coluna (FittedBox) — a
    // fonte do aplicativo é larga e, sem isso, um texto invadia a coluna
    // do lado.
    Alignment lado(TextAlign a) => a == TextAlign.right
        ? Alignment.centerRight
        : (a == TextAlign.center ? Alignment.center : Alignment.centerLeft);

    Widget cab(String t, {TextAlign alinhamento = TextAlign.left}) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: lado(alinhamento),
        child: Text(
          t,
          textAlign: alinhamento,
          style: const TextStyle(
            fontSize: 9,
            color: Color(0xFF5B8A72),
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
    // Fonte pequena e sem quebra de linha (só o Produto pode usar duas
    // linhas, se o nome for comprido).
    Widget cel(
      String t, {
      TextAlign alinhamento = TextAlign.left,
      bool quebra = false,
    }) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 8),
      child: quebra
          ? Text(
              t,
              textAlign: alinhamento,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 9.5, color: Color(0xFF444444)),
            )
          : FittedBox(
              fit: BoxFit.scaleDown,
              alignment: lado(alinhamento),
              child: Text(
                t,
                maxLines: 1,
                style: const TextStyle(fontSize: 9.5, color: Color(0xFF444444)),
              ),
            ),
    );

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Table(
        columnWidths: _larguras,
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        children: [
          TableRow(
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: Color(0xFFDDDDDD))),
            ),
            children: [
              cab('Data'),
              cab('Mistura'),
              cab('Quant.', alinhamento: TextAlign.right),
              cab('Und', alinhamento: TextAlign.center),
              cab('Qtd\nAnimais', alinhamento: TextAlign.center),
              cab('Média/\nCabeças', alinhamento: TextAlign.right),
              const SizedBox.shrink(),
            ],
          ),
          for (final item in _itens)
            TableRow(
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: Color(0xFFF0F0F0))),
              ),
              children: [
                cel(_br(DateTime.tryParse('${item['data']}') ?? _data)),
                cel('${item['produto'] ?? ''}', quebra: true),
                cel(
                  _decimal((item['quantidade'] as num?) ?? 0),
                  alinhamento: TextAlign.right,
                ),
                cel('${item['unidade'] ?? ''}', alinhamento: TextAlign.center),
                cel(
                  '${item['qtd_animais'] ?? 0}'.padLeft(4, '0'),
                  alinhamento: TextAlign.center,
                ),
                cel(
                  _decimal((item['media_cabeca'] as num?) ?? 0),
                  alinhamento: TextAlign.right,
                ),
                InkWell(
                  onTap: () => _excluir(item),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(vertical: 6),
                    child: Icon(
                      Icons.delete_outline,
                      size: 18,
                      color: Color(0xFF128CB8),
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

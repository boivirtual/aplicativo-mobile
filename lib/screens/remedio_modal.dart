import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:flutter/services.dart';

import '../utils/app_alert.dart';
import '../utils/rolar_ate_foco.dart';
import '../widgets/campo_da_vez_widget.dart';
import '../widgets/campo_topo_widget.dart';

/// Modal "Aplicação de Remédio(s)" do Resumo Diário (Seção 4 — Atividades do
/// Curral, card "Aplicamos Remédio(s)"). Mesmo visual do modal de Tratamento
/// da Seção 5: fundo cinza, (x) no canto para fechar sem gravar nada e o
/// conteúdo com rolagem.
///
/// Campos: Categoria Animal (uma só), Qtde Animais e, com 1 animal, o Id do
/// Brinco (opcional); Tipo; Nome do Produto (select na Vacina); Sintomas (só no
/// Medicamento, vários, opcional);
/// Dose Aplicada e Unidade. Devolve { aplicacoes } ao encerrar e também pelo
/// (x) — a lista vale do jeito que está; pelo (x) só os campos se perdem.
class RemedioModal extends StatefulWidget {
  /// Dados já informados (editar); null = novo.
  final Map<String, dynamic>? dados;

  const RemedioModal({super.key, this.dados});

  @override
  State<RemedioModal> createState() => _RemedioModalState();
}

class _RemedioModalState extends State<RemedioModal> {
  static const _azulTitulo = Color(0xFF18385F);
  static const _azulBotao = Color(0xFF007AFF);
  static const _verde = Color(0xFF4CAF50);
  static final _corRotulo = Colors.blueGrey[800]!;

  // as mesmas categorias do modal de Tratamento (Seção 5)
  static const _categorias = [
    'Bezerros 0–7m',
    'Bezerros 8–12m',
    'Novilhas 13–24m',
    'Garrotes 13–24m',
    'Vacas',
    'Bois',
    'CAVALOS',
  ];

  static const _tipos = [
    'Vacina',
    'Vermífugo',
    'Carrapaticida',
    'Mosquicida',
    'Medicamento',
    'Reprodução',
  ];

  // os mesmos sintomas do modal de Tratamento (Seção 5)
  static const _sintomas = [
    'Apático',
    'Bicheira',
    'Diarreia',
    'Mancando',
    'Coriza / Tosse',
    'Outro',
  ];

  static const _unidades = ['ml', 'ml/Kg', 'Unidade'];

  /// Tipo Vacina: o Nome do Produto vira um select com estas vacinas.
  static const _vacinas = [
    'Raiva',
    'Mal de Ano',
    'Brucelose',
    'Aftosa',
    'Pneumonia',
  ];

  String? _categoria;
  final _qtdeController = TextEditingController();
  final _brincoController = TextEditingController();
  String? _tipo;
  final _produtoController = TextEditingController();
  final Set<String> _sintomasMarcados = {};
  final _doseController = TextEditingController();
  String? _unidade;

  /// Sintoma "Outro" marcado (só no Medicamento): o campo "Qual Sintoma?"
  /// aparece embaixo e passa a ser obrigatório.
  final _sintomaOutroController = TextEditingController();
  bool get _pedeSintomaOutro =>
      _tipo == 'Medicamento' && _sintomasMarcados.contains('Outro');
  String get _sintomaOutro =>
      _pedeSintomaOutro ? _sintomaOutroController.text.trim() : '';

  /// Remédios já guardados pelo "+ Medicamento" (cada um
  /// com a categoria e a qtde da hora), na ordem em que entraram.
  final List<Map<String, dynamic>> _aplicacoes = [];

  /// "Campo da vez": o primeiro campo obrigatório ainda vazio, na ordem da
  /// tela (Categoria Animal, Qtde Animais, Tipo, Nome do Produto, Dose
  /// Aplicada, Unidade). Ganha a borda azul de "próximo a preencher" — o
  /// teclado NÃO abre sozinho, o usuário toca quando quiser. Os opcionais
  /// (Id do Brinco, Sintomas) nunca ficam destacados. null = tudo
  /// preenchido (o próximo passo são os botões Gravar).
  String? get _campoDaVezAgora {
    // depois do "Gravar e Digitar Outro": a Categoria Animal fica em destaque
    // (com o que já estava nela) até o usuário tocar em algum campo
    if (_destacarCategoria && _editando == null) return 'Categoria Animal';
    final campos = <(String, bool)>[
      // na edição de um remédio da lista só o grupo Remédio(s) muda
      if (_editando == null) ('Categoria Animal', _categoria != null),
      if (_editando == null) ('Qtde Animais', _qtde > 0),
      ('Tipo', _tipo != null),
      ('Nome do Produto', _produtoController.text.trim().isNotEmpty),
      if (_pedeSintomaOutro) ('Qual Sintoma?', _sintomaOutro.isNotEmpty),
      ('Dose Aplicada', _doseController.text.trim().isNotEmpty),
      ('Unidade', _unidade != null),
    ];
    for (final c in campos) {
      if (!c.$2) return c.$1;
    }
    return null;
  }

  /// Campo da vez mostrado na tela. Com o teclado aberto fica parado (o
  /// destaque não pula enquanto o usuário digita); ao fechar o teclado vai
  /// para o próximo vazio. Os selects fecham o teclado, então neles muda na
  /// hora.
  String? _campoDaVez;

  /// Depois do "Gravar e Digitar Outro": destaca a Categoria Animal em vez do
  /// Tipo, para o usuário decidir se troca de categoria. Sai ao tocar em
  /// qualquer campo.
  bool _destacarCategoria = false;

  /// Tocou num botão Gravar com campo obrigatório vazio: os vazios ficam com
  /// a borda vermelha (sem aviso um a um) até serem preenchidos.
  bool _marcarFaltando = false;

  /// Campos obrigatórios ainda vazios (na edição de um remédio da lista, só
  /// os do grupo Remédio(s)).
  Set<String> get _faltando => {
    if (_editando == null && _categoria == null) 'Categoria Animal',
    if (_editando == null && _qtde <= 0) 'Qtde Animais',
    if (_tipo == null) 'Tipo',
    if (_produtoController.text.trim().isEmpty) 'Nome do Produto',
    if (_pedeSintomaOutro && _sintomaOutro.isEmpty) 'Qual Sintoma?',
    if (_doseController.text.trim().isEmpty) 'Dose Aplicada',
    if (_unidade == null) 'Unidade',
  };

  /// Vermelho do campo obrigatório vazio: mesma espessura do azul do campo
  /// da vez.
  static const _vermelho = Color(0xFFE53935);

  /// Envolve um campo com a borda vermelha (obrigatório vazio depois de tocar
  /// em Gravar) ou com a borda azul do "campo da vez".
  Widget _daVez(String rotulo, Widget campo) {
    if (_marcarFaltando && _faltando.contains(rotulo)) {
      return DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: _vermelho, width: 2),
        ),
        child: campo,
      );
    }
    return CampoDaVez(ativo: _campoDaVez == rotulo, child: campo);
  }

  /// Remédio da lista em edição (índice em [_aplicacoes]); null = incluindo.
  /// Na edição só o grupo Remédio(s) muda; o que estava sendo digitado antes
  /// fica guardado em [_rascunho] e volta ao confirmar ou cancelar.
  int? _editando;

  /// Categoria Animal, Qtde Animais e Id do Brinco ficam sempre liberados
  /// (cada remédio guardado leva a categoria e a qtde da hora); só travam
  /// durante a edição de um remédio da lista, que não muda a categoria.
  bool get _categoriaTravada => _editando != null;
  Map<String, dynamic>? _rascunho;
  final _rolagem = ScrollController();

  /// Linha da Dose Aplicada / Unidade: ao abrir os Sintomas, a tela rola até
  /// aparecer a lista inteira e o começo dessa linha (o usuário vê que ainda
  /// tem campos para preencher).
  final _chaveDose = GlobalKey();

  void _mostrarDepoisDosSintomas() {
    final caixa = _chaveDose.currentContext?.findRenderObject();
    if (caixa is! RenderBox || !_rolagem.hasClients) return;
    final viewport = RenderAbstractViewport.maybeOf(caixa);
    if (viewport == null) return;
    // posição que deixaria a linha inteira no pé da área visível; volta o
    // necessário para aparecer só o começo dela (uns 22 px)
    final inteira = viewport.getOffsetToReveal(caixa, 1.0).offset;
    final alvo = (inteira - caixa.size.height + 22).clamp(
      _rolagem.position.minScrollExtent,
      _rolagem.position.maxScrollExtent,
    );
    if (alvo > _rolagem.offset) {
      _rolagem.animateTo(
        alvo,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    }
  }

  @override
  void initState() {
    super.initState();
    // digitou: os botões Gravar ativam/desativam na hora
    for (final c in [
      _qtdeController,
      _produtoController,
      _doseController,
      _sintomaOutroController,
    ]) {
      c.addListener(() {
        if (mounted) setState(() {});
      });
    }
    final d = widget.dados;
    if (d != null) {
      for (final a in (d['aplicacoes'] as List? ?? const [])) {
        _aplicacoes.add(Map<String, dynamic>.from(a as Map));
      }
      _categoria = d['categoria']?.toString();
      _qtdeController.text = (d['qtde'] ?? '').toString();
      _brincoController.text = (d['brinco'] ?? '').toString();
      _tipo = d['tipo']?.toString();
      _produtoController.text = (d['produto'] ?? '').toString();
      _sintomasMarcados.addAll(List<String>.from(d['sintomas'] ?? []));
      _doseController.text = (d['dose'] ?? '').toString();
      _unidade = d['unidade']?.toString();
      _sintomaOutroController.text = (d['sintoma_outro'] ?? '').toString();
    }
  }

  @override
  void dispose() {
    _qtdeController.dispose();
    _brincoController.dispose();
    _produtoController.dispose();
    _doseController.dispose();
    _sintomaOutroController.dispose();
    _rolagem.dispose();
    super.dispose();
  }

  int get _qtde => int.tryParse(_qtdeController.text.trim()) ?? 0;

  /// Algum campo do grupo Remédio(s) começado.
  bool get _remedioComecado =>
      _tipo != null ||
      _produtoController.text.trim().isNotEmpty ||
      _sintomasMarcados.isNotEmpty ||
      _doseController.text.trim().isNotEmpty ||
      _unidade != null;

  /// Guarda na lista o remédio da tela, com a categoria e a qtde da hora.
  void _guardarRemedio() {
    _aplicacoes.add(<String, dynamic>{
      'categoria': _categoria,
      'qtde': _qtde,
      // o brinco só vale para 1 animal
      'brinco': _qtde == 1 ? _brincoController.text.trim() : '',
      'tipo': _tipo,
      'produto': _produtoController.text.trim(),
      // na ordem das opções, não na ordem em que foram tocados
      'sintomas': [
        for (final s in _sintomas)
          if (_sintomasMarcados.contains(s)) s,
      ],
      // texto do sintoma "Outro" (vazio sem o Outro marcado)
      'sintoma_outro': _sintomaOutro,
      'dose': _doseController.text.trim(),
      'unidade': _unidade,
    });
  }

  void _limparRemedio() {
    _tipo = null;
    _produtoController.clear();
    _sintomasMarcados.clear();
    _sintomaOutroController.clear();
    _doseController.clear();
    _unidade = null;
  }

  /// "Gravar e Digitar Outro": guarda o remédio, limpa só o grupo Remédio(s)
  /// (a categoria e a qtde ficam) e destaca a Categoria Animal. Faltando
  /// campo, só marca os vazios em vermelho.
  void _guardarEOutro() {
    FocusManager.instance.primaryFocus?.unfocus();
    if (_faltando.isNotEmpty) {
      setState(() {
        _marcarFaltando = true;
        _selectAberto = null;
      });
      return;
    }
    setState(() {
      _guardarRemedio();
      _limparRemedio();
      _selectAberto = null;
      _marcarFaltando = false;
      _destacarCategoria = true;
    });
  }

  Future<void> _confirmar() async {
    FocusManager.instance.primaryFocus?.unfocus();
    if (_editando != null) {
      await AppAlert.erro(context, 'Confirme ou cancele a edição do remédio.');
      return;
    }
    // o remédio da tela entra junto (se começado, tem que estar completo);
    // faltando campo, só marca os vazios em vermelho
    if (_remedioComecado || _aplicacoes.isEmpty) {
      if (_faltando.isNotEmpty) {
        setState(() {
          _marcarFaltando = true;
          _selectAberto = null;
        });
        return;
      }
      _guardarRemedio();
    }
    if (!mounted) return;
    Navigator.pop(context, <String, dynamic>{'aplicacoes': _aplicacoes});
  }

  /// Lista do que já foi guardado, com rolagem, do último para o primeiro: a
  /// categoria e a qtde só na primeira linha de cada uma; depois o tipo e o
  /// nome do produto.
  Widget _listaAplicacoes() {
    final estilo = TextStyle(fontSize: 11, color: _corRotulo);
    final linhas = <TableRow>[];
    String? grupoAnterior;
    // o último guardado no topo (como na Pesagem); n segue o índice real
    for (var n = _aplicacoes.length - 1; n >= 0; n--) {
      final a = _aplicacoes[n];
      final grupo = '${a['categoria']}|${a['qtde']}';
      final novo = grupo != grupoAnterior;
      grupoAnterior = grupo;
      final topo = novo && linhas.isNotEmpty ? 8.0 : 2.0;
      linhas.add(
        TableRow(
          // a linha em edição fica em azul claro
          decoration: n == _editando
              ? BoxDecoration(
                  color: const Color(0xFFD6E8FA),
                  borderRadius: BorderRadius.circular(4),
                )
              : null,
          children: [
            Padding(
              padding: EdgeInsets.only(top: topo, right: 8),
              child: Text(
                novo ? '${a['categoria']} - ${a['qtde']}' : '',
                style: estilo,
              ),
            ),
            Padding(
              padding: EdgeInsets.only(top: topo, right: 8),
              child: Text('${a['tipo']}', style: estilo),
            ),
            Padding(
              padding: EdgeInsets.only(top: topo, right: 4),
              child: Text('${a['produto']}', style: estilo),
            ),
            Padding(
              padding: EdgeInsets.only(top: topo - 2),
              child: _iconeLista(Icons.edit_outlined, () => _editar(n)),
            ),
            Padding(
              padding: EdgeInsets.only(top: topo - 2),
              child: _iconeLista(Icons.delete_outline, () => _excluir(n)),
            ),
          ],
        ),
      );
    }
    return Container(
      margin: const EdgeInsets.only(top: 12),
      constraints: const BoxConstraints(maxHeight: 150),
      padding: const EdgeInsets.fromLTRB(10, 6, 6, 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Scrollbar(
        thumbVisibility: true,
        child: SingleChildScrollView(
          child: Table(
            defaultColumnWidth: const IntrinsicColumnWidth(),
            // o nome do produto fica com o que sobrar (quebra se precisar)
            columnWidths: const {2: FlexColumnWidth()},
            defaultVerticalAlignment: TableCellVerticalAlignment.top,
            children: linhas,
          ),
        ),
      ),
    );
  }

  /// Ícone de editar/excluir da lista, no azul do btn-primary.
  Widget _iconeLista(IconData icone, VoidCallback aoTocar) => InkWell(
    borderRadius: BorderRadius.circular(12),
    onTap: aoTocar,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      child: Icon(icone, size: 18, color: _azulBotao),
    ),
  );

  /// Campos do grupo Remédio(s) da tela.
  Map<String, dynamic> _camposRemedio() => <String, dynamic>{
    'tipo': _tipo,
    'produto': _produtoController.text.trim(),
    // na ordem das opções, não na ordem em que foram tocados
    'sintomas': [
      for (final s in _sintomas)
        if (_sintomasMarcados.contains(s)) s,
    ],
    'sintoma_outro': _sintomaOutro,
    'dose': _doseController.text.trim(),
    'unidade': _unidade,
  };

  void _preencherRemedio(Map<String, dynamic> d) {
    _tipo = d['tipo']?.toString();
    _produtoController.text = (d['produto'] ?? '').toString();
    _sintomasMarcados
      ..clear()
      ..addAll(List<String>.from(d['sintomas'] ?? []));
    _sintomaOutroController.text = (d['sintoma_outro'] ?? '').toString();
    _doseController.text = (d['dose'] ?? '').toString();
    _unidade = d['unidade']?.toString();
  }

  /// Editar um remédio da lista: os campos dele vão para o grupo Remédio(s)
  /// (a categoria não muda); o que estava sendo digitado fica guardado.
  void _editar(int n) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _rascunho ??= _camposRemedio();
      // a Categoria, a Qtde e o Id do Brinco também mostram os do remédio
      // (travados); os que estavam na tela voltam ao sair da edição
      _rascunhoCategoria ??= {
        'categoria': _categoria,
        'qtde': _qtdeController.text,
        'brinco': _brincoController.text,
      };
      final a = _aplicacoes[n];
      _categoria = a['categoria']?.toString();
      final qtde = a['qtde'];
      _qtdeController.text = qtde == null || qtde == 0 ? '' : qtde.toString();
      _brincoController.text = (a['brinco'] ?? '').toString();
      _editando = n;
      _preencherRemedio(a);
      _selectAberto = null;
    });
  }

  /// Categoria, Qtde e Id do Brinco que estavam na tela antes de editar um
  /// remédio da lista.
  Map<String, String?>? _rascunhoCategoria;

  /// Confirmar a edição: grava os campos do grupo Remédio(s) no remédio da
  /// lista e volta o que estava sendo digitado antes.
  Future<void> _confirmarEdicao() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final n = _editando;
    if (n == null) return;
    // faltando campo do grupo Remédio(s): marca os vazios em vermelho
    if (_faltando.isNotEmpty) {
      setState(() {
        _marcarFaltando = true;
        _selectAberto = null;
      });
      return;
    }
    setState(() {
      _aplicacoes[n].addAll(_camposRemedio());
      _sairDaEdicao();
    });
  }

  /// Cancelar a edição (ou sair dela): a lista não muda e o que estava sendo
  /// digitado volta.
  void _sairDaEdicao() {
    _editando = null;
    _marcarFaltando = false;
    _preencherRemedio(_rascunho ?? const {});
    _rascunho = null;
    final c = _rascunhoCategoria;
    if (c != null) {
      _categoria = c['categoria'];
      _qtdeController.text = c['qtde'] ?? '';
      _brincoController.text = c['brinco'] ?? '';
    }
    _rascunhoCategoria = null;
    _selectAberto = null;
  }

  /// Excluir um remédio da lista (pergunta antes).
  Future<void> _excluir(int n) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final a = _aplicacoes[n];
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text(
          'Excluir Remédio',
          style: TextStyle(fontSize: 17, color: _azulTitulo),
        ),
        content: Text(
          'Excluir ${a['tipo']} ${a['produto']} de ${a['categoria']}?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('NÃO'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('SIM'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() {
      // excluiu o que estava em edição: sai da edição
      if (_editando == n) _sairDaEdicao();
      _aplicacoes.removeAt(n);
      if (_editando != null && _editando! > n) _editando = _editando! - 1;
    });
  }

  /// Botão de guardar (+ Medicamento): btn-primary do app;
  /// [cor]/[corTexto] para os da edição (Confirmar / Cancelar).
  Widget _botaoGuardar(
    String texto,
    VoidCallback? aoTocar, {
    Color cor = _azulBotao,
    Color corTexto = Colors.white,
  }) => SizedBox(
    // mesma altura do Gravar e Encerrar
    height: 46,
    child: ElevatedButton(
      style: ElevatedButton.styleFrom(
        backgroundColor: cor,
        foregroundColor: corTexto,
        // desativado: a mesma cor, clareada
        disabledBackgroundColor: cor.withValues(alpha: 0.35),
        disabledForegroundColor: corTexto,
        elevation: 0,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
      onPressed: aoTocar,
      child: Text(texto, style: const TextStyle(fontSize: 14)),
    ),
  );

  /// Título de um grupo de campos (Categoria, Remédio(s)): a mesma fonte do
  /// "Clique nas Atividades para Confirmar!" do Resumo (Medium com reforço).
  Widget _tituloGrupo(String texto) => Padding(
    padding: const EdgeInsets.only(left: 2, bottom: 8),
    child: Text(
      texto,
      style: TextStyle(
        fontFamily: 'FuturaStdMedium',
        fontSize: 14,
        color: _corRotulo,
        shadows: [Shadow(color: _corRotulo, offset: const Offset(0.4, 0))],
      ),
    ),
  );

  /// Trocou o Tipo: o Nome do Produto muda de jeito (select na Vacina,
  /// digitado nos outros) e começa vazio; os Sintomas só valem no
  /// Medicamento.
  void _escolherTipo(String tipo) {
    if (tipo != _tipo) {
      final eraVacina = _tipo == 'Vacina';
      if (eraVacina || tipo == 'Vacina') _produtoController.clear();
      if (tipo != 'Medicamento') _sintomasMarcados.clear();
    }
    _tipo = tipo;
  }

  /// Select aberto no próprio campo (só um por vez); null = todos fechados.
  String? _selectAberto;

  /// Foi para um campo digitado: fecha o select aberto (ex.: Sintomas, mesmo
  /// com várias opções marcadas).
  /// Também tira o destaque da Categoria Animal (tocou num campo).
  void _fecharSelect() {
    if (_selectAberto != null || _destacarCategoria) {
      setState(() {
        _selectAberto = null;
        _destacarCategoria = false;
      });
    }
  }

  /// Select com a lista aberta embaixo do próprio campo (como o Responsável
  /// do Tratamento). De uma opção ([valor]/[aoEscolher]: Tipo, Unidade), o
  /// toque escolhe e fecha; de várias ([marcados]: Sintoma), o toque marca ou
  /// desmarca, a lista fica aberta e os marcados aparecem embaixo do campo.
  Widget _select(
    String rotulo,
    List<String> opcoes, {
    String? valor,
    ValueChanged<String>? aoEscolher,
    Set<String>? marcados,
    // travado: acinzentado e sem abrir
    bool habilitado = true,
  }) {
    final aberto = habilitado && _selectAberto == rotulo;
    final varios = marcados != null;
    final escolhidos = [
      for (final o in opcoes)
        if (varios ? marcados.contains(o) : o == valor) o,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Opacity(
          opacity: habilitado ? 1 : 0.5,
          child: IgnorePointer(
            ignoring: !habilitado,
            // o "campo da vez" ganha a borda azul de próximo a preencher
            child: _daVez(
              rotulo,
              CampoValorTopo(
                rotulo: rotulo,
                corRotulo: _corRotulo,
                valor: varios
                    ? (escolhidos.isEmpty
                          ? ''
                          : '${escolhidos.length} selecionado(s)')
                    : (valor ?? ''),
                icone: Icon(
                  aberto ? Icons.arrow_drop_up : Icons.arrow_drop_down,
                  color: _corRotulo,
                ),
                onTap: () {
                  FocusManager.instance.primaryFocus?.unfocus();
                  setState(() {
                    _selectAberto = aberto ? null : rotulo;
                    _destacarCategoria = false;
                    // abriu os Sintomas: rola para mostrar a lista e o começo
                    // da Dose Aplicada
                    if (!aberto && rotulo == 'Sintomas') {
                      WidgetsBinding.instance.addPostFrameCallback(
                        (_) => _mostrarDepoisDosSintomas(),
                      );
                    }
                    // abriu a Categoria depois de já ter remédio na lista: vai
                    // trocar de categoria — a Qtde Animais (e o Id do Brinco)
                    // começam de novo, e o destaque sai do Tipo para eles
                    if (!aberto &&
                        rotulo == 'Categoria Animal' &&
                        _aplicacoes.isNotEmpty) {
                      _qtdeController.clear();
                      _brincoController.clear();
                    }
                  });
                },
              ),
            ),
          ),
        ),
        if (aberto)
          Container(
            margin: const EdgeInsets.only(top: 4),
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFCFD8DC)),
            ),
            child: Column(
              children: [
                for (final o in opcoes)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: Material(
                      color: escolhidos.contains(o)
                          ? const Color(0xFFD6E8FA)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(6),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(6),
                        onTap: () => setState(() {
                          if (varios) {
                            if (!marcados.remove(o)) marcados.add(o);
                          } else {
                            aoEscolher?.call(o);
                            _selectAberto = null;
                          }
                        }),
                        child: Container(
                          height: 40,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  o,
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: escolhidos.contains(o)
                                        ? _azulTitulo
                                        : Colors.black87,
                                  ),
                                ),
                              ),
                              if (escolhidos.contains(o))
                                const Icon(
                                  Icons.check,
                                  size: 18,
                                  color: _azulBotao,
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
        // vários: os marcados embaixo do campo, como no Tratamento
        if (varios && escolhidos.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
            child: Text(
              escolhidos.join(', '),
              // um pouco mais grosso que o texto normal (a fonte do app só tem
              // a versão fina: o traço é engrossado com uma "sombra" leve)
              style: TextStyle(
                fontSize: 12,
                fontStyle: FontStyle.italic,
                color: Colors.blue[300],
                shadows: [
                  Shadow(
                    color: Colors.blue[300]!,
                    offset: const Offset(0.4, 0),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  bool _tecladoAntes = false;

  @override
  Widget build(BuildContext context) {
    final tecladoAberto = MediaQuery.viewInsetsOf(context).bottom > 0;
    if (!tecladoAberto) _campoDaVez = _campoDaVezAgora;
    // teclado acabou de abrir: leva o campo em edição para a parte visível
    if (tecladoAberto && !_tecladoAntes) rolarAteCampoEmFoco();
    _tecladoAntes = tecladoAberto;
    // "voltar" do Android = (x): fecha devolvendo a lista do jeito que está
    // (sem isso o modal fechava sem devolver nada e a lista se perdia)
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (saiu, _) {
        if (!saiu) {
          Navigator.pop(context, <String, dynamic>{'aplicacoes': _aplicacoes});
        }
      },
      child: Dialog(
        backgroundColor: Colors.transparent,
        // centralizado, mas sem passar para cima da barra do título "Resumo
        // Diário da Fazenda" quando o conteúdo é alto
        alignment: Alignment.center,
        insetPadding: const EdgeInsets.fromLTRB(16, 72, 16, 24),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              decoration: BoxDecoration(
                color: Colors.grey[200],
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Padding(
                    padding: EdgeInsets.fromLTRB(12, 14, 44, 6),
                    child: Text(
                      'Aplicação de Remédio(s)',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 18, color: _azulTitulo),
                    ),
                  ),
                  Flexible(
                    child: SingleChildScrollView(
                      controller: _rolagem,
                      padding: EdgeInsets.fromLTRB(
                        12,
                        4,
                        12,
                        tecladoAberto ? 160 : 4,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _tituloGrupo('Categoria'),
                          _select(
                            'Categoria Animal',
                            _categorias,
                            valor: _categoria,
                            aoEscolher: (v) => _categoria = v,
                            habilitado: !_categoriaTravada,
                          ),
                          const SizedBox(height: 12),
                          // travados: acinzentados, como o select da Categoria
                          Opacity(
                            opacity: _categoriaTravada ? 0.5 : 1,
                            child: Row(
                              children: [
                                Expanded(
                                  child: _daVez(
                                    'Qtde Animais',
                                    CampoTextoTopo(
                                      rotulo: 'Qtde Animais',
                                      corRotulo: _corRotulo,
                                      controller: _qtdeController,
                                      onTap: _fecharSelect,
                                      enabled: !_categoriaTravada,
                                      keyboardType: TextInputType.number,
                                      inputFormatters: [
                                        FilteringTextInputFormatter.digitsOnly,
                                      ],
                                      // o Id do Brinco aparece/some conforme a qtde
                                      onChanged: (_) => setState(() {}),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                // só com 1 animal; ao lado da Qtde, não obrigatório
                                Expanded(
                                  child: _qtde == 1
                                      ? CampoTextoTopo(
                                          rotulo: 'Id do Brinco',
                                          rotuloComplemento: '(opcional)',
                                          corRotulo: _corRotulo,
                                          controller: _brincoController,
                                          onTap: _fecharSelect,
                                          enabled: !_categoriaTravada,
                                          textCapitalization:
                                              TextCapitalization.characters,
                                        )
                                      : const SizedBox.shrink(),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 18),
                          _tituloGrupo(
                            _editando == null
                                ? 'Remédio(s)'
                                : 'Remédio(s) — editando',
                          ),
                          _select(
                            'Tipo',
                            _tipos,
                            valor: _tipo,
                            aoEscolher: _escolherTipo,
                          ),
                          const SizedBox(height: 12),
                          // Nome do Produto: na Vacina, select das vacinas; nos
                          // outros tipos, digitado
                          if (_tipo == 'Vacina')
                            _select(
                              'Nome do Produto',
                              _vacinas,
                              valor: _produtoController.text.isEmpty
                                  ? null
                                  : _produtoController.text,
                              aoEscolher: (v) => _produtoController.text = v,
                            )
                          else
                            _daVez(
                              'Nome do Produto',
                              CampoTextoTopo(
                                rotulo: 'Nome do Produto',
                                corRotulo: _corRotulo,
                                controller: _produtoController,
                                onTap: _fecharSelect,
                                textCapitalization:
                                    TextCapitalization.characters,
                              ),
                            ),
                          // Sintomas: só no Medicamento
                          if (_tipo == 'Medicamento') ...[
                            const SizedBox(height: 12),
                            _select(
                              'Sintomas',
                              _sintomas,
                              marcados: _sintomasMarcados,
                            ),
                            // marcou "Outro": digita qual é o sintoma
                            if (_pedeSintomaOutro) ...[
                              const SizedBox(height: 12),
                              _daVez(
                                'Qual Sintoma?',
                                CampoTextoTopo(
                                  rotulo: 'Qual Sintoma?',
                                  corRotulo: _corRotulo,
                                  controller: _sintomaOutroController,
                                  onTap: _fecharSelect,
                                  textCapitalization:
                                      TextCapitalization.sentences,
                                ),
                              ),
                            ],
                          ],
                          const SizedBox(height: 12),
                          Row(
                            key: _chaveDose,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: _daVez(
                                  'Dose Aplicada',
                                  CampoTextoTopo(
                                    rotulo: 'Dose Aplicada',
                                    corRotulo: _corRotulo,
                                    controller: _doseController,
                                    onTap: _fecharSelect,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                          decimal: true,
                                        ),
                                    inputFormatters: [
                                      FilteringTextInputFormatter.allow(
                                        RegExp(r'[0-9,]'),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: _select(
                                  'Unidade',
                                  _unidades,
                                  valor: _unidade,
                                  aoEscolher: (v) => _unidade = v,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          // editando um remédio da lista: Confirmar Edição / Cancelar
                          if (_editando != null)
                            Row(
                              children: [
                                Expanded(
                                  child: _botaoGuardar(
                                    'Confirmar Edição',
                                    _confirmarEdicao,
                                    cor: _azulBotao,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: _botaoGuardar(
                                    'Cancelar',
                                    () => setState(_sairDaEdicao),
                                    cor: const Color(0xFFE9ECEF),
                                    corTexto: const Color(0xFF333333),
                                  ),
                                ),
                              ],
                            )
                          else
                            // sempre ativo: faltando campo, marca em vermelho
                            _botaoGuardar(
                              'Gravar e Digitar Outro',
                              _guardarEOutro,
                            ),
                          if (_aplicacoes.isNotEmpty) _listaAplicacoes(),
                        ],
                      ),
                    ),
                  ),
                  // com o teclado aberto o Encerrar some (fica só lá embaixo)
                  if (!tecladoAberto)
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: SizedBox(
                        height: 46,
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _verde,
                            foregroundColor: Colors.white,
                            disabledBackgroundColor: _verde.withValues(
                              alpha: 0.35,
                            ),
                            disabledForegroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          // sempre ativo: faltando campo, marca em vermelho
                          onPressed: _confirmar,
                          child: const Text(
                            'Gravar e Encerrar',
                            style: TextStyle(fontSize: 14, color: Colors.white),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            // (x) no canto: fecha sem guardar os campos da tela
            Positioned(
              top: -10,
              right: -10,
              child: Material(
                color: _azulTitulo,
                shape: const CircleBorder(
                  side: BorderSide(color: Colors.white, width: 2),
                ),
                elevation: 3,
                child: InkWell(
                  customBorder: const CircleBorder(),
                  // o que já está na lista (incluído, editado ou excluído) vale
                  // mesmo fechando pelo (x); só o que está nos campos se perde
                  onTap: () => Navigator.pop(context, <String, dynamic>{
                    'aplicacoes': _aplicacoes,
                  }),
                  child: const Padding(
                    padding: EdgeInsets.all(6),
                    child: Icon(Icons.close, color: Colors.white, size: 22),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

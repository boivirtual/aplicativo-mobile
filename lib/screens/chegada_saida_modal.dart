import 'package:flutter/material.dart';

import '../utils/app_alert.dart';
import '../utils/rolar_ate_foco.dart';
import '../widgets/campo_da_vez_widget.dart';
import '../widgets/campo_topo_widget.dart';

/// Modal "Chegada / Saída" do Resumo Diário (Seção 8 — Chegada e Saída de
/// Produtos, card "Adicionar Chegada ou Saída"). Mesmo visual e
/// funcionamento dos modais das Seções 5 a 7: fundo cinza, (x) no canto,
/// conteúdo com rolagem, botão verde que guarda o lançamento na lista de
/// baixo (editar e excluir, o último no topo).
///
/// Campos: Chegada ou Saída (uma, obrigatório), "De onde veio" (Chegada) ou
/// "Para onde foi" (Saída) e "Produtos e Quantidades", todos obrigatórios.
/// Devolve { movimentos } ao fechar pelo (x).
class ChegadaSaidaModal extends StatefulWidget {
  /// Lançamentos já incluídos (editar); null = nenhum.
  final List<Map<String, dynamic>>? movimentos;

  const ChegadaSaidaModal({super.key, this.movimentos});

  @override
  State<ChegadaSaidaModal> createState() => _ChegadaSaidaModalState();
}

class _ChegadaSaidaModalState extends State<ChegadaSaidaModal> {
  static const _azulTitulo = Color(0xFF18385F);
  static const _azulBotao = Color(0xFF007AFF);
  static const _verde = Color(0xFF4CAF50);
  static final _corRotulo = Colors.blueGrey[800]!;

  static const _opcoes = <(String, IconData)>[
    ('Chegada', Icons.move_to_inbox),
    ('Saída', Icons.outbox),
  ];

  String? _tipo;
  final _localController = TextEditingController();
  final _localFoco = FocusNode();
  final _produtosController = TextEditingController();
  final _produtosFoco = FocusNode();

  /// Lançamentos já confirmados, na ordem em que foram incluídos.
  final List<Map<String, dynamic>> _movimentos = [];

  /// Lançamento da lista em edição (índice em [_movimentos]); null = novo.
  int? _editando;

  final _rolagem = ScrollController();

  /// Rótulo do campo de origem/destino de acordo com a opção.
  String get _rotuloLocal =>
      _tipo == 'Saída' ? 'Para onde foi' : 'De onde veio';

  @override
  void initState() {
    super.initState();
    // digitou: o campo da vez e o Confirmar acompanham
    for (final c in [_localController, _produtosController]) {
      c.addListener(() {
        if (mounted) setState(() {});
      });
    }
    for (final m in widget.movimentos ?? const []) {
      _movimentos.add(Map<String, dynamic>.from(m));
    }
    // mudou o campo em edição: refaz a tela (a borda azul do campo da vez
    // sai se ele não for o campo tocado — ver o build)
    for (final f in [_localFoco, _produtosFoco]) {
      f.addListener(() {
        if (mounted) setState(() {});
      });
    }
    // foi para os Produtos com o teclado já aberto (vindo do "De onde
    // veio"): o teclado não abre de novo, então rola aqui até o botão
    _produtosFoco.addListener(() {
      if (mounted &&
          _produtosFoco.hasFocus &&
          MediaQuery.viewInsetsOf(context).bottom > 0) {
        _mostrarBotoes(espera: 150);
      }
    });
  }

  /// Área dos botões (Confirmar / Confirmar Edição): com o teclado aberto nos
  /// Produtos e Quantidades, a tela rola até ela aparecer.
  final _chaveBotoes = GlobalKey();

  /// Depois de o teclado abrir e o campo rolar para a parte visível
  /// ([rolarAteCampoEmFoco]), leva também os botões para cima do teclado.
  void _mostrarBotoes({int espera = 650}) {
    Future.delayed(Duration(milliseconds: espera), () {
      final ctx = _chaveBotoes.currentContext;
      if (!mounted || ctx == null || !ctx.mounted || !_produtosFoco.hasFocus) {
        return;
      }
      Scrollable.ensureVisible(
        ctx,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    });
  }

  @override
  void dispose() {
    _localController.dispose();
    _localFoco.dispose();
    _produtosController.dispose();
    _produtosFoco.dispose();
    _rolagem.dispose();
    super.dispose();
  }

  void _limpar() {
    _marcarFaltando = false;
    _tipo = null;
    _localController.clear();
    _produtosController.clear();
  }

  /// "Confirmar" (ou "Confirmar Edição"): guarda o lançamento na lista (ou
  /// grava o editado) e limpa os campos.
  Future<void> _confirmar() async {
    FocusManager.instance.primaryFocus?.unfocus();
    if (_tipo == null) {
      await AppAlert.erro(context, 'Marque se é Chegada ou Saída.');
      return;
    }
    // faltando campo: sem aviso, os vazios ficam com a borda vermelha
    if (_faltando.isNotEmpty) {
      setState(() => _marcarFaltando = true);
      return;
    }
    setState(() {
      final movimento = <String, dynamic>{
        'tipo': _tipo,
        'local': _localController.text.trim(),
        'produtos': _produtosController.text.trim(),
      };
      if (_editando != null) {
        _movimentos[_editando!] = movimento;
        _editando = null;
      } else {
        _movimentos.add(movimento);
      }
      _limpar();
    });
  }

  /// Editar um lançamento da lista: os dados dele voltam para os campos.
  void _editar(int n) {
    FocusManager.instance.primaryFocus?.unfocus();
    final m = _movimentos[n];
    setState(() {
      _editando = n;
      _limpar();
      _tipo = m['tipo']?.toString();
      _localController.text = '${m['local'] ?? ''}';
      _produtosController.text = '${m['produtos'] ?? ''}';
    });
    _rolagem.animateTo(
      0,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
    );
  }

  void _cancelarEdicao() {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _editando = null;
      _limpar();
    });
  }

  /// Nome do lançamento na lista: "Chegada N" / "Saída N", numerado dentro
  /// de cada opção.
  String _nome(int n) {
    final tipo = '${_movimentos[n]['tipo'] ?? ''}';
    var numero = 0;
    for (var i = 0; i <= n; i++) {
      if (_movimentos[i]['tipo'] == tipo) numero++;
    }
    return '$tipo $numero';
  }

  /// Excluir um lançamento da lista (pergunta antes).
  Future<void> _excluir(int n) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final nome = _nome(n);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'Excluir ${_movimentos[n]['tipo']}',
          style: const TextStyle(fontSize: 17, color: _azulTitulo),
        ),
        content: Text('Excluir a $nome?'),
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
      if (_editando == n) {
        _editando = null;
        _limpar();
      }
      _movimentos.removeAt(n);
      if (_editando != null && _editando! > n) _editando = _editando! - 1;
    });
  }

  /// Chegada / Saída (uma só) lado a lado, no padrão dos botões do Serviço,
  /// com o check verde no marcado — sem efeito de toque.
  Widget _opcoesTipo() {
    const azulIcone = Color(0xFF228cb9);
    return Row(
      children: [
        for (var i = 0; i < _opcoes.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                FocusManager.instance.primaryFocus?.unfocus();
                setState(() => _tipo = _opcoes[i].$1);
              },
              child: Container(
                height: 52,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: _tipo == _opcoes[i].$1
                      ? const Color(0xFFCFE5FA)
                      : const Color(0xFFF9FCFF),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    Icon(_opcoes[i].$2, size: 22, color: azulIcone),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _opcoes[i].$1,
                        maxLines: 1,
                        style: TextStyle(
                          fontFamily: 'FuturaStdMedium',
                          fontSize: 14,
                          color: _corRotulo,
                        ),
                      ),
                    ),
                    if (_tipo == _opcoes[i].$1)
                      Icon(Icons.check, color: Colors.green[600], size: 24),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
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

  /// Lista dos lançamentos, com rolagem, do último para o primeiro:
  /// "Chegada N" / "Saída N", de onde veio / para onde foi, os produtos e
  /// os ícones de editar e excluir.
  Widget _listaMovimentos() {
    final estilo = TextStyle(fontSize: 11, color: _corRotulo);
    final linhas = <TableRow>[];
    for (var n = _movimentos.length - 1; n >= 0; n--) {
      final m = _movimentos[n];
      final topo = linhas.isNotEmpty ? 8.0 : 2.0;
      linhas.add(
        TableRow(
          // o lançamento em edição fica em azul claro
          decoration: n == _editando
              ? const BoxDecoration(color: Color(0xFFD6E8FA))
              : null,
          children: [
            Padding(
              padding: EdgeInsets.only(top: topo, right: 8),
              child: Text(_nome(n), style: estilo),
            ),
            Padding(
              padding: EdgeInsets.only(top: topo, right: 6),
              child: Text('${m['local'] ?? ''}', style: estilo),
            ),
            Padding(
              padding: EdgeInsets.only(top: topo, right: 4),
              child: Text('${m['produtos'] ?? ''}', style: estilo),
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
            // local e produtos dividem o que sobrar (quebram se precisar)
            columnWidths: const {1: FlexColumnWidth(), 2: FlexColumnWidth()},
            defaultVerticalAlignment: TableCellVerticalAlignment.top,
            children: linhas,
          ),
        ),
      ),
    );
  }

  /// Botão do modal (Confirmar / Confirmar Edição / Cancelar).
  Widget _botao(
    String texto,
    VoidCallback? aoTocar, {
    Color cor = _verde,
    Color corTexto = Colors.white,
    Key? chave,
  }) => SizedBox(
    key: chave,
    height: 46,
    child: ElevatedButton(
      style: ElevatedButton.styleFrom(
        backgroundColor: cor,
        foregroundColor: corTexto,
        // desativado (falta campo): a mesma cor, clareada
        disabledBackgroundColor: cor.withValues(alpha: 0.35),
        disabledForegroundColor: corTexto,
        elevation: 0,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
      onPressed: aoTocar,
      child: Text(texto, style: const TextStyle(fontSize: 15)),
    ),
  );

  /// Padrão "campo da vez" (CLAUDE.md do app): o primeiro campo obrigatório
  /// vazio, na ordem da tela. null = tudo preenchido (Confirmar ativo).
  String? get _campoDaVezAgora {
    final campos = <(String, bool)>[
      ('local', _localController.text.trim().isNotEmpty),
      ('produtos', _produtosController.text.trim().isNotEmpty),
    ];
    for (final c in campos) {
      if (!c.$2) return c.$1;
    }
    return null;
  }

  /// Campo da vez mostrado: com o teclado aberto fica parado (não pula
  /// enquanto o usuário digita); ao fechar, vai para o próximo vazio.
  String? _campoDaVez;

  /// Tocou no Confirmar com campo vazio: os vazios ficam com a borda
  /// vermelha (sem aviso um a um) até serem preenchidos.
  bool _marcarFaltando = false;

  Set<String> get _faltando => {
    if (_localController.text.trim().isEmpty) 'local',
    if (_produtosController.text.trim().isEmpty) 'produtos',
  };

  /// Vermelho do obrigatório vazio: mesma espessura do azul do campo da vez.
  static const _vermelho = Color(0xFFE53935);

  /// Borda vermelha (obrigatório vazio depois do Confirmar) ou a azul do
  /// campo da vez.
  Widget _daVez(String campo, Widget filho) {
    if (_marcarFaltando && _faltando.contains(campo)) {
      return DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: _vermelho, width: 2),
        ),
        child: filho,
      );
    }
    return CampoDaVez(ativo: _campoDaVez == campo, child: filho);
  }

  bool _tecladoAntes = false;

  @override
  Widget build(BuildContext context) {
    final tecladoAberto = MediaQuery.viewInsetsOf(context).bottom > 0;
    // teclado acabou de abrir: leva o campo em edição para a parte visível
    // (nos Produtos e Quantidades, rola também até os botões)
    if (tecladoAberto && !_tecladoAntes) {
      rolarAteCampoEmFoco();
      if (_produtosFoco.hasFocus) _mostrarBotoes();
    }
    // fechou o teclado (ex.: seta de voltar): o campo sai de edição, para a
    // borda azul ir para o próximo vazio
    if (!tecladoAberto && _tecladoAntes) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && MediaQuery.viewInsetsOf(context).bottom == 0) {
          FocusManager.instance.primaryFocus?.unfocus();
        }
      });
    }
    _tecladoAntes = tecladoAberto;
    if (!tecladoAberto) _campoDaVez = _campoDaVezAgora;
    // tocou num campo que não é o da vez: a borda azul sai do outro (fica só
    // a borda do campo em edição)
    final emEdicao = _localFoco.hasFocus
        ? 'local'
        : _produtosFoco.hasFocus
        ? 'produtos'
        : null;
    if (emEdicao != null && _campoDaVez != emEdicao) _campoDaVez = null;
    // "voltar" do Android = (x): fecha devolvendo a lista do jeito que está
    // (sem isso o modal fechava sem devolver nada e a lista se perdia)
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (saiu, _) {
        if (!saiu) {
          Navigator.pop(context, <String, dynamic>{'movimentos': _movimentos});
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
            // folga em cima e à direita: o (x) fica inteiro dentro da área
            // que aceita toque (antes só um quarto dele respondia)
            Padding(
              padding: const EdgeInsets.only(top: 10, right: 10),
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.grey[200],
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 14, 44, 6),
                      child: Text(
                        _editando == null
                            ? 'Chegada / Saída'
                            : '${_nome(_editando!)} — editando',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 18,
                          color: _azulTitulo,
                        ),
                      ),
                    ),
                    Flexible(
                      child: SingleChildScrollView(
                        controller: _rolagem,
                        padding: EdgeInsets.fromLTRB(
                          12,
                          4,
                          12,
                          tecladoAberto ? 160 : 12,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // opções lado a lado: sem a borda do campo da vez
                            _opcoesTipo(),
                            // "De onde veio" (Chegada) / "Para onde foi" (Saída)
                            if (_tipo != null) ...[
                              const SizedBox(height: 12),
                              _daVez(
                                'local',
                                CampoTextoTopo(
                                  rotulo: _rotuloLocal,
                                  corRotulo: _corRotulo,
                                  controller: _localController,
                                  focusNode: _localFoco,
                                  textCapitalization:
                                      TextCapitalization.sentences,
                                ),
                              ),
                            ],
                            // Produtos e o Confirmar só depois de escolher
                            // Chegada ou Saída
                            if (_tipo != null) ...[
                              const SizedBox(height: 12),
                              _daVez(
                                'produtos',
                                CampoTextoTopo(
                                  rotulo: 'Produtos e Quantidades',
                                  corRotulo: _corRotulo,
                                  controller: _produtosController,
                                  focusNode: _produtosFoco,
                                  altura: null,
                                  linhas: 3,
                                  textCapitalization:
                                      TextCapitalization.sentences,
                                ),
                              ),
                              const SizedBox(height: 14),
                              if (_editando == null)
                                // sempre ativo: faltando campo, marca em vermelho
                                _botao(
                                  'Confirmar',
                                  _confirmar,
                                  chave: _chaveBotoes,
                                )
                              else
                                Row(
                                  key: _chaveBotoes,
                                  children: [
                                    Expanded(
                                      child: _botao(
                                        'Confirmar Edição',
                                        _confirmar,
                                        cor: _azulBotao,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: _botao(
                                        'Cancelar',
                                        _cancelarEdicao,
                                        cor: const Color(0xFFE9ECEF),
                                        corTexto: const Color(0xFF333333),
                                      ),
                                    ),
                                  ],
                                ),
                            ],
                            if (_movimentos.isNotEmpty) _listaMovimentos(),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            // (x) no canto: fecha; os lançamentos da lista valem do jeito que
            // estão (só o que está nos campos e não foi confirmado se perde)
            Positioned(
              top: 0,
              right: 0,
              child: Material(
                color: _azulTitulo,
                shape: const CircleBorder(
                  side: BorderSide(color: Colors.white, width: 2),
                ),
                elevation: 3,
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () => Navigator.pop(context, <String, dynamic>{
                    'movimentos': _movimentos,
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

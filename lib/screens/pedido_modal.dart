import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../services/resumo_diario_service.dart';
import '../utils/rolar_ate_foco.dart';
import '../widgets/campo_da_vez_widget.dart';
import '../widgets/campo_topo_widget.dart';

/// Modal "Pedido" do Resumo Diário (Seção 7 — Solicitação de Produtos, card
/// "Adicionar Produtos"). Mesmo visual e funcionamento dos modais das Seções
/// 5 e 6: fundo cinza, (x) no canto, conteúdo com rolagem, botão verde que
/// guarda o pedido na lista de baixo (editar e excluir, o último no topo).
///
/// Campos: Tipo (um só: as modalidades de produto do cadastro, mais
/// "Serviço Externo" e "Outros"), Descrição e Quantidade, os dois com exemplos de
/// acordo com o tipo. Devolve { pedidos } ao fechar pelo (x).
class PedidoModal extends StatefulWidget {
  /// Pedidos já incluídos (editar); null = nenhum.
  final List<Map<String, dynamic>>? pedidos;

  /// Banco da conta: as opções do Tipo (modalidades de produto) vêm do
  /// servidor.
  final String bd;

  const PedidoModal({super.key, this.pedidos, required this.bd});

  @override
  State<PedidoModal> createState() => _PedidoModalState();
}

class _PedidoModalState extends State<PedidoModal> {
  static const _azulTitulo = Color(0xFF18385F);
  static const _azulBotao = Color(0xFF007AFF);
  static const _verde = Color(0xFF4CAF50);
  static final _corRotulo = Colors.blueGrey[800]!;

  /// Opções do Tipo (nome, exemplo da Descrição, exemplo da Quantidade): as
  /// modalidades de produto do cadastro (tbl_modalidade_produto, do
  /// servidor) e, no fim, "Serviço Externo" e "Outros", que não ficam na
  /// tabela — são só do Resumo.
  List<(String, String, String)> _tipos = [];

  /// Código da modalidade de cada opção do Tipo (os dois do fim não têm).
  final Map<String, int> _modalidadeDe = {};
  bool _carregandoTipos = true;
  bool _erroTipos = false;

  static const _tiposDoResumo = <(String, String, String)>[
    (
      'Serviço Externo',
      'Ex: Conserto de..., Veterinário, Mecânico',
      'Ex: 1 visita',
    ),
    ('Outros', 'Ex: Descreva o que precisa', 'Ex: 1 unidade'),
  ];

  /// Exemplos (Descrição, Quantidade) de cada modalidade, pelo nome.
  static (String, String) _exemplosDaModalidade(String nome) {
    final n = nome.toUpperCase();
    if (n.contains('NUTRI')) {
      return ('Ex: Sal mineral, Ureia, Fubá, Soja', 'Ex: 10 sacos de 30 kg');
    }
    if (n.contains('SANID')) {
      return (
        'Ex: Ivermectina, Antibiótico, Vermífugo',
        'Ex: 5 frascos, 2 caixas',
      );
    }
    if (n.contains('GENET') || n.contains('GENÉT')) {
      return ('Ex: Sêmen, Embrião', 'Ex: 10 doses');
    }
    if (n.contains('REPROD')) {
      return ('Ex: Implante, Hormônio, Luvas', 'Ex: 50 unidades');
    }
    if (n.contains('INSTAL')) {
      return ('Ex: Arame, Mourão, Cimento, Pregos', 'Ex: 5 rolos, 20 unidades');
    }
    if (n.contains('AGRIC')) {
      return ('Ex: Semente, Adubo, Defensivo', 'Ex: 10 sacos');
    }
    if (n.contains('MAQUIN') || n.contains('EQUIP')) {
      return ('Ex: Bomba, Roçadeira, Peça de reposição', 'Ex: 1 unidade');
    }
    if (n.contains('PASTAG')) {
      return ('Ex: Semente de capim, Calcário', 'Ex: 20 sacos');
    }
    return ('Ex: Descreva o produto', 'Ex: 1 unidade');
  }

  /// "MAQUINÁRIOS E EQUIPAMENTOS" -> "Maquinários e Equipamentos".
  static String _nomeBonito(String nome) {
    const minusculas = {'e', 'de', 'da', 'do', 'das', 'dos'};
    final palavras = nome.trim().toLowerCase().split(RegExp(r'\s+'));
    return [
      for (var i = 0; i < palavras.length; i++)
        if (i > 0 && minusculas.contains(palavras[i]))
          palavras[i]
        else if (palavras[i].isEmpty)
          ''
        else
          palavras[i][0].toUpperCase() + palavras[i].substring(1),
    ].join(' ');
  }

  /// Busca as modalidades no servidor (o Resumo só funciona online) e monta
  /// as opções do Tipo.
  Future<void> _carregarTipos() async {
    final r = await ResumoDiarioService.instance.modalidadesProduto(widget.bd);
    if (!mounted) return;
    setState(() {
      _carregandoTipos = false;
      _erroTipos = r == null;
      _produtosCadastro = r?.produtos ?? const [];
      _modalidadeDe.clear();
      _tipos = [
        for (final m
            in r?.modalidades ?? const <({int id, String descricao})>[])
          () {
            final nome = _nomeBonito(m.descricao);
            _modalidadeDe[nome] = m.id;
            final ex = _exemplosDaModalidade(m.descricao);
            return (nome, ex.$1, ex.$2);
          }(),
        ..._tiposDoResumo,
      ];
    });
  }

  /// Urgência do pedido (uma, obrigatório) e a cor da bolinha.
  static const _urgencias = <(String, Color?)>[
    ('Até amanhã', Color(0xFFE53935)),
    ('Semana que vem', Color(0xFFFDD835)),
    ('Manutenção de estoque', Color(0xFF43A047)),
    ('Outro', null),
  ];

  /// Cor da bolinha da urgência (null = branca, só o contorno).
  static Color? _corUrgencia(String? urgencia) {
    for (final u in _urgencias) {
      if (u.$1 == urgencia) return u.$2;
    }
    return null;
  }

  String? _tipo;
  bool _tipoAberto = false;

  /// Produtos ativos da tbl_produto (com a modalidade de cada um) e o
  /// Produto escolhido: o select Produto só aparece quando a Modalidade
  /// escolhida tem produto cadastrado; sem produto, o próximo é a Descrição.
  List<({int id, String descricao, int modalidade, String apresentacao})>
  _produtosCadastro = const [];
  String? _produto;
  int? _produtoId;
  bool _produtoAberto = false;

  /// Produtos da Modalidade escolhida (vazio = sem o select Produto).
  List<({int id, String descricao, int modalidade, String apresentacao})>
  get _produtosDaModalidade {
    final id = _modalidadeDe[_tipo];
    if (id == null) return const [];
    return [
      for (final p in _produtosCadastro)
        if (p.modalidade == id) p,
    ];
  }

  bool get _comProduto => _produtosDaModalidade.isNotEmpty;

  /// Última opção do select Produto: produto que não está no cadastro.
  static const _produtoOutro = 'Outro';

  /// Descrição na tela (e obrigatória): modalidade sem produto cadastrado
  /// (e Serviço Externo e Outros) ou Produto "Outro".
  bool get _comDescricao => !_comProduto || _produto == _produtoOutro;

  /// O item da lista do select Produto está escolhido? (o "Outro" tem id 0)
  bool _produtoEscolhido(int id) =>
      id == 0 ? _produto == _produtoOutro : id == _produtoId;

  /// Escolheu um produto do cadastro (não o "Outro"): a Quantidade vira
  /// número inteiro e a apresentação dele aparece ao lado.
  bool get _produtoDoCadastro => _comProduto && _produtoId != null;

  /// Apresentação do produto escolhido ("Saco 25 Kg"); vazio = sem.
  String get _apresentacao {
    for (final p in _produtosDaModalidade) {
      if (p.id == _produtoId) return p.apresentacao;
    }
    return '';
  }

  /// Quantidade gravada: com produto do cadastro, o número e a apresentação
  /// ("10 Saco 25 Kg"); sem, o texto digitado.
  String get _quantidadeGravada {
    final q = _qtdeController.text.trim();
    if (!_produtoDoCadastro || _apresentacao.isEmpty) return q;
    return '$q $_apresentacao';
  }

  String? _urgencia;

  /// Urgência "Outro": descrição obrigatória.
  final _urgenciaOutroController = TextEditingController();
  final _urgenciaOutroFoco = FocusNode();
  final _descricaoController = TextEditingController();
  final _descricaoFoco = FocusNode();
  final _qtdeController = TextEditingController();
  final _qtdeFoco = FocusNode();

  /// Pedidos já confirmados, na ordem em que foram incluídos.
  final List<Map<String, dynamic>> _pedidos = [];

  /// Pedido da lista em edição (índice em [_pedidos]); null = novo.
  int? _editando;

  final _rolagem = ScrollController();

  /// Exemplos (Descrição, Quantidade) do tipo escolhido.
  (String, String) get _exemplos {
    for (final t in _tipos) {
      if (t.$1 == _tipo) return (t.$2, t.$3);
    }
    return ('', '');
  }

  @override
  void initState() {
    super.initState();
    // digitou: o campo da vez e o Confirmar acompanham
    for (final c in [
      _descricaoController,
      _qtdeController,
      _urgenciaOutroController,
    ]) {
      c.addListener(() {
        if (mounted) setState(() {});
      });
    }
    for (final p in widget.pedidos ?? const []) {
      _pedidos.add(Map<String, dynamic>.from(p));
    }
    _carregarTipos();
    // foi para a Descrição ou a Quantidade: fecha a lista do Tipo
    void fecharTipo() {
      if ((_tipoAberto || _produtoAberto) &&
          (_descricaoFoco.hasFocus || _qtdeFoco.hasFocus)) {
        setState(() {
          _tipoAberto = false;
          _produtoAberto = false;
        });
      }
    }

    _descricaoFoco.addListener(fecharTipo);
    _qtdeFoco.addListener(fecharTipo);
    _urgenciaOutroFoco.addListener(() {
      if ((_tipoAberto || _produtoAberto) && _urgenciaOutroFoco.hasFocus) {
        setState(() {
          _tipoAberto = false;
          _produtoAberto = false;
        });
      }
    });
  }

  @override
  void dispose() {
    _descricaoController.dispose();
    _descricaoFoco.dispose();
    _qtdeController.dispose();
    _qtdeFoco.dispose();
    _urgenciaOutroController.dispose();
    _urgenciaOutroFoco.dispose();
    _rolagem.dispose();
    super.dispose();
  }

  void _limpar() {
    _marcarFaltando = false;
    _tipo = null;
    _tipoAberto = false;
    _produto = null;
    _produtoId = null;
    _produtoAberto = false;
    _descricaoController.clear();
    _qtdeController.clear();
    _urgencia = null;
    _urgenciaOutroController.clear();
  }

  /// "Confirmar Pedido" (ou "Confirmar Edição"): guarda o pedido na lista
  /// (ou grava o editado) e limpa os campos.
  Future<void> _confirmar() async {
    FocusManager.instance.primaryFocus?.unfocus();
    // faltando campo: sem aviso, os vazios ficam com a borda vermelha
    if (_faltando.isNotEmpty) {
      setState(() {
        _marcarFaltando = true;
        _tipoAberto = false;
        _produtoAberto = false;
      });
      return;
    }
    setState(() {
      final pedido = <String, dynamic>{
        'tipo': _tipo,
        // código da modalidade (Serviço Externo e Outros não têm)
        if (_modalidadeDe[_tipo] != null) 'modalidade': _modalidadeDe[_tipo],
        // Produto (tbl_produto) quando a modalidade tem produto cadastrado
        if (_comProduto) 'produto': _produto,
        if (_comProduto) 'produto_id': _produtoId,
        // produto do cadastro não tem Descrição: a lista mostra o nome dele
        'descricao': !_comDescricao
            ? (_produto ?? '')
            : _descricaoController.text.trim(),
        // com produto do cadastro: "10 Saco 25 Kg" (o web mostra assim) e,
        // separados, o número e a apresentação
        'quantidade': _quantidadeGravada,
        if (_produtoDoCadastro) ...{
          'quantidade_numero': int.tryParse(_qtdeController.text.trim()),
          'apresentacao': _apresentacao,
        },
        'urgencia': _urgencia,
        if (_urgencia == 'Outro')
          'urgencia_descricao': _urgenciaOutroController.text.trim(),
      };
      if (_editando != null) {
        // edição: mantém o código único do pedido e a marca de "já está no
        // Trello" (o link gravado na web aponta para esse código)
        final original = _pedidos[_editando!];
        pedido['uuid'] = original['uuid'] ?? const Uuid().v4();
        if (original['trello'] == true) pedido['trello'] = true;
        _pedidos[_editando!] = pedido;
        _editando = null;
      } else {
        // código único do pedido: liga o pedido ao link do Trello gravado na
        // tela web Solicitações (tbl_solicitacao_trello)
        pedido['uuid'] = const Uuid().v4();
        _pedidos.add(pedido);
      }
      _limpar();
    });
  }

  /// Editar um pedido da lista: os dados dele voltam para os campos.
  void _editar(int n) {
    FocusManager.instance.primaryFocus?.unfocus();
    final p = _pedidos[n];
    setState(() {
      _editando = n;
      _limpar();
      _tipo = p['tipo']?.toString();
      _produto = p['produto']?.toString();
      _produtoId = (p['produto_id'] as num?)?.toInt();
      // produto do cadastro: a descrição é o nome dele (o campo fica vazio)
      _descricaoController.text =
          p['produto'] != null && p['produto'] != _produtoOutro
          ? ''
          : '${p['descricao'] ?? ''}';
      // produto do cadastro: volta só o número (a apresentação vem dele)
      _qtdeController.text = p['quantidade_numero'] != null
          ? '${p['quantidade_numero']}'
          : '${p['quantidade'] ?? ''}';
      _urgencia = p['urgencia']?.toString();
      _urgenciaOutroController.text = '${p['urgencia_descricao'] ?? ''}';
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

  /// Excluir um pedido da lista (pergunta antes). Pedido que já foi enviado
  /// para o Trello (tem link gravado na web) não pode ser excluído.
  Future<void> _excluir(int n) async {
    FocusManager.instance.primaryFocus?.unfocus();
    if (_pedidos[n]['trello'] == true) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text(
            'Excluir Pedido',
            style: TextStyle(fontSize: 17, color: _azulTitulo),
          ),
          content: Text(
            'O Pedido ${n + 1} já foi enviado para o Trello e não pode ser excluído.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('OK'),
            ),
          ],
        ),
      );
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text(
          'Excluir Pedido',
          style: TextStyle(fontSize: 17, color: _azulTitulo),
        ),
        content: Text('Excluir o Pedido ${n + 1}?'),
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
      _pedidos.removeAt(n);
      if (_editando != null && _editando! > n) _editando = _editando! - 1;
    });
  }

  /// Select "Tipo" (um só) com a lista aberta embaixo do próprio campo: um
  /// toque escolhe e fecha.
  Widget _selectTipo() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      CampoValorTopo(
        rotulo: 'Modalidade',
        corRotulo: _corRotulo,
        valor: _tipo ?? '',
        icone: Icon(
          _tipoAberto ? Icons.arrow_drop_up : Icons.arrow_drop_down,
          color: _corRotulo,
        ),
        onTap: () {
          FocusManager.instance.primaryFocus?.unfocus();
          setState(() {
            _tipoAberto = !_tipoAberto;
            _produtoAberto = false;
          });
        },
      ),
      if (_tipoAberto)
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
              if (_carregandoTipos || _erroTipos)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    _carregandoTipos
                        ? 'Carregando os tipos...'
                        : 'Não foi possível buscar os tipos. Verifique a '
                              'internet, feche e abra o modal de novo.',
                    style: TextStyle(fontSize: 13, color: _corRotulo),
                  ),
                ),
              for (final t in _tipos)
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Material(
                    color: t.$1 == _tipo
                        ? const Color(0xFFD6E8FA)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(6),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(6),
                      onTap: () => setState(() {
                        // trocou a modalidade: o produto escolhido sai
                        if (t.$1 != _tipo) {
                          _produto = null;
                          _produtoId = null;
                        }
                        _tipo = t.$1;
                        _tipoAberto = false;
                      }),
                      child: Container(
                        height: 40,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                t.$1,
                                style: TextStyle(
                                  fontSize: 14,
                                  color: t.$1 == _tipo
                                      ? _azulTitulo
                                      : Colors.black87,
                                ),
                              ),
                            ),
                            if (t.$1 == _tipo)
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
    ],
  );

  /// Select "Produto" (um só): os produtos da Modalidade escolhida, com a
  /// lista aberta embaixo do próprio campo, como a Modalidade.
  Widget _selectProduto() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      CampoValorTopo(
        rotulo: 'Produto',
        corRotulo: _corRotulo,
        valor: _produto ?? '',
        icone: Icon(
          _produtoAberto ? Icons.arrow_drop_up : Icons.arrow_drop_down,
          color: _corRotulo,
        ),
        onTap: () {
          FocusManager.instance.primaryFocus?.unfocus();
          setState(() {
            _produtoAberto = !_produtoAberto;
            _tipoAberto = false;
          });
        },
      ),
      if (_produtoAberto)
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
              // no fim, "Outro": produto que não está no cadastro (abre
              // a Descrição)
              for (final p in [
                ..._produtosDaModalidade,
                (
                  id: 0,
                  descricao: _produtoOutro,
                  modalidade: 0,
                  apresentacao: '',
                ),
              ])
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Material(
                    color: _produtoEscolhido(p.id)
                        ? const Color(0xFFD6E8FA)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(6),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(6),
                      onTap: () => setState(() {
                        _produto = p.descricao;
                        _produtoId = p.id == 0 ? null : p.id;
                        _produtoAberto = false;
                        // produto do cadastro: Quantidade só número inteiro
                        // (o que não for número sai)
                        if (_produtoId != null &&
                            int.tryParse(_qtdeController.text.trim()) == null) {
                          _qtdeController.clear();
                        }
                      }),
                      child: Container(
                        height: 40,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                p.descricao,
                                style: TextStyle(
                                  fontSize: 14,
                                  color: _produtoEscolhido(p.id)
                                      ? _azulTitulo
                                      : Colors.black87,
                                ),
                              ),
                            ),
                            if (_produtoEscolhido(p.id))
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
    ],
  );

  /// Bolinha da urgência com contorno escuro (sem cor = branca).
  Widget _bolinha(Color? cor, double tamanho) => Container(
    width: tamanho,
    height: tamanho,
    decoration: BoxDecoration(
      color: cor ?? Colors.white,
      shape: BoxShape.circle,
      border: Border.all(color: Colors.black87, width: 1),
    ),
  );

  /// Urgência (uma só) em 2 x 2: bolinha colorida e o texto, no mesmo padrão
  /// dos botões de andamento do Serviço — sem efeito de toque.
  Widget _opcoesUrgencia() {
    Widget opcao((String, Color?) u) => Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          FocusManager.instance.primaryFocus?.unfocus();
          setState(() {
            _urgencia = u.$1;
            _tipoAberto = false;
          });
          // editando um da lista: só escolhe (confirma no "Confirmar
          // Edição")
          if (_editando != null) return;
          // "Outro" ainda pede a descrição: fica marcado e confirma no
          // botão que aparece embaixo dela
          if (u.$1 == 'Outro') return;
          // incluindo: tocar na urgência já confirma o pedido (não há mais
          // o botão "Confirmar Pedido"). Faltando campo: os vazios ficam em
          // vermelho e a urgência volta a ficar desmarcada (não foi gravado)
          final faltou = _faltando.isNotEmpty;
          _confirmar();
          if (faltou) setState(() => _urgencia = null);
        },
        child: Container(
          height: 60,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(
            color: _urgencia == u.$1
                ? const Color(0xFFCFE5FA)
                : const Color(0xFFF9FCFF),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _bolinha(u.$2, 14),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  u.$1,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  style: TextStyle(
                    fontFamily: 'FuturaStdMedium',
                    fontSize: 13,
                    color: _corRotulo,
                    shadows: [
                      Shadow(color: _corRotulo, offset: const Offset(0.4, 0)),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 6),
          child: Text(
            'Urgência',
            style: TextStyle(fontSize: 14, color: _corRotulo),
          ),
        ),
        // opções lado a lado: sem a borda do campo da vez; faltando no
        // Confirmar, o grupo fica com a borda vermelha
        _daVez(
          'urgencia',
          Column(
            children: [
              Row(
                children: [
                  opcao(_urgencias[0]),
                  const SizedBox(width: 8),
                  opcao(_urgencias[1]),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  opcao(_urgencias[2]),
                  const SizedBox(width: 8),
                  opcao(_urgencias[3]),
                ],
              ),
            ],
          ),
        ),
        // "Outro": descrever a urgência (obrigatório)
        if (_urgencia == 'Outro') ...[
          const SizedBox(height: 8),
          _daVez(
            'urgencia_outro',
            CampoTextoTopo(
              rotulo: 'Descreva a urgência',
              corRotulo: _corRotulo,
              controller: _urgenciaOutroController,
              focusNode: _urgenciaOutroFoco,
              textCapitalization: TextCapitalization.sentences,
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

  /// Lista dos pedidos, com rolagem, do último para o primeiro: "Pedido N",
  /// a descrição, a quantidade e os ícones de editar e excluir.
  Widget _listaPedidos() {
    final estilo = TextStyle(fontSize: 11, color: _corRotulo);
    final linhas = <TableRow>[];
    for (var n = _pedidos.length - 1; n >= 0; n--) {
      final p = _pedidos[n];
      final topo = linhas.isNotEmpty ? 8.0 : 2.0;
      linhas.add(
        TableRow(
          // o pedido em edição fica em azul claro
          decoration: n == _editando
              ? const BoxDecoration(color: Color(0xFFD6E8FA))
              : null,
          children: [
            Padding(
              padding: EdgeInsets.only(top: topo, right: 8),
              // bolinha com a cor da urgência na frente do "Pedido N"
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _bolinha(_corUrgencia(p['urgencia']?.toString()), 9),
                  const SizedBox(width: 5),
                  Text('Pedido ${n + 1}', style: estilo),
                ],
              ),
            ),
            Padding(
              padding: EdgeInsets.only(top: topo, right: 6),
              child: Text('${p['descricao'] ?? ''}', style: estilo),
            ),
            Padding(
              padding: EdgeInsets.only(top: topo, right: 4),
              child: Text('${p['quantidade'] ?? ''}', style: estilo),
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
            // a descrição fica com o que sobrar; a quantidade (texto livre)
            // ocupa no máximo 35% da linha, senão um texto comprido toma o
            // espaço da descrição (as duas quebram se precisar)
            columnWidths: const {
              1: FlexColumnWidth(),
              2: MinColumnWidth(
                IntrinsicColumnWidth(),
                FractionColumnWidth(0.35),
              ),
            },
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
  }) => SizedBox(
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
  /// vazio, na ordem da tela; as opções da Urgência ficam de fora (sem
  /// borda) e são conferidas no toque do Confirmar. null = campos
  /// preenchidos (Confirmar ativo).
  String? get _campoDaVezAgora {
    final campos = <(String, bool)>[
      ('tipo', _tipo != null),
      if (_comProduto) ('produto', _produto != null),
      if (_comDescricao)
        ('descricao', _descricaoController.text.trim().isNotEmpty),
      ('quantidade', _qtdeController.text.trim().isNotEmpty),
      if (_urgencia == 'Outro')
        ('urgencia_outro', _urgenciaOutroController.text.trim().isNotEmpty),
    ];
    for (final c in campos) {
      if (!c.$2) return c.$1;
    }
    return null;
  }

  /// Campo da vez mostrado: com o teclado aberto fica parado (não pula
  /// enquanto o usuário digita); ao fechar, vai para o próximo vazio.
  String? _campoDaVez;

  /// Tocou no Confirmar com campo obrigatório vazio: os vazios ficam com a
  /// borda vermelha (sem aviso um a um) até serem preenchidos.
  bool _marcarFaltando = false;

  /// Obrigatórios ainda vazios (a Urgência entra como grupo).
  Set<String> get _faltando => {
    if (_tipo == null) 'tipo',
    if (_comProduto && _produto == null) 'produto',
    if (_comDescricao && _descricaoController.text.trim().isEmpty) 'descricao',
    if (_qtdeController.text.trim().isEmpty) 'quantidade',
    if (_urgencia == null) 'urgencia',
    if (_urgencia == 'Outro' && _urgenciaOutroController.text.trim().isEmpty)
      'urgencia_outro',
  };

  /// Vermelho do obrigatório vazio: mesma espessura do azul do campo da vez.
  static const _vermelho = Color(0xFFE53935);

  /// Borda vermelha (obrigatório vazio depois do Confirmar) ou a azul do
  /// campo da vez.
  Widget _daVez(String campo, Widget filho) {
    // incluindo, a urgência nunca fica vermelha: tocar nela é o que confirma
    // (desmarcada porque faltou outro campo, não é ela que falta)
    final semVermelho = campo == 'urgencia' && _editando == null;
    if (_marcarFaltando && !semVermelho && _faltando.contains(campo)) {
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
    if (tecladoAberto && !_tecladoAntes) rolarAteCampoEmFoco();
    _tecladoAntes = tecladoAberto;
    if (!tecladoAberto) _campoDaVez = _campoDaVezAgora;
    final exemplos = _exemplos;
    // "voltar" do Android = (x): fecha devolvendo a lista do jeito que está
    // (sem isso o modal fechava sem devolver nada e a lista se perdia)
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (saiu, _) {
        if (!saiu) {
          Navigator.pop(context, <String, dynamic>{'pedidos': _pedidos});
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
                            ? 'Pedido'
                            : 'Pedido ${_editando! + 1} — editando',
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
                            _daVez('tipo', _selectTipo()),
                            // Produto: só quando a Modalidade tem produto
                            // cadastrado (senão o próximo é a Descrição)
                            if (_comProduto) ...[
                              const SizedBox(height: 12),
                              _daVez('produto', _selectProduto()),
                            ],
                            // Descrição só sem Produto cadastrado na modalidade
                            // (e no Serviço Externo e Outros); exemplos de
                            // acordo com a modalidade
                            if (_comDescricao) ...[
                              const SizedBox(height: 12),
                              _daVez(
                                'descricao',
                                CampoTextoTopo(
                                  rotulo: 'Descrição',
                                  corRotulo: _corRotulo,
                                  controller: _descricaoController,
                                  focusNode: _descricaoFoco,
                                  dica: exemplos.$1.isEmpty
                                      ? null
                                      : exemplos.$1,
                                  altura: null,
                                  linhas: 2,
                                  textCapitalization:
                                      TextCapitalization.sentences,
                                ),
                              ),
                            ],
                            const SizedBox(height: 12),
                            // produto do cadastro: Quantidade (número inteiro)
                            // menor e, na mesma linha, a apresentação dele
                            if (_produtoDoCadastro)
                              Row(
                                children: [
                                  SizedBox(
                                    width: 120,
                                    child: _daVez(
                                      'quantidade',
                                      CampoTextoTopo(
                                        rotulo: 'Quantidade',
                                        corRotulo: _corRotulo,
                                        controller: _qtdeController,
                                        focusNode: _qtdeFoco,
                                        dica: 'Ex: 10',
                                        altura: 64,
                                        keyboardType: TextInputType.number,
                                        inputFormatters: [
                                          FilteringTextInputFormatter
                                              .digitsOnly,
                                        ],
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      _apresentacao,
                                      style: TextStyle(
                                        fontSize: 15,
                                        color: _corRotulo,
                                      ),
                                    ),
                                  ),
                                ],
                              )
                            else
                              _daVez(
                                'quantidade',
                                CampoTextoTopo(
                                  rotulo: 'Quantidade',
                                  corRotulo: _corRotulo,
                                  controller: _qtdeController,
                                  focusNode: _qtdeFoco,
                                  dica: exemplos.$2.isEmpty
                                      ? null
                                      : exemplos.$2,
                                  altura: 64,
                                ),
                              ),
                            const SizedBox(height: 12),
                            // tocar na urgência confirma o pedido novo (na
                            // edição, só escolhe)
                            _opcoesUrgencia(),
                            // pedido novo com "Outro": depois de descrever a
                            // urgência, confirma aqui
                            if (_editando == null && _urgencia == 'Outro') ...[
                              const SizedBox(height: 14),
                              _botao('Confirmar Pedido', _confirmar),
                            ],
                            // editando um da lista: Confirmar Edição e
                            // Cancelar, como antes
                            if (_editando != null) ...[
                              const SizedBox(height: 14),
                              Row(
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
                            const SizedBox(height: 4),
                            if (_pedidos.isNotEmpty) _listaPedidos(),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            // (x) no canto: fecha; os pedidos da lista valem do jeito que estão
            // (só o que está nos campos e não foi confirmado se perde)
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
                    'pedidos': _pedidos,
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

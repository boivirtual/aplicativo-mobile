import 'dart:async';
import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/daos/mapa_gado_dao.dart';
import '../utils/mapa_tabuleiro_calculo.dart';
import '../services/connectivity_service.dart';
import '../services/mapa_gado_sync_service.dart';
import '../services/resumo_diario_service.dart';
import '../utils/app_alert.dart';
import '../utils/estilo_app.dart';
import '../utils/calendario_pt_br.dart';
import '../utils/resumo_diario_texto.dart';
import '../widgets/campo_da_vez_widget.dart';
import '../widgets/campo_topo_widget.dart';
import 'chuva_screen.dart';
import 'mapa_screen.dart';
import 'chegada_saida_modal.dart';
import 'mistura_modal.dart';
import 'pedido_modal.dart';
import 'remedio_modal.dart';
import 'servico_modal.dart';
import '../widgets/indicador_conectividade_widget.dart';

/// "Resumo Diário da Fazenda": conferência, por usuário logado, dos
/// serviços feitos na fazenda no dia. São 10 seções, mostradas uma de cada
/// vez; o usuário só avança (Próximo) depois de preencher a seção atual.
///
/// Por enquanto só a Seção 1 (Identificação): data (hoje, pode ser anterior,
/// nunca futura), fazenda (as do usuário; uma só já vem escolhida) e o
/// responsável (o usuário logado, sem digitar). O Próximo ainda não avança.
class ResumoDiarioScreen extends StatefulWidget {
  /// Seta da Seção 1: volta para a Home do rodapé (null = fecha a tela).
  final VoidCallback? onBack;

  const ResumoDiarioScreen({super.key, this.onBack});

  @override
  State<ResumoDiarioScreen> createState() => _ResumoDiarioScreenState();
}

class _ResumoDiarioScreenState extends State<ResumoDiarioScreen>
    with WidgetsBindingObserver {
  static const _azul = Color(0xFF18385F);
  static const _azulBotao = Color(0xFF007AFF);

  /// Verde do btn-success (botão Finalizar da Seção 9).
  static const _verdeFinalizar = Color(0xFF28A745);
  static final _corRotulo = Colors.blueGrey[800]!;

  static const _totalSecoes = 9;

  /// 0 = tela inicial (escolha da fazenda), antes das seções.
  int _secao = 0;

  // Seção 3 — Conferência de Rebanho
  String? _conferiuGado; // 'todo', 'parte', 'nao'
  final _encontradosController = TextEditingController();
  final _encontradosFoco = FocusNode();
  String? _conferiuPrenhas; // 'sim', 'nao'
  final _obsRebanhoController = TextEditingController();
  final _obsRebanhoFoco = FocusNode();

  /// Rolagem da parte de baixo das seções (para levar a Observação da
  /// Seção 3 para cima do teclado).
  final _rolagem = ScrollController();

  // Seção 7 — Solicitação de Produtos: "Nenhuma solicitação hoje" ou os
  // pedidos do modal "Pedido" (card "Adicionar Produtos"). Um exclui o outro.
  bool _nenhumaSolicitacao = false;
  List<Map<String, dynamic>> _pedidos = [];
  bool get _secao7Completa => _nenhumaSolicitacao || _pedidos.isNotEmpty;

  // Seção 8 — Chegada e Saída de Produtos: "Nenhuma Chegada/Saída hoje" ou
  // os lançamentos do modal "Chegada / Saída" (card "Adicionar Chegada ou
  // Saída"). Um exclui o outro.
  bool _nenhumaChegadaSaida = false;
  List<Map<String, dynamic>> _movimentos = [];
  bool get _secao8Completa => _nenhumaChegadaSaida || _movimentos.isNotEmpty;

  // Seção 9 — Fechamento (a última): uso do trator (início, término e
  // motivos), bomba d'água (início e término) e observações gerais do dia.
  TimeOfDay? _tratorInicio;
  TimeOfDay? _tratorTermino;
  static const _motivosTrator = [
    'Distribuir Nutrição',
    'Carregar material',
    'Carregar água',
    'Limpeza de pasto',
    'Outros',
  ];
  final Set<String> _motivosMarcados = {};
  bool _motivosAberto = false;
  final _outrosMotivosController = TextEditingController();
  TimeOfDay? _bombaInicio;
  TimeOfDay? _bombaTermino;

  /// Equipe do Dia: funcionários da fazenda (do servidor, ao entrar na
  /// Seção 9) e a presença marcada de cada um (uma, obrigatória).
  static const _presencas = [
    'Integral',
    'Meio Período',
    'Falta',
    'Folga Combinada',
  ];
  List<({int id, String nome})>? _equipe;
  bool _carregandoEquipe = false;
  final Map<int, String> _presencaMarcada = {};
  final _obsGeraisController = TextEditingController();

  /// Card "Adicionar Chegada ou Saída": abre o modal com os lançamentos já
  /// incluídos. Com lançamentos o card fica marcado (e sai o "Nenhuma
  /// Chegada/Saída hoje"); com a lista vazia, desmarca.
  Future<void> _abrirChegadaSaida() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final dados = await showDialog<Map<String, dynamic>>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ChegadaSaidaModal(movimentos: _movimentos),
    );
    if (dados == null || !mounted) return;
    setState(() {
      _movimentos = [
        for (final m in (dados['movimentos'] as List? ?? const []))
          Map<String, dynamic>.from(m as Map),
      ];
      if (_movimentos.isNotEmpty) _nenhumaChegadaSaida = false;
    });
  }

  /// Card "Adicionar Produtos": abre o modal "Pedido" com os pedidos já
  /// incluídos. Com pedidos o card fica marcado (e sai o "Nenhuma
  /// solicitação hoje"); com a lista vazia, desmarca.
  Future<void> _abrirPedidos() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final dados = await showDialog<Map<String, dynamic>>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PedidoModal(pedidos: _pedidos, bd: _bd ?? ''),
    );
    if (dados == null || !mounted) return;
    setState(() {
      _pedidos = [
        for (final p in (dados['pedidos'] as List? ?? const []))
          Map<String, dynamic>.from(p as Map),
      ];
      if (_pedidos.isNotEmpty) _nenhumaSolicitacao = false;
    });
  }

  // Seção 6 — Serviços: "Nenhum serviço necessário hoje" ou os serviços do
  // modal "Serviço(s)" (card "Adicionar Serviço"). Um exclui o outro.
  bool _nenhumServico = false;
  List<Map<String, dynamic>> _servicos = [];

  /// Só segue com todos os pendentes do último resumo confirmados.
  bool get _secao6Completa =>
      _pendentes.isEmpty && (_nenhumServico || _servicos.isNotEmpty);

  /// Serviços "Em andamento" / "Será feito" do último resumo ainda não
  /// confirmados: aparecem na tela, um a um; confirmado, vai para a lista
  /// dos serviços do dia e sai daqui.
  List<Map<String, dynamic>> _pendentes = [];

  /// Serviços pendentes já trazidos para esta fazenda e data (busca uma vez
  /// só) e de que dia vieram / quantos (aviso na tela da Seção 6).
  String? _chavePendentes;
  DateTime? _pendentesDe;
  int _pendentesTrazidos = 0;

  /// Ao entrar na Seção 6 (resumo novo): os serviços "Em andamento" e "Será
  /// feito" do último resumo da fazenda vêm para a lista — o usuário edita
  /// o andamento ou exclui no modal. Na alteração de um resumo não busca (a
  /// lista gravada já tem o que ficou).
  Future<void> _trazerServicosPendentes() async {
    final bd = _bd;
    final fazenda = _fazenda;
    if (bd == null || fazenda == null || _alterando) return;
    final dia = _data;
    final chave = '$fazenda|${_formatar(dia)}';
    if (chave == _chavePendentes) return;
    _chavePendentes = chave;
    final r = await ResumoDiarioService.instance.servicosPendentes(
      bd,
      fazenda,
      dia,
    );
    if (!mounted || fazenda != _fazenda || dia != _data) return;
    if (r == null) {
      // tenta de novo na próxima vez que entrar na seção
      _chavePendentes = null;
      await AppAlert.erro(
        context,
        'Não foi possível buscar os serviços em andamento do dia anterior. '
        'Volte e entre de novo na seção para tentar outra vez.',
      );
      return;
    }
    if (r.servicos.isEmpty) return;
    setState(() {
      _pendentes = [for (final s in r.servicos) Map<String, dynamic>.from(s)];
      _pendentesDe = r.de;
      _pendentesTrazidos = r.servicos.length;
    });
  }

  /// Abre o modal com o serviço pendente preenchido: no Confirmar ele entra
  /// na lista do dia (feito, em andamento ou será feito) e sai dos
  /// pendentes; fechando pelo (x) continua pendente.
  Future<void> _confirmarPendente(int n) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final dados = await showDialog<Map<String, dynamic>>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ServicoModal(
        pendente: _pendentes[n],
        bd: _bd ?? '',
        fazenda: _fazenda ?? '',
      ),
    );
    final servico = dados?['pendente'];
    if (servico is! Map || !mounted) return;
    setState(() {
      _servicos = [..._servicos, Map<String, dynamic>.from(servico)];
      _pendentes = [..._pendentes]..removeAt(n);
      _nenhumServico = false;
    });
  }

  /// Nome do serviço pendente: tipo e o que precisa ser feito (ou a
  /// máquina / tipo de limpeza).
  String _tituloServico(Map<String, dynamic> s) {
    final partes = <String>[
      ...List<String>.from(s['acoes'] ?? const []),
      if ((s['tipo_limpeza'] ?? '').toString().isNotEmpty)
        s['tipo_limpeza'].toString(),
      if ((s['maquina'] ?? '').toString().isNotEmpty) s['maquina'].toString(),
    ];
    final tipo = (s['tipo'] ?? '').toString();
    return partes.isEmpty ? tipo : '$tipo — ${partes.join(' / ')}';
  }

  /// Card de um serviço pendente: nome, descrição, pastos, o andamento e o
  /// botão Confirmar (abre o modal).
  Widget _cardPendente(int n) {
    final s = _pendentes[n];
    final andamento = (s['andamento'] ?? '').toString();
    final aFazer = andamento.toLowerCase().startsWith('ser');
    final pastos = [
      for (final p in (s['pastos'] as List? ?? const []))
        ((p as Map)['nome'] ?? '').toString(),
    ].where((p) => p.isNotEmpty).join(', ');
    final descricao = (s['descricao'] ?? '').toString().trim();
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_tituloServico(s), style: _negrito(14, _corRotulo)),
                if (descricao.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(descricao, style: _textoMedio(13, _corRotulo)),
                ],
                if (pastos.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    pastos,
                    style: TextStyle(
                      fontSize: 12,
                      fontStyle: FontStyle.italic,
                      color: Colors.blue[300],
                    ),
                  ),
                ],
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: aFazer
                        ? const Color(0xFFE6F1FB)
                        : const Color(0xFFFAEEDA),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    andamento,
                    style: TextStyle(
                      fontSize: 12,
                      color: aFazer
                          ? const Color(0xFF185FA5)
                          : const Color(0xFF854F0B),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            height: 38,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF007AFF),
                foregroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              onPressed: () => _confirmarPendente(n),
              icon: const Icon(Icons.edit_note, size: 20),
              label: const Text('Confirmar', style: TextStyle(fontSize: 13)),
            ),
          ),
        ],
      ),
    );
  }

  /// Card "Adicionar Serviço": abre o modal com os serviços já incluídos. Ao
  /// fechar vale a lista do modal: com serviços o card fica marcado (e sai o
  /// "Nenhum serviço necessário hoje"); vazia, desmarca.
  Future<void> _abrirServicos() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final dados = await showDialog<Map<String, dynamic>>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ServicoModal(
        servicos: _servicos,
        bd: _bd ?? '',
        fazenda: _fazenda ?? '',
      ),
    );
    if (dados == null || !mounted) return;
    setState(() {
      _servicos = [
        for (final s in (dados['servicos'] as List? ?? const []))
          Map<String, dynamic>.from(s as Map),
      ];
      if (_servicos.isNotEmpty) _nenhumServico = false;
    });
  }

  // pastos onde está a diferença (quando Esperados ≠ Encontrados)
  final Set<int> _pastosDiferenca = {};
  List<MapEntry<int, String>> _pastosFazenda = [];
  String? _pastosDaFazenda; // fazenda dos pastos carregados

  // pastos conferidos (Parte do Gado)
  final Set<int> _pastosConferidos = {};

  /// Animais ativos da fazenda (do servidor, ao entrar na Seção 3): o total
  /// e por pasto. null = ainda não consultado ou falhou.
  int? _animaisFazenda;
  int? _vacasPrenhas;
  Map<int, int> _animaisPorPasto = {};
  bool _carregandoAnimais = false;

  /// Animais Esperados: Gado Todo = todos os ativos da fazenda; Parte do
  /// Gado = soma dos pastos conferidos (null enquanto não escolher nenhum).
  int? get _esperados {
    if (_animaisFazenda == null) return null;
    if (_conferiuGado == 'todo') return _animaisFazenda;
    if (_pastosConferidos.isEmpty) return null;
    return _pastosConferidos.fold<int>(
      0,
      (s, id) => s + (_animaisPorPasto[id] ?? 0),
    );
  }

  /// Ao entrar na Seção 3: consulta no servidor os animais ativos da
  /// fazenda (só online; sem internet ou se falhar, avisa) e carrega os
  /// pastos guardados no aparelho para os selects.
  Future<void> _carregarAnimais() async {
    final fazenda = _fazenda;
    final bd = _bd;
    unawaited(_carregarPastos());
    if (fazenda == null || bd == null || _carregandoAnimais) return;
    setState(() => _carregandoAnimais = true);
    // checagem da internet na hora (o Resumo Diário só funciona online)
    final nivel = await ConnectivityService.instance.verificarAgora();
    String? erro = _mensagemSemInternet(nivel);
    ({int total, int prenhas, Map<int, int> porPasto})? r;
    if (erro == null) {
      r = await ResumoDiarioService.instance.animaisDaFazenda(bd, fazenda);
      if (r == null) {
        erro =
            'Não foi possível consultar os animais da fazenda. Tente '
            'novamente.';
      }
    }
    if (!mounted) return;
    setState(() {
      _carregandoAnimais = false;
      if (r != null && fazenda == _fazenda) {
        _animaisFazenda = r.total;
        _animaisPorPasto = r.porPasto;
        _vacasPrenhas = r.prenhas;
        if (!_temPrenhas) _conferiuPrenhas = null;
        if ((_diferenca ?? 0) == 0) _pastosDiferenca.clear();
      }
    });
    if (erro != null) await AppAlert.erro(context, erro);
  }

  /// Ao entrar na Seção 9: consulta no servidor os funcionários da fazenda
  /// (só online; sem internet ou se falhar, avisa). As presenças já
  /// marcadas continuam para quem ainda está na lista.
  Future<void> _carregarEquipe() async {
    final fazenda = _fazenda;
    final bd = _bd;
    if (fazenda == null || bd == null || _carregandoEquipe) return;
    setState(() => _carregandoEquipe = true);
    final nivel = await ConnectivityService.instance.verificarAgora();
    String? erro = _mensagemSemInternet(nivel);
    List<({int id, String nome})>? lista;
    if (erro == null) {
      lista = await ResumoDiarioService.instance.funcionariosDaFazenda(
        bd,
        fazenda,
      );
      if (lista == null) {
        erro =
            'Não foi possível consultar os funcionários da fazenda. Tente '
            'novamente.';
      }
    }
    if (!mounted) return;
    setState(() {
      _carregandoEquipe = false;
      if (lista != null && fazenda == _fazenda) {
        _equipe = lista;
        final ids = {for (final f in lista) f.id};
        _presencaMarcada.removeWhere((id, _) => !ids.contains(id));
      }
    });
    if (erro != null) await AppAlert.erro(context, erro);
  }

  int? get _encontrados => int.tryParse(_encontradosController.text.trim());

  /// Encontrados − Esperados (null enquanto falta um dos dois).
  int? get _diferenca {
    final e = _esperados, n = _encontrados;
    return e == null || n == null ? null : n - e;
  }

  /// Pastos da fazenda escolhida (do mapa guardado no aparelho).
  Future<void> _carregarPastos() async {
    final fazenda = _fazenda;
    final bd = _bd;
    if (fazenda == null || bd == null || _pastosDaFazenda == fazenda) return;
    final pastos = await MapaGadoDao.instance.pastos(
      bd,
      int.tryParse(fazenda) ?? 0,
      incluirForaTabuleiro: true,
    );
    if (!mounted) return;
    setState(() {
      _pastosDaFazenda = fazenda;
      // sem os pastos de Entrada e Saída (não são pastos de verdade)
      _pastosFazenda = [
        for (final p in pastos)
          if (p.modulo != MapaTabuleiroCalculo.moduloEntradaSaida)
            MapEntry(p.id, p.descricao),
      ];
      bool fora(int id) => !_pastosFazenda.any((p) => p.key == id);
      _pastosDiferenca.removeWhere(fora);
      _pastosConferidos.removeWhere(fora);
    });
  }

  /// Lista para marcar um ou vários pastos ([titulo] no alto), guardados
  /// em [escolhidos] ("Quais pastos foram conferidos?" e "Em quais
  /// pastos está a diferença?"). No OK da diferença (com pastos marcados), a
  /// Observação aparece com o cursor nela, como no Não Conferi.
  Future<void> _escolherPastos(String titulo, Set<int> escolhidos) async {
    FocusManager.instance.primaryFocus?.unfocus();
    await _carregarPastos();
    if (!mounted) return;
    if (_pastosFazenda.isEmpty) {
      await AppAlert.erro(
        context,
        'Os pastos desta fazenda ainda não foram baixados neste aparelho. '
        'Abra o Mapa de Gado com internet e tente de novo.',
      );
      return;
    }
    // Como o selectpicker do web: busca no topo e um toque marca/desmarca
    // a linha (fica destacada, com o ✓), sem caixinhas.
    final marcados = {...escolhidos};
    var busca = '';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) {
          final visiveis = [
            for (final p in _pastosFazenda)
              if (p.value.toUpperCase().contains(busca.toUpperCase())) p,
          ];
          return AlertDialog(
            title: Text(
              titulo,
              style: const TextStyle(fontSize: 16, color: _azul),
            ),
            contentPadding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
            content: SizedBox(
              width: double.maxFinite,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    onChanged: (v) => setModal(() => busca = v.trim()),
                    textCapitalization: TextCapitalization.characters,
                    decoration: InputDecoration(
                      hintText: 'Buscar pasto...',
                      isDense: true,
                      prefixIcon: const Icon(Icons.search, size: 20),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Flexible(
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: visiveis.length,
                      itemBuilder: (context, i) {
                        final p = visiveis[i];
                        final marcado = marcados.contains(p.key);
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 3),
                          child: Material(
                            color: marcado
                                ? const Color(0xFFD6E8FA)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(6),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(6),
                              onTap: () => setModal(() {
                                if (marcado) {
                                  marcados.remove(p.key);
                                } else {
                                  marcados.add(p.key);
                                }
                              }),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 11,
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        p.value,
                                        style: TextStyle(
                                          fontSize: 14,
                                          color: marcado
                                              ? _azul
                                              : Colors.black87,
                                        ),
                                      ),
                                    ),
                                    if (marcado)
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
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancelar'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text('OK (${marcados.length})'),
              ),
            ],
          );
        },
      ),
    );
    if (ok == true && mounted) {
      final daDiferenca =
          identical(escolhidos, _pastosDiferenca) && marcados.isNotEmpty;
      _responderRebanho(() {
        escolhidos
          ..clear()
          ..addAll(marcados);
        // pastos da diferença escolhidos: a Seção 3 está completa e a
        // Observação aparece (o cursor vai para ela)
        if (daDiferenca) _obsLiberada = true;
        // desmarcou todos os pastos conferidos: o Encontrados some e é limpo
        if (identical(escolhidos, _pastosConferidos) && escolhidos.isEmpty) {
          _encontradosController.clear();
        }
        // mudou o total esperado: sem diferença, limpa os pastos dela
        if ((_diferenca ?? 0) == 0) _pastosDiferenca.clear();
      }, focarObs: daDiferenca);
      // pastos conferidos escolhidos (Parte do Gado): com os Animais Esperados
      // na tela, o cursor vai para os Encontrados e o teclado abre
      if (identical(escolhidos, _pastosConferidos) && marcados.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _encontradosFoco.requestFocus();
        });
      }
    }
  }

  /// Ao digitar os totais: se a diferença sumir (iguais ou incompletos), os
  /// pastos marcados são limpos — numa nova diferença, escolhe-se de novo.
  /// Quando os totais passam a bater, a Observação aparece e o cursor vai
  /// para ela (teclado aberto, botões Anterior/Próximo à vista).
  void _totaisMudaram() {
    final batiam = _totaisBatem;
    _responderRebanho(() {
      if ((_diferenca ?? 0) == 0) _pastosDiferenca.clear();
    }, focarObs: !batiam && _totaisBatem);
  }

  /// "Faltaram 6 animais" / "Sobraram 2 animais" (o número mais grosso que
  /// o texto, ver [_textoForte]).
  Widget _fraseDiferenca(int diferenca) {
    final n = diferenca.abs();
    // Faltaram em vermelho (alerta); Sobraram no azul claro padrão do app
    final cor = diferenca < 0 ? Colors.red[700]! : Colors.blue[300]!;
    final verbo = diferenca < 0
        ? (n == 1 ? 'Faltou' : 'Faltaram')
        : (n == 1 ? 'Sobrou' : 'Sobraram');
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Text.rich(
        TextSpan(
          // o azul claro é suave: texto na Medium e o número no negrito
          style: _textoForte(15, cor),
          children: [
            TextSpan(text: '$verbo '),
            TextSpan(text: '$n', style: _negrito(15, cor)),
            TextSpan(text: n == 1 ? ' animal' : ' animais'),
          ],
        ),
      ),
    );
  }

  /// Largura de um campo do tamanho do seu rótulo (fonte do rótulo no meio
  /// do campo + as margens de dentro).
  double _larguraDoRotulo(String rotulo, {double tamanho = 14}) {
    final p = TextPainter(
      text: TextSpan(
        text: rotulo,
        style: DefaultTextStyle.of(context).style.copyWith(fontSize: tamanho),
      ),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    return p.width + 32;
  }

  /// Nomes dos pastos marcados, na ordem da lista.
  String _nomesPastos(Set<int> marcados) => [
    for (final p in _pastosFazenda)
      if (marcados.contains(p.key)) p.value,
  ].join(', ');

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _encontradosController.dispose();
    _obsRebanhoController.dispose();
    _obsRebanhoFoco.dispose();
    _encontradosFoco.dispose();
    _rolagem.dispose();
    _outrasAtividadesController.dispose();
    _outrosMotivosController.dispose();
    _obsGeraisController.dispose();
    super.dispose();
  }

  DateTime _data = _hoje();
  List<MapEntry<String, String>> _fazendas = [];
  String? _fazenda;

  /// Fazendas já lidas do aparelho (até lá, só o "carregando").
  bool _carregado = false;

  /// Nome do usuário logado como veio do login (saudação da tela inicial).
  String _nomeUsuario = '';

  /// Só o primeiro nome, para as saudações da tela ("Olá Rogério!"). O nome
  /// completo continua indo para o servidor e para o WhatsApp.
  String get _primeiroNome => _nomeUsuario.split(RegExp(r'\s+')).first;

  String? _bd;

  /// Atividades diárias da fazenda, ligadas aos programas do app (Chuva,
  /// Mapa de Gado, Nascimento, Morte...). As já registradas no sistema no
  /// dia vão para a Seção 1; as outras, para a Seção 2 (marcar como NÃO).
  static const _atividades = <(String, String, IconData?, String?)>[
    ('choveu', 'Chuva', Icons.water_drop_outlined, null),
    ('mudei_pasto', 'Mudei o Gado de Pasto', Icons.swap_horiz, null),
    ('nutricao', 'Nutrição', Icons.grass, null),
    ('nascimento', 'Nascimento', Icons.child_care, null),
    ('aborto_natimorto', 'Aborto/Natimorto', Icons.warning_amber_rounded, null),
    ('morte', 'Morte', Icons.heart_broken_outlined, null),
  ];
  final Set<String> _atividadesMarcadas = {};

  /// Atividades já registradas no sistema para a fazenda e a data do resumo
  /// (chave -> texto antes + valor em negrito + texto depois): a Seção 1 só
  /// mostra estas.
  Map<String, (String, String, String)> _atividadesRegistradas = {};

  /// Seção 4: quantos animais foram pesados no dia (vem com as atividades).
  int _animaisPesados = 0;

  /// Atividades do dia que o sistema mostrou na Seção 1 (vão gravadas no
  /// Resumo, ver [_dadosDoResumo]).
  AtividadesDoDia? _atividadesDia;

  /// Gravando o Resumo (Finalizar): não deixa tocar duas vezes.
  bool _gravandoResumo = false;

  /// "Alterar Resumo": as seções vieram do resumo já gravado ([_resumoSalvo])
  /// e o Finalizar vira "Alterar" (grava por cima).
  bool _alterando = false;
  Map<String, dynamic>? _resumoSalvo;

  /// Na próxima carga das atividades da Seção 1, marca as que não mudaram
  /// desde a gravação (ver [_marcarDoResumoSalvo]).
  bool _aplicarResumoSalvo = false;

  /// Seção 4: atividades do curral feitas no dia (cards no padrão da Seção
  /// 1). "Nenhuma das Atividades" não se mistura com as outras.
  static const _atividadesCurralDia = <(String, String, IconData)>[
    ('lotes', 'Separamos os Lotes', Icons.call_split),
    ('remedio', 'Aplicamos Remédio(s)', Icons.medication_outlined),
    ('marcacao', 'Tatuagem ou Marcação', Icons.local_offer_outlined),
    ('desmama', 'Desmama', Icons.child_care_outlined),
    ('descorna', 'Descorna (Mochação)', Icons.content_cut),
    ('nenhuma', 'Nenhuma das Atividades', Icons.block),
  ];
  final Set<String> _curralMarcadas = {};

  /// Seção 5: "Nenhuma Mistura feita hoje" marcado, ou as misturas feitas no
  /// modal "Mistura(s)" (card "Adicionar Mistura"). Um exclui o outro.
  bool _nenhumaMistura = false;
  List<Map<String, dynamic>> _misturas = [];
  bool get _secao5Completa => _nenhumaMistura || _misturas.isNotEmpty;

  /// Card "Adicionar Mistura": abre o modal com as misturas já feitas. Ao
  /// fechar vale a lista do modal: com misturas o card fica marcado (e sai o
  /// "Nenhuma Mistura feita hoje"); vazia, desmarca.
  Future<void> _abrirMisturas() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final dados = await showDialog<Map<String, dynamic>>(
      context: context,
      barrierDismissible: false,
      builder: (_) => MisturaModal(bd: _bd ?? '', misturas: _misturas),
    );
    if (dados == null || !mounted) return;
    setState(() {
      _misturas = [
        for (final m in (dados['misturas'] as List? ?? const []))
          Map<String, dynamic>.from(m as Map),
      ];
      if (_misturas.isNotEmpty) _nenhumaMistura = false;
    });
  }

  /// Seção 4: "Descreva outras atividades ou observações" (não obrigatório).
  final _outrasAtividadesController = TextEditingController();

  /// Dados do modal "Aplicação de Remédio(s)" (card "Aplicamos Remédio(s)").
  Map<String, dynamic>? _remedio;

  /// Quantos remédios estão na lista do modal (aparece no card).
  int get _qtdeRemedios => (_remedio?['aplicacoes'] as List?)?.length ?? 0;

  /// Seção 4 pronta para o Próximo: alguma atividade (ou "Nenhuma das
  /// Atividades") marcada.
  bool get _secao4Completa => _curralMarcadas.isNotEmpty;

  /// Card "Aplicamos Remédio(s)": abre o modal (com o que já foi informado,
  /// se tiver). Ao fechar (Encerrar ou x) vale a lista do modal: com remédios
  /// o card fica marcado; vazia, desmarca.
  Future<void> _abrirRemedio() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final dados = await showDialog<Map<String, dynamic>>(
      context: context,
      barrierDismissible: false,
      builder: (_) => RemedioModal(dados: _remedio),
    );
    if (dados == null || !mounted) return;
    // lista vazia (ex.: excluiu o único remédio e fechou): o card desmarca
    final lista = dados['aplicacoes'] as List? ?? const [];
    if (lista.isEmpty) {
      _marcarCurral('remedio', false);
      return;
    }
    _remedio = dados;
    _marcarCurral('remedio', true);
  }

  void _marcarCurral(String chave, bool marcada) {
    setState(() {
      if (!marcada) {
        _curralMarcadas.remove(chave);
        if (chave == 'remedio') _remedio = null;
      } else if (chave == 'nenhuma') {
        // "Nenhuma das Atividades" desmarca as outras
        _curralMarcadas
          ..clear()
          ..add(chave);
        _remedio = null;
      } else {
        // marcou uma atividade: sai o "Nenhuma das Atividades"
        _curralMarcadas
          ..remove('nenhuma')
          ..add(chave);
      }
    });
  }

  /// Seção 1: o que foi distribuído de nutrição no dia (pasto, produto,
  /// quantidade) e se a lista do card da Nutrição está aberta.
  List<NutricaoDoDia> _nutricoesDia = const [];

  /// Seção 1: nomes dos pastos com troca de animais no dia (lista do card
  /// "Trocamos animais de pasto").
  List<String> _pastosAlteradosDia = const [];

  /// Cards da Seção 1 com a lista aberta pela seta (Nutrição, Pastos).
  final Set<String> _listasAbertas = {};

  /// Fazenda + data das atividades carregadas (trocou, as marcações não
  /// valem mais).
  String? _chaveAtividades;
  bool _carregandoAtividades = false;

  /// Quantidade no singular ou no plural: (1, 'Bezerro nasceu',
  /// 'Bezerros nasceram') -> ' Bezerro nasceu' (o número vai à parte, em
  /// negrito).
  static String _plural(int n, String um, String varios) =>
      n == 1 ? ' $um' : ' $varios';

  /// 30 -> "30"; 12.5 -> "12,5".
  static String _mm(double v) => v == v.roundToDouble()
      ? v.toInt().toString()
      : v.toString().replaceAll('.', ',');

  /// Botão Sim da tela inicial: consulta no servidor as atividades
  /// registradas no dia (só online) e abre a Seção 1. Sem internet ou se
  /// falhar, avisa e fica na tela inicial.
  ///
  /// [naSecao2]: volta dos programas abertos pelos links da Seção 2 — relê
  /// as atividades e abre a Seção 1, para confirmar o que foi feito.
  Future<void> _abrirSecao1({bool naSecao2 = false}) async {
    final bd = _bd;
    final fazenda = _fazenda;
    if (bd == null || fazenda == null || _carregandoAtividades) return;
    final data = _data;
    setState(() => _carregandoAtividades = true);
    // checagem da internet na hora (o Resumo Diário só funciona online)
    final nivel = await ConnectivityService.instance.verificarAgora();
    String? erro = _mensagemSemInternet(nivel);
    AtividadesDoDia? r;
    if (erro == null) {
      r = await ResumoDiarioService.instance.atividadesDoDia(bd, fazenda, data);
      if (r == null) {
        erro =
            'Não foi possível consultar as atividades do dia. Tente '
            'novamente.';
      }
    }
    if (!mounted) return;
    setState(() => _carregandoAtividades = false);
    if (erro != null) {
      await AppAlert.erro(context, erro);
      return;
    }
    // trocou a fazenda ou a data enquanto consultava: não entra
    if (fazenda != _fazenda || data != _data) return;
    final a = r!;
    final chuva = a.chuvaMm;
    final chave = '$fazenda|${_formatar(data)}';
    setState(() {
      _atividadesDia = a;
      _animaisPesados = a.pesados;
      _nutricoesDia = a.nutricoes;
      _pastosAlteradosDia = a.pastosAlterados;
      if (chave != _chaveAtividades) {
        _atividadesMarcadas.clear();
      }
      _chaveAtividades = chave;
      _atividadesRegistradas = {
        if (chuva != null) 'choveu': ('Choveu ', '${_mm(chuva)} mm', ''),
        // sem valor em negrito
        if (a.mudouPasto) 'mudei_pasto': ('Trocamos animais de pasto', '', ''),
        if (a.nutricao)
          'nutricao': ('Distribuímos Nutrição nos Cochos', '', ''),
        // quantidade em negrito na frente, singular ou plural
        if (a.nascimentos > 0)
          'nascimento': (
            '',
            '${a.nascimentos}',
            _plural(a.nascimentos, 'Bezerro nasceu', 'Bezerros nasceram'),
          ),
        if (a.abortos > 0)
          'aborto_natimorto': (
            '',
            '${a.abortos}',
            _plural(
              a.abortos,
              'Animal Abortou/Natimorto',
              'Animais Abortaram/Natimorto',
            ),
          ),
        if (a.mortes > 0)
          'morte': (
            '',
            '${a.mortes}',
            _plural(a.mortes, 'Animal morreu', 'Animais morreram'),
          ),
      };
      _atividadesMarcadas.removeWhere(
        (a) => !_atividadesRegistradas.containsKey(a),
      );
      // o texto da Seção 2 pode ter mudado: confirma de novo
      _secao2Confirmada = false;
      // Alterar Resumo (primeira carga): o que não mudou já vem marcado; com
      // tudo igual, a Seção 2 também vem confirmada
      if (_aplicarResumoSalvo && _resumoSalvo != null) {
        _aplicarResumoSalvo = false;
        if (_marcarDoResumoSalvo(a) &&
            _resumoSalvo!['confirmou_nao_registradas'] == 'S') {
          _secao2Confirmada = true;
        }
      }
      // voltando dos links da Seção 2 (Chuva, Nascimento, Morte, ...): vai
      // sempre para a Seção 1, para o usuário confirmar o que foi feito
      // (pedido do George, 2026-12-16)
      _secao = 1;
    });
  }

  static DateTime _hoje() {
    final a = DateTime.now();
    return DateTime(a.year, a.month, a.day);
  }

  static String _formatar(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/'
      '${d.month.toString().padLeft(2, '0')}/${d.year}';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // entrou ou saiu da Observação: mostra ou esconde a barra Anterior/Próximo
    _obsRebanhoFoco.addListener(() {
      if (!mounted) return;
      setState(() {});
      // tocou na Observação (ou o cursor foi para ela sozinho): sobe a tela
      // até ela ficar acima dos botões Anterior/Próximo e do teclado
      if (_obsRebanhoFoco.hasFocus) _rolarAteObs(comEspera: true);
    });
    _carregar();
  }

  /// Teclado aberto? Lido direto da tela do aparelho: dentro do rodapé
  /// (main_container.dart) o Scaffold de fora já desconta o teclado e o
  /// MediaQuery daqui chega com o valor zerado.
  bool get _tecladoAberto => View.of(context).viewInsets.bottom > 0;

  /// O teclado abriu ou fechou: redesenha (mostra ou esconde a barra
  /// Anterior/Próximo).
  @override
  void didChangeMetrics() {
    if (mounted) setState(() {});
    // o teclado abrindo encolhe a tela aos poucos: com o cursor na
    // Observação, acompanha até ela ficar inteira acima dos botões
    if (_obsRebanhoFoco.hasFocus) _rolarAteObs();
  }

  bool _estavaVisivel = false;

  /// O Resumo fica montado mesmo escondido (main_container.dart). Saiu da
  /// tela (seta ou rodapé) ainda na tela inicial: com mais de uma fazenda,
  /// a escolha é desfeita, para pedir a fazenda de novo ao voltar. Voltou
  /// para a tela inicial: a data volta para hoje e o dia anterior é
  /// conferido de novo.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visivel = TickerMode.of(context);
    if (_estavaVisivel && !visivel && _secao == 0 && _fazendas.length > 1) {
      _fazenda = null;
    }
    if (!_estavaVisivel && visivel && _secao == 0) {
      _data = _hoje();
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _conferirDiaAnterior(),
      );
    }
    _estavaVisivel = visivel;
  }

  // Tela inicial — conferência do dia anterior à data escolhida (no
  // servidor, só online).
  bool _conferindoDia = false;

  /// true = o dia anterior ficou sem resumo: para tudo até o usuário
  /// escolher esse dia no calendário.
  bool _diaPendente = false;

  /// Não deu para conferir (sem internet ou falha): também para tudo.
  String? _erroConferencia;

  /// A data da tela já tem registro da fazenda ('R' = Resumo já gravado,
  /// 'F' = Folga): não deixa começar o resumo dela (por enquanto não dá
  /// para refazer/editar).
  String? _tipoNoDiaTela;

  /// Aviso da data já registrada (no modal e no lugar da pergunta).
  String _mensagemDiaRegistrado(String tipo, DateTime dia) => tipo == 'F'
      ? 'O dia ${_formatar(dia)} da $_nomeFazenda já foi registrado como '
            'Folga.'
      : 'O dia ${_formatar(dia)} já tem o resumo registrado.';

  /// Só a última conferência vale (a data pode mudar no meio de uma).
  int _conferencia = 0;

  /// Aviso da data escolhida no calendário (folga ou resumo já gravado)
  /// aberto: segura o modal "Atenção!", que senão abriria por cima dele.
  bool _avisoDataAberto = false;

  /// Confere a data da tela. Com [nova] (data escolhida no calendário),
  /// confere ela antes de aceitar: dia que já tem resumo ou folga avisa e
  /// não troca a data.
  /// [avisar] false: confere sem abrir o modal do dia já registrado (ex.:
  /// voltando da escolha "Outra Data").
  Future<void> _conferirDiaAnterior({
    DateTime? nova,
    bool avisar = true,
  }) async {
    final bd = _bd;
    final fazenda = _fazenda;
    if (!mounted || bd == null || fazenda == null) return;
    final minha = ++_conferencia;
    final data = nova ?? _data;
    // saiu do dia de folga liberado ("Registrar Resumo") sem finalizar: a
    // liberação acaba — voltando a ele, o aviso de folga aparece de novo
    final liberada = _folgaLiberada;
    if (liberada != null && !DateUtils.isSameDay(liberada, data)) {
      _folgaLiberada = null;
    }
    setState(() {
      _conferindoDia = true;
      _diaPendente = false;
      _erroConferencia = null;
      _tipoNoDiaTela = null;
    });
    // checagem da internet na hora (o Resumo Diário só funciona online)
    final nivel = await ConnectivityService.instance.verificarAgora();
    ({bool pendente, String? tipoNoDia})? r;
    String? erro = _mensagemSemInternet(nivel);
    if (erro == null) {
      r = await ResumoDiarioService.instance.diaAnteriorPendente(
        bd,
        fazenda,
        data,
      );
      if (r == null) {
        erro =
            'Não foi possível conferir os resumos anteriores. Tente '
            'novamente.';
      }
    }
    if (!mounted || minha != _conferencia) return;
    // dia escolhido no calendário já registrado: avisa, fica na data que
    // estava e confere ela de novo
    var tipo = r?.tipoNoDia;
    // folga que o usuário escolheu trocar por um Resumo: dia livre
    final folgaLiberada = _folgaLiberada;
    if (tipo == 'F' &&
        folgaLiberada != null &&
        DateUtils.isSameDay(folgaLiberada, data)) {
      tipo = null;
    }
    // dia de folga escolhido no calendário: Registrar Resumo (a tela passa
    // para esse dia, liberado para o resumo), Outra Data ou Sair
    if (nova != null && tipo == 'F') {
      setState(() {
        _avisoDataAberto = true;
        _conferindoDia = false;
      });
      final escolha = await _avisoDiaRegistrado(nova, folga: true);
      if (!mounted || minha != _conferencia) {
        if (mounted) setState(() => _avisoDataAberto = false);
        return;
      }
      if (escolha == 'registrar') {
        setState(() {
          _data = nova;
          _folgaLiberada = nova;
        });
        await _conferirDiaAnterior();
      } else if (escolha == 'data') {
        // fechou o calendário sem escolher (Cancelar): volta este mesmo
        // aviso de folga, com as opções
        final conferenciaAntes = _conferencia;
        await _escolherDataInicial(inicial: nova);
        if (mounted && _conferencia == conferenciaAntes) {
          await _conferirDiaAnterior(nova: nova);
        }
      } else {
        // Sair (ou o voltar do Android): lista de fazendas (várias) ou menu
        _sairParaFazendasOuMenu();
      }
      if (mounted) setState(() => _avisoDataAberto = false);
      return;
    }
    // dia escolhido no calendário já com resumo: Alterar Resumo (a tela
    // passa para esse dia), Outra Data (calendário de novo) ou Sair
    if (nova != null && tipo == 'R') {
      setState(() {
        _avisoDataAberto = true;
        _conferindoDia = false;
      });
      final escolha = await _avisoDiaRegistrado(nova);
      if (!mounted || minha != _conferencia) {
        if (mounted) setState(() => _avisoDataAberto = false);
        return;
      }
      if (escolha == 'alterar') {
        setState(() => _data = nova);
        await _iniciarAlteracao();
      } else if (escolha == 'data') {
        // Outra Data: abre o calendário na hora (antes conferia a data da
        // tela primeiro, e o aviso dela — ex.: dia sem resumo — abria no
        // lugar do calendário). Fechou sem escolher (Cancelar): volta este
        // mesmo aviso de resumo registrado, com as opções.
        final conferenciaAntes = _conferencia;
        await _escolherDataInicial(inicial: nova);
        if (mounted && _conferencia == conferenciaAntes) {
          await _conferirDiaAnterior(nova: nova);
        }
      } else {
        // Sair (ou o voltar do Android): lista de fazendas (várias) ou menu
        _sairParaFazendasOuMenu();
      }
      // só agora (escolhas e calendário fechados) o "Atenção!" pode abrir
      if (mounted) setState(() => _avisoDataAberto = false);
      return;
    }
    setState(() {
      if (nova != null && erro == null) _data = nova;
      _conferindoDia = false;
      // só o dia de hoje cobra o dia anterior: no resumo de um dia passado
      // (ex.: depois do "Registrar" do aviso) não cobra o dia antes dele, senão
      // voltaria um dia por vez sem fim
      // (com o dia de hoje já registrado, não cobra o anterior aqui: o
      // usuário escolhe ele no calendário se quiser)
      _diaPendente =
          r?.pendente == true &&
          DateUtils.isSameDay(data, _hoje()) &&
          tipo == null;
      _erroConferencia = erro;
      _tipoNoDiaTela = erro == null ? tipo : null;
    });
    // A data já tem resumo (ou folga) da fazenda: avisa ao entrar no Resumo
    // (uma fazenda só) ou ao escolher a fazenda; a pergunta para começar não
    // aparece — dá para escolher outra fazenda ou outro dia.
    // Folga: Registrar Resumo (errou a folga), Outra Data ou Sair
    if (_tipoNoDiaTela == 'F') {
      if (avisar && TickerMode.of(context)) await _opcoesDiaFolga();
      return;
    }
    // Resumo já gravado: Alterar Resumo, Outra Data ou Sair
    if (_tipoNoDiaTela == 'R') {
      if (avisar && TickerMode.of(context)) await _opcoesDiaRegistrado();
      return;
    }
    // Dia anterior sem resumo: avisa num modal (só com o Resumo na tela).
    // "Registrar" passa a tela para esse dia (o usuário continua o
    // resumo dele); "Dia de Folga" grava o dia como Folga e volta para
    // hoje.
    if (_diaPendente && TickerMode.of(context)) {
      final dia = data.subtract(const Duration(days: 1));
      final escolha = await _avisoDiaSemResumo(
        'Não foi registrado o resumo do dia ${_formatar(dia)}.',
      );
      if (!mounted || minha != _conferencia) return;
      if (escolha == 'resumo') {
        setState(() => _data = dia);
        await _conferirDiaAnterior();
      } else if (escolha == 'folga') {
        await _registrarFolga(dia);
      } else if (escolha == 'data') {
        // calendário do aviso: outra data é conferida como sempre (folga
        // ou resumo gravado avisam e voltam para cá); fechou o calendário
        // sem escolher, o aviso volta
        final conferenciaAntes = _conferencia;
        await _escolherDataInicial(inicial: dia);
        if (mounted && _conferencia == conferenciaAntes) {
          await _conferirDiaAnterior();
        }
      } else {
        // Sair, ou o voltar do Android (fecha o modal sem escolha): lista
        // de fazendas (várias) ou menu (uma)
        _sairParaFazendasOuMenu();
      }
    }
  }

  /// Resumo já gravado da data da tela: o modal com as opções e o que cada
  /// uma faz.
  Future<void> _opcoesDiaRegistrado() async {
    final escolha = await _avisoDiaRegistrado(_data);
    if (!mounted) return;
    if (escolha == 'alterar') {
      await _iniciarAlteracao();
    } else if (escolha == 'data') {
      // fechou o calendário sem escolher: as opções voltam
      final conferenciaAntes = _conferencia;
      await _escolherDataInicial();
      if (mounted && _conferencia == conferenciaAntes) {
        await _opcoesDiaRegistrado();
      }
    } else {
      // Sair (ou o voltar do Android): lista de fazendas (várias) ou menu
      // (antes ia sempre para o menu)
      _sairParaFazendasOuMenu();
    }
  }

  /// Dia de folga da data da tela: o modal com as opções e o que cada uma
  /// faz (mesmo jeito do resumo já gravado).
  Future<void> _opcoesDiaFolga() async {
    final escolha = await _avisoDiaRegistrado(_data, folga: true);
    if (!mounted) return;
    if (escolha == 'registrar') {
      // errou a folga: libera o dia para o resumo (ao gravar, a Folga vira
      // o Resumo no servidor)
      setState(() => _folgaLiberada = _data);
      await _conferirDiaAnterior();
    } else if (escolha == 'data') {
      // fechou o calendário sem escolher: as opções voltam
      final conferenciaAntes = _conferencia;
      await _escolherDataInicial();
      if (mounted && _conferencia == conferenciaAntes) {
        await _opcoesDiaFolga();
      }
    } else {
      // Sair (ou o voltar do Android): lista de fazendas (várias) ou menu
      _sairParaFazendasOuMenu();
    }
  }

  /// Dia de folga que o usuário escolheu trocar por um Resumo ("Registrar
  /// Resumo"): a conferência trata esse dia como livre e a gravação manda
  /// substituir a Folga. Limpo ao sair do resumo ou trocar de fazenda.
  DateTime? _folgaLiberada;

  /// "O dia ... já tem o resumo registrado. Selecione uma opção.": Alterar
  /// Resumo, Outra Data ou Sair (Sair em evidência, btn-primary). Devolve
  /// 'alterar', 'data' ou 'sair'. Com [folga]: "O dia ... já foi registrado
  /// como Folga." e o primeiro botão é "Registrar Resumo" ('registrar').
  Future<String> _avisoDiaRegistrado(DateTime dia, {bool folga = false}) async {
    FocusManager.instance.primaryFocus?.unfocus();
    // os três lado a lado, do mesmo tamanho: Alterar Resumo e Outra Data em
    // cinza (btn-default), Sair em azul (btn-primary, em evidência)
    Widget botao(
      BuildContext ctx,
      String texto,
      String valor, {
      bool destaque = false,
    }) => Expanded(
      child: SizedBox(
        height: 40,
        child: ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: destaque ? _azulBotao : const Color(0xFFE9ECEF),
            foregroundColor: destaque ? Colors.white : const Color(0xFF333333),
            elevation: 0,
            padding: const EdgeInsets.symmetric(horizontal: 4),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
          onPressed: () => Navigator.pop(ctx, valor),
          // sempre numa linha: se não couber, a fonte encolhe um pouco
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              texto,
              maxLines: 1,
              style: const TextStyle(fontSize: 13),
            ),
          ),
        ),
      ),
    );
    final escolha = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => PopScope(
        // voltar do Android = Sair
        canPop: false,
        onPopInvokedWithResult: (saiu, _) {
          if (!saiu) Navigator.pop(ctx, 'sair');
        },
        child: AlertDialog(
          title: const Text('Atenção!'),
          // a informação e, separado e com peso maior, o pedido
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_mensagemDiaRegistrado(folga ? 'F' : 'R', dia)),
              const SizedBox(height: 16),
              Text(
                'Selecione uma Opção!',
                style: _textoForte(16, Colors.black87),
              ),
            ],
          ),
          // botões ocupando a largura toda do modal
          insetPadding: const EdgeInsets.symmetric(horizontal: 20),
          actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          actions: [
            Row(
              children: [
                folga
                    ? botao(ctx, 'Registrar Resumo', 'registrar')
                    : botao(ctx, 'Alterar Resumo', 'alterar'),
                const SizedBox(width: 6),
                botao(ctx, 'Outra Data', 'data'),
                const SizedBox(width: 6),
                botao(ctx, 'Sair', 'sair', destaque: true),
              ],
            ),
          ],
        ),
      ),
    );
    return escolha ?? 'sair';
  }

  /// Sai do Resumo (tela limpa) e volta para a tela inicial do aplicativo.
  void _sairDoResumo() {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(_limparResumo);
    if (widget.onBack != null) {
      widget.onBack!();
    } else {
      Navigator.pop(context);
    }
  }

  /// "Alterar Resumo": busca o resumo gravado da data da tela (só online),
  /// preenche todas as seções com ele e começa pela Seção 1. O que mudou no
  /// sistema desde a gravação (atividades da Seção 1) aparece para
  /// confirmar como da primeira vez — ver [_marcarDoResumoSalvo].
  Future<void> _iniciarAlteracao() async {
    final bd = _bd;
    final fazenda = _fazenda;
    if (bd == null || fazenda == null) return;
    final dia = _data;
    setState(() => _conferindoDia = true);
    final nivel = await ConnectivityService.instance.verificarAgora();
    String? erro = _mensagemSemInternet(nivel);
    Map<String, dynamic>? salvo;
    if (erro == null) {
      salvo = await ResumoDiarioService.instance.lerResumo(bd, fazenda, dia);
      if (salvo == null) {
        erro =
            'Não foi possível buscar o resumo do dia ${_formatar(dia)}. '
            'Tente novamente.';
      }
    }
    if (!mounted) return;
    setState(() => _conferindoDia = false);
    if (erro != null) {
      await AppAlert.erro(context, erro);
      // a tela volta a mostrar o aviso do dia já registrado
      if (mounted) await _conferirDiaAnterior(avisar: false);
      return;
    }
    setState(() {
      _limparSecoes();
      _preencherDoResumo(salvo!);
      _alterando = true;
      _resumoSalvo = salvo;
      _aplicarResumoSalvo = true;
      _tipoNoDiaTela = null;
    });
    await _abrirSecao1();
  }

  /// Preenche as seções com o resumo gravado (mesmo formato da gravação,
  /// ver [_dadosDoResumo]).
  void _preencherDoResumo(Map<String, dynamic> r) {
    List<Map<String, dynamic>> lista(String campo) => [
      for (final m in (r[campo] as List? ?? const []))
        if (m is Map) Map<String, dynamic>.from(m),
    ];
    Set<int> ids(String campo) => {
      for (final p in lista(campo))
        if (int.tryParse('${p['id']}') case final id?) id,
    };
    List<String> textos(String campo) => [
      for (final t in (r[campo] as List? ?? const [])) '$t',
    ];
    String texto(String campo) => '${r[campo] ?? ''}';
    TimeOfDay? hora(String campo) {
      final p = texto(campo).split(':');
      if (p.length < 2) return null;
      final h = int.tryParse(p[0]), m = int.tryParse(p[1]);
      return h == null || m == null ? null : TimeOfDay(hour: h, minute: m);
    }

    // Seção 3
    _conferiuGado = switch (r['conferiu_gado']) {
      'T' => 'todo',
      'P' => 'parte',
      'N' => 'nao',
      _ => null,
    };
    _pastosConferidos.addAll(ids('pastos_conferidos'));
    _encontradosController.text = r['animais_encontrados'] == null
        ? ''
        : '${r['animais_encontrados']}';
    _pastosDiferenca.addAll(ids('pastos_diferenca'));
    _conferiuPrenhas = switch (r['conferiu_prenhas']) {
      'S' => 'sim',
      'N' => 'nao',
      _ => null,
    };
    _obsRebanhoController.text = texto('obs_rebanho');
    _obsLiberada = _obsRebanhoController.text.isNotEmpty;
    // Seção 4
    _curralMarcadas.addAll(textos('curral_atividades'));
    final remedios = lista('remedios');
    _remedio = remedios.isEmpty ? null : {'aplicacoes': remedios};
    _outrasAtividadesController.text = texto('curral_outras');
    // Seções 5 a 8
    _nenhumaMistura = r['nenhuma_mistura'] == 'S';
    _misturas = lista('misturas');
    _nenhumServico = r['nenhum_servico'] == 'S';
    _servicos = lista('servicos');
    _nenhumaSolicitacao = r['nenhuma_solicitacao'] == 'S';
    _pedidos = lista('pedidos');
    _nenhumaChegadaSaida = r['nenhuma_chegada_saida'] == 'S';
    _movimentos = lista('chegadas_saidas');
    // Seção 9 (a equipe volta pela presença de cada funcionário; a lista
    // de funcionários é buscada de novo ao entrar na seção)
    _tratorInicio = hora('trator_inicio');
    _tratorTermino = hora('trator_termino');
    _motivosMarcados.addAll(textos('trator_motivos'));
    _outrosMotivosController.text = texto('trator_outros_motivos');
    _bombaInicio = hora('bomba_inicio');
    _bombaTermino = hora('bomba_termino');
    for (final f in lista('equipe')) {
      final id = int.tryParse('${f['id']}');
      final presenca = f['presenca']?.toString();
      if (id != null && presenca != null) _presencaMarcada[id] = presenca;
    }
    _obsGeraisController.text = texto('obs_gerais');
  }

  /// Alterar Resumo, ao carregar as atividades da Seção 1: marca as que
  /// estão iguais ao que foi gravado; as novas ou que mudaram (ex.: mais um
  /// nascimento) ficam para confirmar como da primeira vez. Devolve true se
  /// nada mudou.
  bool _marcarDoResumoSalvo(AtividadesDoDia a) {
    final s = _resumoSalvo!;
    num n(Object? v) => v is num ? v : 0;
    final chuvaSalva = s['chuva_mm'];
    final iguais = <String, bool>{
      'choveu': chuvaSalva is num
          ? a.chuvaMm != null && (chuvaSalva - a.chuvaMm!).abs() < 0.005
          : a.chuvaMm == null,
      'mudei_pasto': (s['mudou_pasto'] == 'S') == a.mudouPasto,
      'nutricao': (s['nutricao'] == 'S') == a.nutricao,
      'nascimento': n(s['nascimentos']) == a.nascimentos,
      'aborto_natimorto': n(s['abortos']) == a.abortos,
      'morte': n(s['mortes']) == a.mortes,
    };
    for (final e in iguais.entries) {
      if (e.value && _atividadesRegistradas.containsKey(e.key)) {
        _atividadesMarcadas.add(e.key);
      }
    }
    return iguais.values.every((v) => v);
  }

  bool _registrandoFolga = false;

  /// Grava o [dia] como Folga da fazenda (no servidor, só online) e volta
  /// a tela para hoje. Se não conseguir, avisa e confere de novo.
  Future<void> _registrarFolga(DateTime dia) async {
    final bd = _bd;
    final fazenda = _fazenda;
    if (bd == null || fazenda == null) return;
    setState(() => _registrandoFolga = true);
    // checagem da internet na hora (gravação no servidor)
    final nivel = await ConnectivityService.instance.verificarAgora();
    String? erro = _mensagemSemInternet(nivel);
    erro ??= await ResumoDiarioService.instance.registrarFolga(
      bd,
      fazenda,
      _nomeUsuario,
      dia,
    );
    if (!mounted) return;
    setState(() => _registrandoFolga = false);
    if (erro != null) {
      await AppAlert.erro(context, erro);
      if (!mounted) return;
    } else {
      await AppAlert.sucesso(
        context,
        'Folga do dia ${_formatar(dia)} registrada com sucesso.',
      );
      if (!mounted) return;
      setState(() => _data = _hoje());
    }
    await _conferirDiaAnterior();
  }

  /// Texto do aviso quando a internet não está boa (null = internet ok).
  static String? _mensagemSemInternet(NivelConexao nivel) => switch (nivel) {
    NivelConexao.semInternet =>
      'Sem internet! O Resumo Diário só pode ser feito com o aplicativo '
          'online. Conecte-se à internet e tente novamente.',
    NivelConexao.internetRuim =>
      'Internet ruim ou intermitente! O Resumo Diário só pode ser feito '
          'com o aplicativo online. Tente novamente quando a internet estiver '
          'estável.',
    _ => null,
  };

  /// Modal do dia sem resumo: mesmo vermelho e branco do alerta de erro da
  /// Pesagem (pesagem_itens_screen.dart) e ícone de atenção. Devolve
  /// 'resumo' (Registrar) ou 'folga' (Dia de Folga). Feito aqui
  /// para não mexer no AppAlert, que é usado pelos outros programas.
  Future<String?> _avisoDiaSemResumo(String mensagem) {
    final fundo = Colors.red[900]!.withValues(alpha: 0.95);
    const texto = Colors.white;
    FocusManager.instance.primaryFocus?.unfocus();
    return showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: fundo,
        // sem o tom que o Material 3 põe por cima: o vermelho fica igual
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        // modal mais largo que o padrão, para os três links caberem numa
        // linha só
        // mesma largura dos outros modais do início do Resumo
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        title: Row(
          children: [
            const Icon(Icons.warning_amber_rounded, color: texto, size: 30),
            const SizedBox(width: 10),
            Text('Atenção', style: _negrito(18, texto)),
          ],
        ),
        // largura toda que o modal permite (senão ele encolhe no texto)
        // calendário logo depois da data, para escolher outro dia
        content: SizedBox(
          width: double.maxFinite,
          child: Text.rich(
            TextSpan(
              style: const TextStyle(fontSize: 16, color: texto),
              children: [
                TextSpan(text: '$mensagem '),
                WidgetSpan(
                  alignment: PlaceholderAlignment.middle,
                  child: InkWell(
                    onTap: () => Navigator.pop(ctx, 'data'),
                    borderRadius: BorderRadius.circular(16),
                    child: const Padding(
                      padding: EdgeInsets.all(4),
                      child: Icon(Icons.calendar_month, color: texto, size: 19),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        // dois links lado a lado no lugar do OK: "Registrar" (faz o resumo
        // do dia) com o destaque que o OK tinha; "Dia de Folga" mais claro,
        // sem negrito
        actionsPadding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
        actions: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, 'resumo'),
                child: Text('Registrar', style: _negrito(14, texto)),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, 'folga'),
                child: Text(
                  'Dia de Folga',
                  style: TextStyle(
                    fontSize: 14,
                    color: texto.withValues(alpha: 0.85),
                  ),
                ),
              ),
              // Sair: várias fazendas, lista de fazendas; uma só, menu
              TextButton(
                onPressed: () => Navigator.pop(ctx, 'sair'),
                child: Text(
                  'Sair',
                  style: TextStyle(
                    fontSize: 14,
                    color: texto.withValues(alpha: 0.85),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Calendário da tela inicial: hoje ou uma data anterior (futura não
  /// pode); a cada data escolhida, confere o dia anterior a ela. [inicial]:
  /// dia já marcado ao abrir (o dia sem resumo, vindo do aviso).
  Future<void> _escolherDataInicial({DateTime? inicial}) async {
    final d = await showDatePicker(
      context: context,
      initialDate: inicial ?? _data,
      firstDate: DateTime(2000),
      lastDate: _hoje(),
      helpText: 'Data do resumo',
      // meses, dias e botões em português
      builder: calendarioPtBr,
    );
    if (d == null || !mounted) return;
    // a data só muda se o dia escolhido ainda não tem resumo nem folga
    await _conferirDiaAnterior(nova: d);
  }

  /// Maior seção já aberta neste resumo: passou da Seção 1, o calendário
  /// avisa que os dados preenchidos se perdem ao trocar a data.
  int _secaoMaxima = 0;

  /// Calendário da tarja na Seção 1: escolhido outro dia, volta para a tela
  /// inicial com a nova data, que é conferida no servidor como antes (a data
  /// só muda se o dia não tem resumo nem folga); válida, o modal "Atenção!"
  /// abre sozinho e o Continuar recomeça o resumo no novo dia.
  Future<void> _trocarDataNaSecao1() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final d = await showDatePicker(
      context: context,
      initialDate: _data,
      firstDate: DateTime(2000),
      lastDate: _hoje(),
      helpText: 'Data do resumo',
      builder: calendarioPtBr,
    );
    if (d == null || !mounted || d == _data) return;
    Future<void> trocar() async {
      setState(() {
        _secao = 0;
        _secaoMaxima = 0;
        _limparSecoes();
      });
      await _conferirDiaAnterior(nova: d);
    }

    // já passou da Seção 1: avisa que o que foi preenchido se perde
    if (_secaoMaxima > 1) {
      await AppAlert.confirmacao(
        context,
        mensagem:
            'Ao trocar a data, os dados já preenchidos neste resumo serão '
            'perdidos. Deseja continuar?',
        onConfirmar: trocar,
      );
    } else {
      await trocar();
    }
  }

  /// "Resumo do dia ..." e, embaixo, o erro da conferência (o aviso do
  /// dia anterior sem resumo é um modal, ver [_conferirDiaAnterior]).
  List<Widget> _dataDaTelaInicial() => [
    Padding(
      padding: const EdgeInsets.fromLTRB(24, 10, 16, 0),
      child: Row(
        children: [
          Expanded(
            child: Text.rich(
              TextSpan(
                style: _textoMedio(17, EstiloApp.azulBarra),
                children: [
                  const TextSpan(text: 'Resumo do dia '),
                  TextSpan(
                    text: _formatar(_data),
                    style: _negrito(17, EstiloApp.azulBarra),
                  ),
                ],
              ),
            ),
          ),
          // calendário saiu daqui (2026-12-14): fica na tarja da Seção 1
        ],
      ),
    ),
    if (_conferindoDia || _registrandoFolga)
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
        child: Row(
          children: [
            const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 10),
            Text(
              _registrandoFolga
                  ? 'Registrando a folga...'
                  : 'Conferindo os resumos anteriores...',
              style: const TextStyle(color: Colors.grey),
            ),
          ],
        ),
      )
    else if (_erroConferencia != null)
      _avisoTelaInicial(
        _erroConferencia!,
        acao: TextButton(
          onPressed: _conferirDiaAnterior,
          child: const Text('Tentar novamente'),
        ),
      )
    else if (_tipoNoDiaTela == 'F')
      // folga: as opções (Registrar Resumo, Outra Data, Sair) ficam a um
      // toque, se o modal foi fechado
      _avisoTelaInicial(
        _mensagemDiaRegistrado('F', _data),
        acao: TextButton(
          onPressed: _opcoesDiaFolga,
          child: const Text('Selecione uma opção'),
        ),
      )
    else if (_tipoNoDiaTela == 'R')
      // resumo já gravado: as opções (Alterar Resumo, Outra Data, Sair)
      // ficam a um toque, se o modal foi fechado
      _avisoTelaInicial(
        _mensagemDiaRegistrado('R', _data),
        acao: TextButton(
          onPressed: _opcoesDiaRegistrado,
          child: const Text('Selecione uma opção'),
        ),
      ),
  ];

  /// Data já conferida e válida para fazer o resumo (sem folga, resumo
  /// gravado, dia pendente ou erro): hora do modal "Atenção!".
  bool get _prontoParaPerguntar =>
      _fazenda != null &&
      !_avisoDataAberto &&
      !_conferindoDia &&
      !_registrandoFolga &&
      !_diaPendente &&
      _erroConferencia == null &&
      _tipoNoDiaTela == null;

  /// Modal "Atenção!" aberto agora (para não abrir dois).
  bool _modalAtualizacaoAberto = false;

  /// Abaixo da data: só o "Carregando..." enquanto, depois do Continuar, as
  /// atividades do dia são buscadas; e, a cada build com a tela pronta, abre
  /// o modal "Atenção!" sozinho (não há mais botões Sim/Não na tela).
  List<Widget> _perguntaAtualizacao() {
    if (!_carregandoAtividades &&
        !_modalAtualizacaoAberto &&
        TickerMode.of(context)) {
      _modalAtualizacaoAberto = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted || _secao != 0 || !_prontoParaPerguntar) {
          _modalAtualizacaoAberto = false;
          return;
        }
        await _confirmarAtualizacao();
        _modalAtualizacaoAberto = false;
      });
    }
    return [
      if (_carregandoAtividades)
        const Padding(
          padding: EdgeInsets.fromLTRB(24, 24, 24, 0),
          child: Row(
            children: [
              SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              SizedBox(width: 10),
              Text('Carregando...', style: TextStyle(color: Colors.grey)),
            ],
          ),
        ),
    ];
  }

  /// Modal "Atenção!" da tela inicial, aberto sozinho: pergunta se todos já
  /// Atualizaram os dados On-Line e avisa que o que não foi enviado não
  /// entra no resumo. Continuar segue para a Seção 1; Sair (em evidência,
  /// também o voltar do Android) volta para a tela inicial do aplicativo.
  Future<void> _confirmarAtualizacao() async {
    FocusManager.instance.primaryFocus?.unfocus();
    Widget botao(
      BuildContext ctx,
      String texto,
      String valor, {
      bool destaque = false,
    }) => Expanded(
      child: SizedBox(
        height: 40,
        child: ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: destaque ? _azulBotao : const Color(0xFFE9ECEF),
            foregroundColor: destaque ? Colors.white : const Color(0xFF333333),
            elevation: 0,
            // mesmos botões do modal "já tem o resumo registrado"
            padding: const EdgeInsets.symmetric(horizontal: 4),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
          onPressed: () => Navigator.pop(ctx, valor),
          // sempre numa linha: se não couber, a fonte encolhe um pouco
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              texto,
              maxLines: 1,
              style: const TextStyle(fontSize: 13),
            ),
          ),
        ),
      ),
    );
    final escolha = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => PopScope(
        // voltar do Android = Sair
        canPop: false,
        onPopInvokedWithResult: (saiu, _) {
          if (!saiu) Navigator.pop(ctx, 'sair');
        },
        child: AlertDialog(
          title: const Text('Atenção!'),
          content: Text.rich(
            TextSpan(
              children: [
                const TextSpan(text: 'Todos os usuários já '),
                TextSpan(
                  text: 'Atualizaram',
                  style: _textoForte(15, Colors.black87),
                ),
                const TextSpan(text: ' os dados On-Line?\n\n'),
                const TextSpan(
                  text:
                      'Se algum usuário ainda não enviou os dados do '
                      'celular, eles ',
                ),
                TextSpan(
                  text: 'não entrarão neste resumo',
                  style: _textoForte(15, Colors.black87),
                ),
                const TextSpan(text: '.'),
              ],
            ),
          ),
          // mesma largura do modal "já tem o resumo registrado"
          insetPadding: const EdgeInsets.symmetric(horizontal: 20),
          actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          actions: [
            Row(
              children: [
                botao(ctx, 'Continuar', 'continuar'),
                const SizedBox(width: 6),
                botao(ctx, 'Outra Data', 'data'),
                const SizedBox(width: 6),
                botao(ctx, 'Sair', 'sair', destaque: true),
              ],
            ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    if (escolha == 'continuar') {
      await _abrirSecao1();
    } else if (escolha == 'data') {
      // Outra Data: calendário; o dia escolhido é conferido como sempre.
      // Fechou sem escolher (Cancelar): o "Atenção!" abre de novo.
      final conferenciaAntes = _conferencia;
      await _escolherDataInicial();
      if (mounted && _conferencia == conferenciaAntes) {
        await _confirmarAtualizacao();
      }
    } else {
      // Sair: várias fazendas, volta para a lista; uma só, vai para o menu
      _sairParaFazendasOuMenu();
    }
  }

  /// Caixa vermelha de aviso (alert-danger do web).
  Widget _avisoTelaInicial(String texto, {Widget? acao}) => Container(
    width: double.infinity,
    margin: const EdgeInsets.fromLTRB(24, 12, 24, 0),
    padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
    decoration: BoxDecoration(
      color: const Color(0xFFF2DEDE),
      border: Border.all(color: const Color(0xFFEBCCD1)),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(texto, style: _negrito(15, const Color(0xFFA94442))),
        if (acao != null) acao,
      ],
    ),
  );

  Future<void> _carregar() async {
    final prefs = await SharedPreferences.getInstance();
    final fazendasJson = prefs.getString('userFazendas');
    final lista = fazendasJson == null
        ? const []
        : (json.decode(fazendasJson) as List);
    if (!mounted) return;
    setState(() {
      _nomeUsuario = (prefs.getString('userName') ?? '').trim();
      _bd = prefs.getString('userCNPJ');
      _fazendas = [
        for (final f in lista)
          MapEntry(
            (f as Map)['id'].toString(),
            f['nome'].toString().toUpperCase(),
          ),
      ];
      // uma fazenda só: já vem escolhida
      if (_fazendas.length == 1) _fazenda = _fazendas.first.key;
      _carregado = true;
    });
    // já na tela quando terminou de carregar: confere o dia anterior
    if (TickerMode.of(context) && _secao == 0) await _conferirDiaAnterior();
  }

  String get _nomeFazenda => _fazendas
      .firstWhere(
        (f) => f.key == _fazenda,
        orElse: () => const MapEntry('', ''),
      )
      .value;

  /// Fazenda escolhida ou trocada: recomeça do zero para ela, com a data de
  /// hoje e a conferência dos resumos no servidor.
  Future<void> _iniciarFazenda(String id) async {
    setState(() {
      _fazenda = id;
      _data = _hoje();
      _folgaLiberada = null;
    });
    await _conferirDiaAnterior();
  }

  /// Fazenda escolhida no select da tela inicial: confere o dia anterior
  /// dela.
  void _selecionarFazenda(String? id) {
    if (id != null) _iniciarFazenda(id);
  }

  /// Tela inicial do Resumo (antes das seções). Uma fazenda só: já vem na
  /// tarja azul. Mais de uma: primeiro o select (igual à Chuva); escolhida,
  /// a tarja azul com o ícone de edição para trocar.
  /// "Olá <usuário>!", com o nome em negrito, à esquerda.
  Widget _saudacao() => Container(
    width: double.infinity,
    padding: const EdgeInsets.fromLTRB(24, 28, 24, 0),
    child: Text.rich(
      TextSpan(
        // mesmo peso das conversas das Seções 2 e 4
        style: _textoMedio(20, EstiloApp.azulBarra),
        children: [
          const TextSpan(text: 'Olá '),
          TextSpan(
            text: _primeiroNome,
            style: _negrito(20, EstiloApp.azulBarra),
          ),
          const TextSpan(text: '!'),
        ],
      ),
    ),
  );

  /// Mais de uma fazenda, nenhuma escolhida: saudação, "Selecione uma
  /// Fazenda!" e as fazendas como botões grandes (um toque escolhe). Uma
  /// fazenda só nunca chega aqui: ela já vem escolhida.
  Widget _escolhaDaFazenda() => Expanded(
    child: Column(
      children: [
        // saudação e pergunta fixas no topo; só os botões rolam
        _saudacao(),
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
              for (final f in _fazendas)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                  child: Material(
                    color: Colors.white,
                    elevation: 1,
                    borderRadius: BorderRadius.circular(10),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => _selecionarFazenda(f.key),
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
                                f.value,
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

  Widget _telaInicial() => _fazenda == null
      ? Column(children: [_escolhaDaFazenda()])
      : Column(
          children: [
            if (_fazenda != null)
              // mesma tarja reta das seções (azul de ponta a ponta), com o ícone
              // para trocar de fazenda
              Container(
                width: double.infinity,
                color: _azulTarja,
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
                constraints: const BoxConstraints(minHeight: 48),
                // sem ícone de troca (2026-12-14): para outra fazenda, o
                // Sair do modal "Atenção!" volta para a lista de fazendas
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    _nomeFazenda,
                    style: const TextStyle(fontSize: 13, color: Colors.blue),
                  ),
                ),
              ),
            // saudação: "Olá <usuário>!", com o nome em negrito, à esquerda; só
            // depois de escolher a fazenda
            if (_fazenda != null) _saudacao(),
            if (_fazenda != null) ..._dataDaTelaInicial(),
            // só com a data já conferida e válida para fazer o resumo
            // data já conferida e válida: o modal "Atenção!" abre sozinho
            if (_prontoParaPerguntar) ..._perguntaAtualizacao(),
            const Spacer(),
          ],
        );

  /// Só avança com a seção atual preenchida. Os dados de cada seção ficam
  /// guardados ao ir e voltar.
  Future<void> _proximo() async {
    FocusManager.instance.primaryFocus?.unfocus();
    if (_secao == 2) {
      if (!_secao2Completa) return;
      setState(() {
        _secao = 3;
        // ao entrar na Seção 3 a Observação fica escondida
        _obsLiberada = false;
      });
      // "Animais Esperados" da Seção 3 (sempre atualizado ao entrar)
      await _carregarAnimais();
      return;
    }
    if (_secao == 3) {
      if (_animaisFazenda == null) {
        // não conseguiu consultar os animais (esperados e prenhas): de novo
        await _carregarAnimais();
        return;
      }
      if (_conferiuGado == null) {
        await AppAlert.erro(context, 'Informe se conferiu o gado.');
        return;
      }
      if (_conferiuGado == 'parte' && _pastosConferidos.isEmpty) {
        await AppAlert.erro(context, 'Informe quais pastos foram conferidos.');
        return;
      }
      if (_conferiuGado != 'nao') {
        if (_encontradosController.text.trim().isEmpty) {
          await AppAlert.erro(
            context,
            'Informe o Total de Animais Encontrados.',
          );
          return;
        }
      }
      final dif = _diferenca;
      if (_conferiuGado != 'nao' &&
          dif != null &&
          dif != 0 &&
          _pastosDiferenca.isEmpty) {
        await AppAlert.erro(
          context,
          'Informe em quais pastos está a diferença.',
        );
        return;
      }
      if (_temPrenhas && _conferiuPrenhas == null) {
        await AppAlert.erro(context, 'Informe se conferiu as vacas prenhas.');
        return;
      }
      setState(() => _secao = 4);
      return;
    }
    if (_secao == 4) {
      // Atividades do Curral: alguma atividade marcada (o Próximo fica
      // desativado até isso)
      if (!_secao4Completa) return;
      setState(() => _secao = 5);
      return;
    }
    if (_secao == 5) {
      // Nutrição e Misturas: por enquanto só segue com "Nenhuma Mistura feita
      // hoje" marcado
      if (!_secao5Completa) return;
      setState(() => _secao = 6);
      // serviços em andamento ou a fazer do último resumo entram na lista
      unawaited(_trazerServicosPendentes());
      return;
    }
    if (_secao == 6) {
      // Serviços: por enquanto só segue com "Nenhum serviço necessário hoje"
      if (!_secao6Completa) return;
      setState(() => _secao = 7);
      return;
    }
    if (_secao == 7) {
      // Solicitação de Produtos: segue com "Nenhuma solicitação hoje"
      if (!_secao7Completa) return;
      setState(() => _secao = 8);
      return;
    }
    if (_secao == 8) {
      // Chegada e Saída de Produtos: segue com "Nenhuma Chegada/Saída hoje"
      if (!_secao8Completa) return;
      setState(() => _secao = 9);
      unawaited(_carregarEquipe());
      return;
    }
    if (_secao == 1) {
      if (_fazenda == null) {
        await AppAlert.erro(context, 'Selecione a Fazenda.');
        return;
      }
      // o Próximo fica inativo até confirmar as atividades (ver
      // [_secao1Completa])
      if (!_secao1Completa) return;
      setState(() {
        _secao = 2;
        // toda vez que entra na Seção 2 confirma de novo
        _secao2Confirmada = false;
      });
    }
  }

  void _anterior() {
    FocusManager.instance.primaryFocus?.unfocus();
    if (_secao > 1) {
      setState(() {
        _secao--;
        // voltou da Seção 4 para a 3 (já completa): a Observação continua
        // aparecendo, com o que foi digitado
        if (_secao == 3) _obsLiberada = true;
        // voltou para a Seção 2: confirma de novo
        if (_secao == 2) _secao2Confirmada = false;
      });
    }
  }

  /// Seção 1 pronta para o Próximo: sem atividade registrada no dia, ou com
  /// todas as atividades marcadas (tocadas).
  bool get _secao1Completa =>
      _atividadesRegistradas.keys.every(_atividadesMarcadas.contains);

  /// Seção 2: o Sim do "Você Confirma todas as afirmativas acima?" foi
  /// tocado com a Seção 1 toda marcada.
  bool _secao2Confirmada = false;

  /// Seção 2 pronta para o Próximo: Seção 1 toda marcada e confirmada no
  /// Sim (ou sem nenhuma atividade sem registro, sem afirmativa para
  /// confirmar).
  bool get _secao2Completa =>
      _secao1Completa && (_secao2Confirmada || _chavesNaoRegistradas.isEmpty);

  void _marcarAtividade(String chave, bool marcada) {
    setState(() {
      if (marcada) {
        _atividadesMarcadas.add(chave);
      } else {
        _atividadesMarcadas.remove(chave);
      }
    });
  }

  /// Chaves das atividades sem registro no dia (as da Seção 2).
  Iterable<String> get _chavesNaoRegistradas => _atividades
      .map((a) => a.$1)
      .where((c) => !_atividadesRegistradas.containsKey(c));

  /// Sai do resumo em andamento: com várias fazendas, volta para a lista
  /// "Selecione uma Fazenda!"; com uma só, vai para o menu. O que foi
  /// preenchido é descartado.
  void _sairParaFazendasOuMenu() {
    FocusManager.instance.primaryFocus?.unfocus();
    if (_fazendas.length > 1) {
      setState(() {
        _limparResumo();
        _secaoMaxima = 0;
        _fazenda = null;
      });
    } else {
      _sairDoResumo();
    }
  }

  /// Seta do título (e "voltar" do Android): da Seção 2 em diante volta para
  /// a seção anterior; na Seção 1 (e na tela da data) sai para a lista de
  /// fazendas (várias) ou para o menu (uma); na lista de fazendas, menu.
  void _voltar() {
    if (_secao > 1) {
      _anterior();
    } else if (_secao == 1 && _alterando) {
      FocusManager.instance.primaryFocus?.unfocus();
      {
        // desistiu de alterar: as seções voltam em branco e o dia (que já
        // tem resumo) mostra as opções de novo
        setState(() {
          _secao = 0;
          _alterando = false;
          _resumoSalvo = null;
          _aplicarResumoSalvo = false;
          _limparSecoes();
        });
        _conferirDiaAnterior();
        return;
      }
    } else if (_fazenda != null && _fazendas.length > 1) {
      _sairParaFazendasOuMenu();
    } else if (_secao == 1) {
      _sairDoResumo();
    } else if (widget.onBack != null) {
      widget.onBack!();
    } else {
      Navigator.pop(context);
    }
  }

  /// Seção mostrada na última vez que a rolagem foi acertada.
  int _secaoDaRolagem = -1;

  @override
  Widget build(BuildContext context) {
    // Trocou de seção (Anterior, Próximo, voltar, links): a rolagem é uma
    // só para todas as seções, então a nova começaria rolada como a
    // anterior estava — volta para o início da tela.
    // Fechamento: o campo da vez só muda com o teclado fechado
    if (!_tecladoAberto) {
      _campoDaVezFechamento = _campoDaVezFechamentoAgora;
    }
    if (_secao > _secaoMaxima) _secaoMaxima = _secao;
    if (_secao != _secaoDaRolagem) {
      _secaoDaRolagem = _secao;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _rolagem.hasClients) _rolagem.jumpTo(0);
      });
    }
    // Dentro do rodapé o Resumo fica montado mesmo escondido (ver
    // main_container.dart): escondido, não segura o "voltar" do Android.
    final visivel = TickerMode.of(context);
    return PopScope(
      canPop: !visivel || (_secao == 0 && widget.onBack == null),
      onPopInvokedWithResult: (saiu, _) {
        if (!saiu && visivel) _voltar();
      },
      child: _tela(context),
    );
  }

  Widget _tela(BuildContext context) {
    return Scaffold(
      backgroundColor: _fundoTela,
      appBar: AppBar(
        title: const Text(
          'Resumo Diário da Fazenda',
          style: TextStyle(fontSize: 18, color: Colors.white),
        ),
        backgroundColor: _azul,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.white),
          onPressed: _voltar,
        ),
        actions: const [IndicadorConectividadeWidget(), SizedBox(width: 8)],
      ),
      body: !_carregado
          ? const Center(child: CircularProgressIndicator())
          : _secao == 0
          ? _telaInicial()
          : Column(
              children: [
                _progresso(),
                // Parte fixa da seção (não rola): na Seção 1, a Identificação e o
                // título das Atividades do Dia.
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 4, 24, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: _fixoDaSecao(),
                  ),
                ),
                Expanded(
                  child: Stack(
                    children: [
                      // Só esta parte rola (na Seção 1, as Atividades do Dia)
                      ListView(
                        controller: _rolagem,
                        // espaço no fim para o último item passar do botão Próximo
                        // (que fica por cima, junto com a barra do celular)
                        // (24 dos lados: o mesmo afastamento das bordas em todo o
                        // Resumo — tela inicial, parte fixa e seções)
                        padding: EdgeInsets.fromLTRB(
                          24,
                          0,
                          24,
                          _barraVisivel
                              ? 96 + MediaQuery.of(context).padding.bottom
                              : 16,
                        ),
                        children: _rolavelDaSecao(),
                      ),
                      // Próximo sempre visível; a tela rola por trás dele. Com o
                      // teclado aberto ele sai da frente, para não cobrir o campo
                      // que está sendo digitado — menos na Seção 3, onde fica
                      // acima do teclado (a Observação é o último campo).
                      if (_barraVisivel)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: SafeArea(
                            top: false,
                            // o fundo da barra vai até embaixo (atrás da barra do
                            // celular), para a lista não aparecer ali
                            bottom: false,
                            child: Container(
                              padding: EdgeInsets.fromLTRB(
                                12,
                                10,
                                12,
                                12 + MediaQuery.of(context).padding.bottom,
                              ),
                              // sem a sombra em cima: fica junto com a tela
                              color: _fundoTela,
                              child: Row(
                                children: [
                                  // Anterior (btn-default) a partir da Seção 2
                                  if (_secao > 1) ...[
                                    Expanded(
                                      child: SizedBox(
                                        height: 48,
                                        child: ElevatedButton(
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: const Color(
                                              0xFFE9ECEF,
                                            ),
                                            foregroundColor: const Color(
                                              0xFF333333,
                                            ),
                                            elevation: 0,
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                            ),
                                          ),
                                          onPressed: _anterior,
                                          child: const Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(Icons.arrow_back, size: 20),
                                              SizedBox(width: 8),
                                              Text(
                                                'Anterior',
                                                style: TextStyle(fontSize: 16),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                  ] else
                                    const Spacer(),
                                  Expanded(
                                    child: SizedBox(
                                      height: 48,
                                      child: ElevatedButton(
                                        style: ElevatedButton.styleFrom(
                                          // Seção 9: "Finalizar" verde (btn-success)
                                          backgroundColor: _secao == 9
                                              ? _verdeFinalizar
                                              : _azulBotao,
                                          foregroundColor: Colors.white,
                                          // inativo: o mesmo azul, clareado
                                          disabledBackgroundColor: _azulBotao
                                              .withValues(alpha: 0.35),
                                          disabledForegroundColor: Colors.white,
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(
                                              8,
                                            ),
                                          ),
                                        ),
                                        // Seção 1: inativo até confirmar as
                                        // atividades registradas; Seção 2: até o Sim da
                                        // confirmação; Seção 3: até completar; Seção 4: até marcar uma atividade; Seção 5: até marcar "Nenhuma Mistura" ou ter mistura; Seção 6: até marcar "Nenhum serviço" ou ter serviço; Seção 7: até marcar "Nenhuma solicitação"
                                        onPressed:
                                            (_secao == 1 && !_secao1Completa) ||
                                                (_secao == 2 &&
                                                    !_secao2Completa) ||
                                                (_secao == 3 &&
                                                    !_secao3Completa) ||
                                                (_secao == 4 &&
                                                    !_secao4Completa) ||
                                                (_secao == 5 &&
                                                    !_secao5Completa) ||
                                                (_secao == 6 &&
                                                    !_secao6Completa) ||
                                                (_secao == 7 &&
                                                    !_secao7Completa) ||
                                                (_secao == 8 &&
                                                    !_secao8Completa)
                                            ? null
                                            : _secao == 9
                                            ? _finalizar
                                            : _proximo,
                                        child: _secao == 9 && _gravandoResumo
                                            // gravando: rodinha no botão
                                            ? const SizedBox(
                                                width: 22,
                                                height: 22,
                                                child:
                                                    CircularProgressIndicator(
                                                      strokeWidth: 2.5,
                                                      color: Colors.white,
                                                    ),
                                              )
                                            : _secao == 9
                                            ? Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  const Icon(
                                                    Icons.check,
                                                    size: 20,
                                                  ),
                                                  const SizedBox(width: 8),
                                                  Text(
                                                    // Alterar Resumo: grava
                                                    // por cima
                                                    _alterando
                                                        ? 'Alterar'
                                                        : 'Finalizar',
                                                    style: const TextStyle(
                                                      fontSize: 16,
                                                      color: Colors.white,
                                                    ),
                                                  ),
                                                ],
                                              )
                                            : const Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Text(
                                                    'Próximo',
                                                    style: TextStyle(
                                                      fontSize: 16,
                                                      color: Colors.white,
                                                    ),
                                                  ),
                                                  SizedBox(width: 8),
                                                  Icon(
                                                    Icons.arrow_forward,
                                                    size: 20,
                                                  ),
                                                ],
                                              ),
                                      ),
                                    ),
                                  ),
                                ],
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

  /// Azul claro da tarja (azul a 10% sobre o branco). Na Seção 1 (em teste)
  /// é também o fundo da tela toda.
  static final _azulTarja = Color.alphaBlend(
    Colors.blue.withValues(alpha: 0.1),
    Colors.white,
  );

  /// Fundo da tela e da barra do Próximo: azul da tarja na tela inicial e
  /// nas Seções 1 a 4, branco nas outras.
  Color get _fundoTela => _secao <= 9 ? _azulTarja : Colors.white;

  /// Tarja de todas as seções: fazenda, data, barra de progresso e "Seção X
  /// de 11", de ponta a ponta, sem bordas arredondadas.
  Widget _progresso() {
    return Container(
      width: double.infinity,
      color: _azulTarja,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
      child: _conteudoProgresso(),
    );
  }

  Widget _conteudoProgresso() {
    return Column(
      children: [
        // primeiro a fazenda e a data do resumo
        Row(
          children: [
            Expanded(
              child: Text(
                _nomeFazenda,
                style: const TextStyle(fontSize: 13, color: Colors.blue),
              ),
            ),
            const SizedBox(width: 10),
            Text(_formatar(_data), style: _negrito(13, Colors.blue)),
            // calendário só na Seção 1 (e fora da alteração de um resumo já
            // gravado): trocar a data recomeça o resumo no novo dia
            // sempre na Seção 1; já iniciado, avisa antes de trocar
            if (_secao == 1 && !_alterando)
              InkWell(
                onTap: _trocarDataNaSecao1,
                borderRadius: BorderRadius.circular(16),
                child: const Padding(
                  padding: EdgeInsets.only(left: 8),
                  child: Icon(
                    Icons.calendar_month,
                    color: EstiloApp.azulIcone,
                    size: 22,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: _secao / _totalSecoes,
            minHeight: 10,
            color: _azulBotao,
            backgroundColor: const Color(0xFFD5DCE4),
          ),
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: Text(
            'Seção $_secao de $_totalSecoes',
            style: const TextStyle(fontSize: 13, color: Colors.blue),
          ),
        ),
      ],
    );
  }

  // negrito/tamanho: o título em negrito e maior (ex.: Seções 1 e 2).
  Widget _tituloAzul(
    String texto, {
    bool negrito = false,
    double tamanho = 15,
  }) => Padding(
    padding: const EdgeInsets.fromLTRB(2, 10, 2, 8),
    child: Text(
      texto,
      textAlign: TextAlign.center,
      style: negrito
          ? _negrito(tamanho, Colors.blue[300]!)
          : TextStyle(
              fontSize: tamanho,
              fontWeight: FontWeight.bold,
              color: Colors.blue[300],
            ),
    ),
  );

  /// Parte fixa de cada seção (não rola).
  List<Widget> _fixoDaSecao() => switch (_secao) {
    2 => [
      // mesmo título da Seção 1 (maior e em negrito)
      _tituloAzul('Atividades NÃO Registradas', tamanho: 17),
      const SizedBox(height: 16),
    ],
    // mesmo tamanho do título da Seção 2
    3 => [_tituloAzul('Contagem de Animais Hoje', tamanho: 17)],
    // nova: vai juntar as Seções 5, 6 e 7 (por enquanto só o título)
    4 => [
      _tituloAzul('Atividades do Curral', tamanho: 17),
      // mesmo espaço depois do título da Seção 2
      const SizedBox(height: 16),
    ],
    5 => [
      _tituloAzul('Nutrição e Misturas', tamanho: 17),
      // mesmo espaço depois do título da Seção 4
      const SizedBox(height: 16),
    ],
    6 => [
      _tituloAzul('Serviços', tamanho: 17),
      // mesmo espaço depois do título da Seção 5
      const SizedBox(height: 16),
    ],
    7 => [
      _tituloAzul('Solicitação de Produtos', tamanho: 17),
      // mesmo espaço depois do título da Seção 6
      const SizedBox(height: 16),
    ],
    8 => [
      _tituloAzul('Chegada e Saída de Produtos', tamanho: 17),
      // mesmo espaço depois do título da Seção 7
      const SizedBox(height: 16),
    ],
    9 => [
      _tituloAzul('Fechamento', tamanho: 17),
      // mesmo espaço depois do título da Seção 8
      const SizedBox(height: 16),
    ],
    _ => [
      _tituloAzul('Atividades Registradas', tamanho: 17),
      if (_atividadesRegistradas.isNotEmpty)
        Padding(
          // mesmo espaço depois do título da Seção 2; alinhado aos cards
          padding: const EdgeInsets.only(top: 16, bottom: 10),
          child: Text(
            _atividadesRegistradas.length == 1
                ? 'Clique na Atividade para Confirmar!'
                : 'Clique nas Atividades para Confirmar!',
            style: _negrito(14, _corRotulo),
          ),
        ),
    ],
  };

  /// Campos e selects da Seção 3 direto no fundo azul, sem o painel cinza.
  Widget _semPainel(List<Widget> filhos) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: filhos);

  /// Parte que rola em cada seção (por trás do botão Próximo).
  List<Widget> _rolavelDaSecao() => switch (_secao) {
    1 => _atividadesDoDia(),
    2 => _atividadesNaoRegistradas(),
    3 => _conferenciaRebanho(),
    4 => _conversaCurral(),
    5 => _conversaNutricao(),
    6 => _conversaServicos(),
    7 => _conversaSolicitacao(),
    8 => _conversaChegadaSaida(),
    9 => _conversaFechamento(),
    _ => const [],
  };

  // ---------------------------------------------------------------------
  // Seção 3 — Conferência de Rebanho
  // ---------------------------------------------------------------------

  // negrito: o negrito forte do app (ex.: Seção 3); espacoAntes: espaço
  // acima da pergunta
  Widget _pergunta(
    String texto, {
    bool negrito = false,
    double espacoAntes = 14,
  }) => Padding(
    padding: EdgeInsets.fromLTRB(2, espacoAntes, 2, 8),
    child: Text(
      texto,
      style: negrito
          ? _negrito(15, const Color(0xFF455A64))
          : const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.bold,
              color: Color(0xFF455A64),
            ),
    ),
  );

  /// Um pouco mais grosso que o normal, sem chegar ao negrito (a fonte do
  /// app só tem a versão fina: o traço é engrossado com uma "sombra" leve da
  /// mesma cor). Conversas das Seções 2 e 4.
  static TextStyle _textoMedio(double tamanho, Color cor) => TextStyle(
    fontSize: tamanho,
    color: cor,
    shadows: [Shadow(color: cor, offset: const Offset(0.3, 0))],
  );

  /// FuturaStd Medium (peso real, mais grosso que o [_textoMedio] e sem chegar
  /// ao negrito): os números da Seção 3 (Animais Esperados,
  /// Faltaram/Sobraram) se destacam do texto só pelo peso.
  static TextStyle _textoForte(double tamanho, Color cor) =>
      TextStyle(fontFamily: 'FuturaStdMedium', fontSize: tamanho, color: cor);

  /// Negrito do Resumo Diário: FuturaStd Medium com um reforço leve no traço
  /// — entre a Medium e a Bold (a Bold ficou forte demais; a Futura não tem
  /// peso entre as duas). No lugar do EstiloApp.negrito (Light engrossada).
  static TextStyle _negrito(double tamanho, Color cor) => TextStyle(
    fontFamily: 'FuturaStdMedium',
    fontSize: tamanho,
    color: cor,
    shadows: [Shadow(color: cor, offset: const Offset(0.4, 0))],
  );

  static TextStyle _textoGrosso(Color cor) =>
      _negrito(13, cor).copyWith(height: 1.15);

  /// Opções lado a lado, no mesmo visual das Atividades do Dia: fundo
  /// branco e borda cinza; a escolhida fica com fundo azul claro e borda
  /// azul. Ícone azul no centro e o texto embaixo. [semBorda]: como os cards
  /// da Seção 1 — sem contorno, azul bem claro e, escolhida, azul mais escuro.
  Widget _opcoes(
    List<(String, String, IconData)> opcoes,
    String? escolhida,
    ValueChanged<String> aoEscolher, {
    bool semBorda = false,
  }) {
    const azulIcone = Color(0xFF228cb9);
    return Row(
      children: [
        for (var i = 0; i < opcoes.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () {
                FocusManager.instance.primaryFocus?.unfocus();
                aoEscolher(opcoes[i].$1);
              },
              child: Container(
                // mais quadradas, como no modelo
                height: 96,
                padding: const EdgeInsets.fromLTRB(4, 12, 4, 6),
                decoration: BoxDecoration(
                  color: escolhida == opcoes[i].$1
                      ? (semBorda
                            ? const Color(0xFFCFE5FA)
                            : const Color(0xFFE3F2FD))
                      : (semBorda ? const Color(0xFFF9FCFF) : Colors.white),
                  borderRadius: BorderRadius.circular(8),
                  border: semBorda
                      ? null
                      : Border.all(
                          color: escolhida == opcoes[i].$1
                              ? _azulBotao
                              : const Color(0xFFCFD8DC),
                        ),
                ),
                child: Column(
                  children: [
                    Icon(opcoes[i].$3, size: 28, color: azulIcone),
                    const SizedBox(height: 6),
                    Expanded(
                      child: Center(
                        child: Text(
                          opcoes[i].$2,
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          // a fonte do app só tem a versão fina: o traço é
                          // engrossado com "sombras" da mesma cor
                          style: _textoGrosso(_corRotulo),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  /// "9999 Animais Esperados" (número em negrito, do tamanho do mm da
  /// chuva): Gado Todo = ativos da fazenda; Parte do Gado = os dos pastos
  /// conferidos. Consultando ou sem pastos escolhidos, avisa.
  Widget _animaisEsperados() {
    final esperados = _esperados;
    final texto = _textoMedio(15, _corRotulo);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: esperados == null
          ? Text(
              _carregandoAnimais
                  ? 'Consultando os animais da fazenda...'
                  : _animaisFazenda == null
                  ? 'Não foi possível consultar os animais da fazenda.'
                  : 'Escolha os pastos conferidos.',
              style: texto.copyWith(fontStyle: FontStyle.italic),
            )
          : Text.rich(
              TextSpan(
                style: texto,
                children: [
                  TextSpan(
                    text: '$esperados',
                    style: _textoForte(15, _corRotulo),
                  ),
                  TextSpan(
                    text: esperados == 1
                        ? ' Animal Esperado'
                        : ' Animais Esperados',
                  ),
                ],
              ),
            ),
    );
  }

  /// Select de pastos da Seção 3 (abre [_escolherPastos]) e, embaixo, os
  /// nomes dos escolhidos.
  List<Widget> _seletorPastos(String rotulo, Set<int> escolhidos) => [
    CampoValorTopo(
      rotulo: rotulo,
      corRotulo: _corRotulo,
      valor: escolhidos.isEmpty
          ? ''
          : '${escolhidos.length} pasto(s) selecionado(s)',
      // com pastos escolhidos, mais alto: o "N pasto(s) selecionado(s)" não
      // fica grudado na borda
      altura: escolhidos.isEmpty ? 56 : 66,
      icone: Icon(Icons.arrow_drop_down, color: _corRotulo),
      onTap: () => _escolherPastos(rotulo.replaceFirst('* ', ''), escolhidos),
    ),
    if (escolhidos.isNotEmpty)
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
        child: Text(
          _nomesPastos(escolhidos),
          // só uma referência do que foi escolhido: pequena e em azul claro
          style: TextStyle(
            fontSize: 11,
            fontStyle: FontStyle.italic,
            color: Colors.blue[300],
          ),
        ),
      ),
  ];

  /// Barra Anterior/Próximo na tela: some com o teclado aberto, menos na
  /// Observação Sobre o Rebanho (Seção 3) — campo não obrigatório, os botões
  /// ficam acima do teclado para seguir sem precisar fechá-lo.
  bool get _barraVisivel =>
      !_tecladoAberto || (_secao == 3 && _obsRebanhoFoco.hasFocus);

  /// A fazenda tem vacas prenhas (consultado ao entrar na Seção 3)?
  bool get _temPrenhas => (_vacasPrenhas ?? 0) > 0;

  /// A Observação Sobre o Rebanho nunca aparece ao entrar na Seção 3: só
  /// depois de tocar no Não Conferi (com ou sem vacas prenhas), no OK dos
  /// pastos da diferença ou quando os Encontrados batem com os Esperados.
  bool _obsLiberada = false;
  bool get _obsRebanhoVisivel =>
      _vacasPrenhas != null && (_obsLiberada || _totaisBatem);

  /// Gado Todo / Parte do Gado com os Encontrados iguais aos Esperados: a
  /// Observação aparece, sem levar o cursor (ainda digitando o total).
  bool get _totaisBatem =>
      (_conferiuGado == 'todo' || _conferiuGado == 'parte') &&
      _encontradosController.text.trim().isNotEmpty &&
      _diferenca == 0;

  /// Resposta de uma das perguntas da Seção 3. Com [focarObs] e a Observação
  /// na tela (só no Não Conferi), o cursor vai para ela toda vez, com o
  /// teclado aberto, e a tela rola até deixar a Observação, o teclado e os
  /// botões Anterior/Próximo visíveis.
  void _responderRebanho(VoidCallback mudar, {bool focarObs = true}) {
    setState(mudar);
    // toda vez (mesmo com a Observação já aparecendo antes)
    if (!_obsRebanhoVisivel || !focarObs) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _obsRebanhoFoco.requestFocus();
      // rola até a Observação (também quando o cursor já estava nela)
      _rolarAteObs(comEspera: true);
    });
  }

  /// Rola a Seção 3 até o fim (a Observação é o último campo), depois que a
  /// tela se ajustar. [comEspera]: também repete enquanto o teclado ainda
  /// está abrindo — o Flutter, sozinho, deixaria o campo atrás dos botões.
  void _rolarAteObs({bool comEspera = false}) {
    void rolar() {
      // só na Seção 3: as repetições (enquanto o teclado abre) não podem
      // rolar a seção seguinte se o usuário já tocou no Próximo
      if (!mounted || !_rolagem.hasClients || _secao != 3) return;
      _rolagem.jumpTo(_rolagem.position.maxScrollExtent);
    }

    WidgetsBinding.instance.addPostFrameCallback((_) => rolar());
    if (!comEspera) return;
    for (final ms in const [300, 600, 900, 1300]) {
      Future.delayed(Duration(milliseconds: ms), rolar);
    }
  }

  /// Seção 3 — "Contagem de Animais Hoje". Com vacas prenhas na fazenda,
  /// primeiro "Conferiu as Vacas Prenhas?" e, respondida, "Conferiu o Gado?";
  /// sem prenhas, direto "Conferiu o Gado?". A Observação aparece no Não
  /// Conferi (ver [_obsLiberada]). O Próximo fica desativado até completar
  /// (ver [_secao3Completa]).
  List<Widget> _conferenciaRebanho() => [
    // antes de saber se tem vacas prenhas (consulta no servidor)
    if (_vacasPrenhas == null) ...[
      const SizedBox(height: 16),
      Text(
        _carregandoAnimais
            ? 'Consultando os animais da fazenda...'
            : 'Não foi possível consultar os animais da fazenda.',
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 15,
          fontStyle: FontStyle.italic,
          color: _corRotulo,
        ),
      ),
      if (!_carregandoAnimais)
        Center(
          child: TextButton(
            onPressed: _carregarAnimais,
            child: const Text('Tentar novamente'),
          ),
        ),
    ] else ...[
      // só quando a fazenda tem vacas prenhas (Positivas e ainda sem
      // nascimento, aborto, natimorto ou absorção): vem primeiro
      if (_temPrenhas) ...[
        _pergunta('Conferiu as Vacas Prenhas?', negrito: true),
        _opcoes(
          const [
            ('sim', 'Sim', Icons.check_circle_outline),
            ('nao', 'Não', Icons.highlight_off),
          ],
          _conferiuPrenhas,
          // só mostra o "Conferiu o Gado?" (o cursor não vai para a
          // Observação)
          (v) => _responderRebanho(() => _conferiuPrenhas = v, focarObs: false),
          semBorda: true,
        ),
      ],
      // com prenhas, depois de responder a pergunta delas
      if (!_temPrenhas || _conferiuPrenhas != null) ..._perguntaConferiuGado(),
      // a Observação só depois do Não Conferi
      if (_obsRebanhoVisivel) ...[
        const SizedBox(height: 14),
        _semPainel([
          CampoTextoTopo(
            rotulo: 'Observação ou Problemas sobre o rebanho',
            corRotulo: _corRotulo,
            controller: _obsRebanhoController,
            focusNode: _obsRebanhoFoco,
            altura: null,
            linhas: 2,
            textCapitalization: TextCapitalization.sentences,
          ),
        ]),
      ],
    ],
  ];

  /// "Conferiu o Gado?" com Gado Todo / Parte do Gado / Não Conferi e os
  /// campos de cada um.
  List<Widget> _perguntaConferiuGado() => [
    // depois das vacas prenhas, com mais espaço antes
    _pergunta(
      'Conferiu o Gado?',
      negrito: true,
      espacoAntes: _temPrenhas ? 26 : 14,
    ),
    _opcoes(
      const [
        ('todo', 'Gado Todo', Icons.done_all),
        ('parte', 'Parte do Gado', Icons.rule),
        ('nao', 'Não Conferi', Icons.block),
      ],
      _conferiuGado,
      (v) {
        _responderRebanho(
          () {
            // toda troca entre Gado Todo, Parte do Gado e Não Conferi começa
            // do zero: limpa os campos e os selects da opção anterior
            if (v != _conferiuGado) {
              _encontradosController.clear();
              _pastosConferidos.clear();
              _pastosDiferenca.clear();
            }
            _conferiuGado = v;
            // a Observação aparece só no Não Conferi
            _obsLiberada = v == 'nao';
          },
          // só o Não Conferi leva o cursor para a Observação (Gado Todo e
          // Parte do Gado ainda têm campos a preencher)
          focarObs: v == 'nao',
        );
        // Gado Todo: com os Animais Esperados na tela, o cursor vai para os
        // Encontrados e o teclado abre
        if (v == 'todo') {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _encontradosFoco.requestFocus();
          });
        }
      },
      semBorda: true,
    ),
    // os totais só com "Gado Todo" ou "Parte do Gado"
    if (_conferiuGado == 'todo' || _conferiuGado == 'parte') ...[
      const SizedBox(height: 10),
      _semPainel([
        // Parte do Gado: primeiro os pastos conferidos
        if (_conferiuGado == 'parte') ...[
          ..._seletorPastos(
            '* Quais pastos foram conferidos?',
            _pastosConferidos,
          ),
          const SizedBox(height: 10),
        ],
        // Esperados, Encontrados e a diferença: no Gado Todo direto; na Parte
        // do Gado, depois de escolher os pastos conferidos
        if (_conferiuGado == 'todo' || _pastosConferidos.isNotEmpty) ...[
          _animaisEsperados(),
          const SizedBox(height: 10),
          // o campo da largura do rótulo (o total tem poucos dígitos) — com o
          // valor digitado o rótulo fica pequeno em cima e o campo encolhe —
          // e, na mesma linha, a diferença (frase, só leitura)
          Row(
            children: [
              SizedBox(
                width: _larguraDoRotulo(
                  '* Totais de Animais Encontrados',
                  tamanho: _encontradosController.text.isEmpty ? 14 : 11,
                ),
                child: CampoTextoTopo(
                  rotulo: '* Totais de Animais Encontrados',
                  rotuloNegrito: 'Encontrados',
                  altura: 80,
                  corRotulo: _corRotulo,
                  controller: _encontradosController,
                  focusNode: _encontradosFoco,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  onChanged: (_) => _totaisMudaram(),
                ),
              ),
              if ((_diferenca ?? 0) != 0) ...[
                const SizedBox(width: 12),
                Expanded(child: _fraseDiferenca(_diferenca!)),
              ],
            ],
          ),
          // Totais diferentes: os pastos da diferença
          if ((_diferenca ?? 0) != 0) ...[
            const SizedBox(height: 10),
            ..._seletorPastos(
              '* Em quais pastos está a diferença?',
              _pastosDiferenca,
            ),
          ],
        ],
      ]),
    ],
  ];

  /// Seção 3 pronta para o Próximo: animais consultados, vacas prenhas
  /// respondidas (se tiver), "Conferiu o Gado?" respondido e, no Gado Todo /
  /// Parte do Gado, os pastos conferidos, os Encontrados e, com diferença,
  /// os pastos dela.
  bool get _secao3Completa {
    if (_animaisFazenda == null) return false;
    if (_temPrenhas && _conferiuPrenhas == null) return false;
    final gado = _conferiuGado;
    if (gado == null) return false;
    if (gado == 'nao') return true;
    if (gado == 'parte' && _pastosConferidos.isEmpty) return false;
    if (_encontradosController.text.trim().isEmpty) return false;
    return (_diferenca ?? 0) == 0 || _pastosDiferenca.isNotEmpty;
  }

  /// Seção 1 — "Atividades Registradas": uma linha por atividade registrada
  /// no dia, em cards com ícone (ver [_atividade]). Tocar no card
  /// marca (azul mais forte e check verde); tocar de novo desmarca.
  List<Widget> _atividadesDoDia() => [
    if (_atividadesRegistradas.isEmpty)
      Padding(
        padding: const EdgeInsets.only(top: 24),
        child: Text(
          'Nenhuma Atividade',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 15, color: _corRotulo),
        ),
      ),
    // só as já registradas no sistema
    for (final a in _atividades)
      if (_atividadesRegistradas[a.$1] case final linha?) ...[
        _atividade(a.$1, linha.$1, linha.$2, linha.$3, a.$3, a.$4),
        const SizedBox(height: 8),
      ],
  ];

  /// Seção 2: como cada atividade sem registro no dia aparece na conversa
  /// (texto normal + a palavra que vira link para o programa).
  static const _frasesNaoRegistradas = <String, (String, String)>{
    'choveu': ('não ', 'Choveu'),
    'mudei_pasto': ('os animais estão nos mesmos ', 'Pastos'),
    'nutricao': ('ninguém distribuiu ', 'Nutrição'),
    'nascimento': ('não houve ', 'Nascimentos'),
    'aborto_natimorto': ('nenhum animal ', 'Abortou/Natimorto'),
    'morte': ('nenhum animal ', 'Morreu'),
  };

  /// Seção 2 — "Atividades NÃO Registradas": uma conversa com o usuário
  /// logado contando o que não tem registro da fazenda no dia, ex.:
  /// "Reinaldo! Hoje não Choveu, os animais estão nos mesmos Pastos, ...",
  /// direto no fundo azul (sem card). As palavras de cada atividade aparecem
  /// como link (sublinhado) para o programa (ver
  /// [_abrirPrograma]). Embaixo, a confirmação com o botão Sim (ver
  /// [_confirmarSecao2]).
  List<Widget> _atividadesNaoRegistradas() {
    final chaves = _chavesNaoRegistradas.toList();
    if (chaves.isEmpty) {
      return [
        Padding(
          padding: const EdgeInsets.only(top: 24),
          child: Text(
            'Todas as atividades do dia estão registradas no sistema!',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 15, color: _corRotulo),
          ),
        ),
      ];
    }
    final hoje = DateUtils.isSameDay(_data, _hoje());
    // visual de link: azul padrão de link (o da internet) e sublinhado
    const azulLink = Color(0xFF0645AD);
    final link = _textoMedio(
      17,
      azulLink,
    ).copyWith(decoration: TextDecoration.underline, decorationColor: azulLink);
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(0, 4, 0, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('$_primeiroNome!', style: _negrito(19, _corRotulo)),
            const SizedBox(height: 10),
            Text.rich(
              TextSpan(
                style: _textoMedio(17, _corRotulo).copyWith(height: 1.5),
                children: [
                  // dia passado: a data no lugar do "Hoje"
                  TextSpan(
                    text: hoje ? 'Hoje ' : 'No dia ${_formatar(_data)} ',
                  ),
                  for (var i = 0; i < chaves.length; i++) ...[
                    if (i > 0) const TextSpan(text: ', '),
                    TextSpan(text: _frasesNaoRegistradas[chaves[i]]!.$1),
                    WidgetSpan(
                      alignment: PlaceholderAlignment.baseline,
                      baseline: TextBaseline.alphabetic,
                      child: GestureDetector(
                        onTap: () => _abrirPrograma(chaves[i]),
                        child: Text(
                          _frasesNaoRegistradas[chaves[i]]!.$2,
                          style: link,
                        ),
                      ),
                    ),
                  ],
                  const TextSpan(text: '.'),
                ],
              ),
            ),
            const SizedBox(height: 24),
            Text(
              'Você Confirma todas as afirmativas acima?',
              style: _negrito(17, _corRotulo),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: 140,
              height: 44,
              child: ElevatedButton(
                // branco com sombra leve até tocar; confirmado, azul com o check
                style: ElevatedButton.styleFrom(
                  backgroundColor: _secao2Confirmada
                      ? _azulBotao
                      : Colors.white,
                  foregroundColor: _secao2Confirmada
                      ? Colors.white
                      : _azulBotao,
                  elevation: _secao2Confirmada ? 0 : 2,
                  shadowColor: Colors.black.withValues(alpha: 0.4),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                onPressed: _confirmarSecao2,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_secao2Confirmada) ...[
                      const Icon(Icons.check, size: 20),
                      const SizedBox(width: 6),
                    ],
                    const Text('Sim', style: TextStyle(fontSize: 16)),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    ];
  }

  /// Seção 4 — "Atividades do Curral": conversa com o usuário logado, como
  /// na Seção 2, começando pela pesagem do dia.
  List<Widget> _conversaCurral() {
    final hoje = DateUtils.isSameDay(_data, _hoje());
    final quando = hoje ? 'Hoje' : 'No dia ${_formatar(_data)}';
    final pesados = _animaisPesados;
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(0, 4, 0, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('$_primeiroNome!', style: _negrito(19, _corRotulo)),
            const SizedBox(height: 10),
            Text.rich(
              TextSpan(
                // mesmo peso do "Me conta mais clicando nas Atividades..."
                style: _negrito(17, _corRotulo).copyWith(height: 1.5),
                children: pesados > 0
                    ? [
                        TextSpan(text: '$quando pesamos '),
                        TextSpan(text: '$pesados'),
                        TextSpan(
                          text: ' ${pesados == 1 ? 'animal' : 'animais'}.',
                        ),
                      ]
                    : [TextSpan(text: '$quando não pesamos animais.')],
              ),
            ),
          ],
        ),
      ),
      // cards das atividades, no padrão da Seção 1
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text(
          'Me conta mais clicando nas Atividades para Confirmar!',
          // sem o negrito (a frase de cima é que fica em destaque)
          style: _textoMedio(14, _corRotulo),
        ),
      ),
      // "Nenhuma das Atividades" fica escondida enquanto tiver alguma atividade
      // marcada (evita apagar tudo num toque sem querer); desmarcou todas, volta
      for (final a in _atividadesCurralDia)
        if (a.$1 != 'nenhuma' ||
            !_curralMarcadas.any((c) => c != 'nenhuma')) ...[
          _cardSecao1(
            // Aplicamos Remédio(s): com a quantidade de remédios da lista,
            // como o "Adicionar Serviço (N)" das outras seções
            a.$1 == 'remedio' && _qtdeRemedios > 0
                ? '${a.$2} ($_qtdeRemedios)'
                : a.$2,
            a.$3,
            _curralMarcadas.contains(a.$1),
            (v) => a.$1 == 'remedio' ? _abrirRemedio() : _marcarCurral(a.$1, v),
          ),
          const SizedBox(height: 8),
        ],
      // outras atividades ou observações (não obrigatório)
      const SizedBox(height: 6),
      CampoTextoTopo(
        rotulo: 'Descreva outras atividades ou observações',
        corRotulo: _corRotulo,
        controller: _outrasAtividadesController,
        altura: null,
        linhas: 2,
        textCapitalization: TextCapitalization.sentences,
      ),
    ];
  }

  /// Seção 5 — "Nutrição e Misturas": conversa com o usuário logado, como
  /// na Seção 4.
  List<Widget> _conversaNutricao() => [
    Padding(
      padding: const EdgeInsets.fromLTRB(0, 4, 0, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('$_primeiroNome!', style: _negrito(19, _corRotulo)),
          const SizedBox(height: 10),
          Text(
            'Agora vamos para a Fábrica de Ração!',
            style: _textoMedio(17, _corRotulo).copyWith(height: 1.5),
          ),
        ],
      ),
    ),
    // cards no padrão da Seção 4
    // abre o modal "Mistura(s)"; marcado enquanto tiver alguma mistura
    _cardSecao1(
      _misturas.isEmpty
          ? 'Adicionar Mistura'
          : 'Adicionar Mistura (${_misturas.length})',
      Icons.add_circle_outline,
      _misturas.isNotEmpty,
      (_) => _abrirMisturas(),
    ),
    const SizedBox(height: 8),
    // escondido enquanto tiver lançamento (evita apagar tudo num toque sem
    // querer); excluiu todos, volta
    if (_misturas.isEmpty)
      _cardSecao1(
        'Nenhuma Mistura feita hoje',
        Icons.block,
        _nenhumaMistura,
        // marcar "Nenhuma Mistura" apaga as misturas feitas
        (v) => setState(() {
          _nenhumaMistura = v;
          if (v) _misturas = [];
        }),
      ),
    const SizedBox(height: 8),
  ];

  /// Seção 6 — "Serviços": conversa com o usuário logado, como na Seção 5,
  /// e os cards no padrão da Seção 4.
  List<Widget> _conversaServicos() => [
    Padding(
      padding: const EdgeInsets.fromLTRB(0, 4, 0, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('$_primeiroNome!', style: _negrito(19, _corRotulo)),
          const SizedBox(height: 10),
          // pendentes do último resumo: primeiro confirmar um a um
          if (_pendentes.isNotEmpty)
            Text(
              _pendentes.length == 1
                  ? 'Temos 1 serviço pendente'
                        '${_pendentesDe == null ? '' : ' do dia ${_formatar(_pendentesDe!)}'}. '
                        'Confirme se foi feito ou continua como está.'
                  : 'Temos ${_pendentes.length} serviços pendentes'
                        '${_pendentesDe == null ? '' : ' do dia ${_formatar(_pendentesDe!)}'}. '
                        'Confirme cada um: se foi feito ou continua como está.',
              style: _textoMedio(17, _corRotulo).copyWith(height: 1.5),
            )
          else
            Text(
              // já confirmou os pendentes: pergunta pelos outros
              _pendentesTrazidos > 0
                  ? 'Quais outros serviços foram necessários hoje?'
                  : 'Quais os serviços foram necessários hoje?',
              style: _textoMedio(17, _corRotulo).copyWith(height: 1.5),
            ),
        ],
      ),
    ),
    if (_pendentes.isNotEmpty)
      for (var n = 0; n < _pendentes.length; n++) _cardPendente(n)
    else
      ..._cardsServicos(),
  ];

  /// Cards da Seção 6 (depois dos pendentes confirmados): Adicionar Serviço
  /// e Nenhum serviço necessário hoje.
  List<Widget> _cardsServicos() => [
    // abre o modal "Serviço(s)"; marcado enquanto tiver algum serviço
    _cardSecao1(
      _servicos.isEmpty
          ? 'Adicionar Serviço'
          : 'Adicionar Serviço (${_servicos.length})',
      Icons.add_circle_outline,
      _servicos.isNotEmpty,
      (_) => _abrirServicos(),
    ),
    const SizedBox(height: 8),
    // escondido enquanto tiver lançamento (evita apagar tudo num toque sem
    // querer); excluiu todos, volta
    if (_servicos.isEmpty)
      _cardSecao1(
        'Nenhum serviço necessário hoje',
        Icons.block,
        _nenhumServico,
        // marcar "Nenhum serviço" apaga os serviços incluídos
        (v) => setState(() {
          _nenhumServico = v;
          if (v) _servicos = [];
        }),
      ),
    const SizedBox(height: 8),
  ];

  /// Seção 7 — "Solicitação de Produtos": conversa com o usuário logado e os
  /// cards, no padrão das Seções 5 e 6 ("Adicionar" antes do "Nenhuma").
  List<Widget> _conversaSolicitacao() => [
    Padding(
      padding: const EdgeInsets.fromLTRB(0, 4, 0, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('$_primeiroNome!', style: _negrito(19, _corRotulo)),
          const SizedBox(height: 10),
          Text(
            'O que precisa ser comprado ou reposto?',
            style: _textoMedio(17, _corRotulo).copyWith(height: 1.5),
          ),
        ],
      ),
    ),
    // abre o modal "Pedido"; marcado quando há pedidos
    _cardSecao1(
      _pedidos.isEmpty
          ? 'Adicionar Produtos'
          : 'Adicionar Produtos (${_pedidos.length})',
      Icons.add_circle_outline,
      _pedidos.isNotEmpty,
      (_) => _abrirPedidos(),
    ),
    const SizedBox(height: 8),
    // escondido enquanto tiver lançamento (evita apagar tudo num toque sem
    // querer); excluiu todos, volta
    if (_pedidos.isEmpty)
      _cardSecao1(
        'Nenhuma solicitação hoje',
        Icons.block,
        _nenhumaSolicitacao,
        (v) => setState(() {
          _nenhumaSolicitacao = v;
          if (v) _pedidos = [];
        }),
      ),
    const SizedBox(height: 8),
  ];

  /// Seção 8 — "Chegada e Saída de Produtos": conversa com o usuário logado,
  /// os cards "Adicionar Chegada ou Saída" e "Nenhuma Chegada/Saída hoje".
  List<Widget> _conversaChegadaSaida() => [
    Padding(
      padding: const EdgeInsets.fromLTRB(0, 4, 0, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('$_primeiroNome!', style: _negrito(19, _corRotulo)),
          const SizedBox(height: 10),
          Text(
            'Quais produtos chegaram ou saíram da fazenda hoje?',
            style: _textoMedio(17, _corRotulo).copyWith(height: 1.5),
          ),
        ],
      ),
    ),
    // abre o modal "Chegada / Saída"; marcado quando há lançamentos
    _cardSecao1(
      _movimentos.isEmpty
          ? 'Adicionar Chegada ou Saída'
          : 'Adicionar Chegada ou Saída (${_movimentos.length})',
      Icons.add_circle_outline,
      _movimentos.isNotEmpty,
      (_) => _abrirChegadaSaida(),
    ),
    const SizedBox(height: 8),
    // escondido enquanto tiver lançamento (evita apagar tudo num toque sem
    // querer); excluiu todos, volta
    if (_movimentos.isEmpty)
      _cardSecao1(
        'Nenhuma Chegada/Saída hoje',
        Icons.block,
        _nenhumaChegadaSaida,
        (v) => setState(() {
          _nenhumaChegadaSaida = v;
          if (v) _movimentos = [];
        }),
      ),

    const SizedBox(height: 8),
  ];

  /// Seção 9 — "Fechamento" (a última): conversa com o usuário logado, uso
  /// do trator (início, término e motivos), bomba d'água (início e término)
  /// e as observações gerais do dia.
  List<Widget> _conversaFechamento() => [
    Padding(
      padding: const EdgeInsets.fromLTRB(0, 4, 0, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('$_primeiroNome!', style: _negrito(19, _corRotulo)),
          const SizedBox(height: 10),
          Text(
            'Me conta mais sobre o uso de máquinas, sobre a equipe ou alguma '
            'observação que você queira informar.',
            style: _textoMedio(17, _corRotulo).copyWith(height: 1.5),
          ),
        ],
      ),
    ),
    _tituloGrupo('Uso do Trator', Icons.agriculture),
    _linhaHoras(
      'trator',
      _tratorInicio,
      _tratorTermino,
      (h) => _tratorInicio = h,
      (h) => _tratorTermino = h,
    ),
    const SizedBox(height: 12),
    _daVezFechamento('trator_motivos', _selectMotivos()),
    // "Outros" marcado (sozinho ou com outros): descrever
    if (_motivosMarcados.contains('Outros')) ...[
      const SizedBox(height: 12),
      _daVezFechamento(
        'trator_outros',
        CampoTextoTopo(
          rotulo: 'Descreva outros motivos',
          corRotulo: _corRotulo,
          controller: _outrosMotivosController,
          onTap: _fecharMotivos,
          // o campo da vez acompanha o que é digitado
          onChanged: (_) => setState(() {}),
          textCapitalization: TextCapitalization.sentences,
        ),
      ),
    ],
    const SizedBox(height: 18),
    _tituloGrupo("Bomba d'água", Icons.water_drop_outlined),
    _linhaHoras(
      'bomba',
      _bombaInicio,
      _bombaTermino,
      (h) => _bombaInicio = h,
      (h) => _bombaTermino = h,
    ),
    const SizedBox(height: 18),
    _tituloGrupo('Equipe do Dia', Icons.groups_outlined),
    ..._equipeDoDia(),
    const SizedBox(height: 18),
    CampoTextoTopo(
      rotulo: 'Observações gerais do dia',
      corRotulo: _corRotulo,
      controller: _obsGeraisController,
      onTap: _fecharMotivos,
      altura: null,
      linhas: 3,
      textCapitalization: TextCapitalization.sentences,
    ),
    const SizedBox(height: 8),
  ];

  /// Equipe do Dia: cada funcionário da fazenda (nome em negrito) com as
  /// presenças em 2 x 2 (uma, obrigatória), no padrão dos botões da
  /// Urgência do Pedido — sem efeito de toque.
  List<Widget> _equipeDoDia() {
    final equipe = _equipe;
    if (equipe == null) {
      return [
        if (_carregandoEquipe)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Center(
              child: SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2.5),
              ),
            ),
          )
        else
          // não carregou (sem internet ou erro): tentar de novo
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _carregarEquipe,
              icon: const Icon(Icons.refresh, size: 20),
              label: const Text('Carregar os funcionários'),
            ),
          ),
      ];
    }
    if (equipe.isEmpty) {
      return [
        Padding(
          padding: const EdgeInsets.only(left: 2),
          child: Text(
            'Nenhum funcionário cadastrado nesta fazenda.',
            style: _textoMedio(14, _corRotulo),
          ),
        ),
      ];
    }
    Widget opcao(int id, String p) {
      final marcada = _presencaMarcada[id] == p;
      return Expanded(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            FocusManager.instance.primaryFocus?.unfocus();
            _fecharMotivos();
            setState(() => _presencaMarcada[id] = p);
          },
          child: Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            decoration: BoxDecoration(
              color: marcada
                  ? const Color(0xFFCFE5FA)
                  : const Color(0xFFF9FCFF),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      p,
                      maxLines: 1,
                      style: TextStyle(
                        fontFamily: 'FuturaStdMedium',
                        fontSize: 14,
                        color: _corRotulo,
                      ),
                    ),
                  ),
                ),
                if (marcada) ...[
                  const SizedBox(width: 4),
                  Icon(Icons.check, color: Colors.green[600], size: 20),
                ],
              ],
            ),
          ),
        ),
      );
    }

    return [
      for (final f in equipe) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 4, 0, 6),
          child: Text(_doisNomes(f.nome), style: _textoMedio(15, _corRotulo)),
        ),
        Row(
          children: [
            opcao(f.id, _presencas[0]),
            const SizedBox(width: 8),
            opcao(f.id, _presencas[1]),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            opcao(f.id, _presencas[2]),
            const SizedBox(width: 8),
            opcao(f.id, _presencas[3]),
          ],
        ),
        const SizedBox(height: 10),
      ],
    ];
  }

  /// Só os dois primeiros nomes do funcionário (com o "da", "de" etc. no
  /// meio, vai até o nome seguinte: "José da Silva").
  static String _doisNomes(String nome) {
    const ligacoes = {'da', 'de', 'do', 'das', 'dos', 'e'};
    final partes = nome.trim().split(RegExp(r'\s+'));
    if (partes.length <= 2) return partes.join(' ');
    final ate = ligacoes.contains(partes[1].toLowerCase()) ? 3 : 2;
    return partes.take(ate).join(' ');
  }

  /// Título de um grupo da Seção 9 (Uso do Trator, Bomba d'água).
  Widget _tituloGrupo(String texto, IconData icone) => Padding(
    padding: const EdgeInsets.only(left: 2, bottom: 8),
    child: Row(
      children: [
        Icon(icone, size: 22, color: const Color(0xFF228cb9)),
        const SizedBox(width: 8),
        Text(texto, style: _negrito(16, _corRotulo)),
      ],
    ),
  );

  void _fecharMotivos() {
    if (_motivosAberto) setState(() => _motivosAberto = false);
  }

  /// Início e Término lado a lado.
  Widget _linhaHoras(
    String grupo,
    TimeOfDay? inicio,
    TimeOfDay? termino,
    void Function(TimeOfDay?) aoMudarInicio,
    void Function(TimeOfDay?) aoMudarTermino,
  ) => Row(
    children: [
      Expanded(
        child: _daVezFechamento(
          '${grupo}_inicio',
          _campoHora('Início', inicio, aoMudarInicio),
        ),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: _daVezFechamento(
          '${grupo}_termino',
          _campoHora('Término', termino, aoMudarTermino),
        ),
      ),
    ],
  );

  /// Fechamento — padrão "campo da vez" (CLAUDE.md do app), só no Uso do
  /// Trator e na Bomba d'água e só depois que o usuário começou a preencher
  /// o grupo: o primeiro campo vazio dele ganha a borda azul. null = nada.
  String? get _campoDaVezFechamentoAgora {
    final tratorIniciado =
        _tratorInicio != null ||
        _tratorTermino != null ||
        _motivosMarcados.isNotEmpty;
    final bombaIniciada = _bombaInicio != null || _bombaTermino != null;
    final campos = <(String, bool)>[
      if (tratorIniciado) ...[
        ('trator_inicio', _tratorInicio != null),
        ('trator_termino', _tratorTermino != null),
        ('trator_motivos', _motivosMarcados.isNotEmpty),
        if (_motivosMarcados.contains('Outros'))
          ('trator_outros', _outrosMotivosController.text.trim().isNotEmpty),
      ],
      if (bombaIniciada) ...[
        ('bomba_inicio', _bombaInicio != null),
        ('bomba_termino', _bombaTermino != null),
      ],
    ];
    for (final c in campos) {
      if (!c.$2) return c.$1;
    }
    return null;
  }

  /// Campo da vez mostrado no Fechamento: com o teclado aberto fica parado;
  /// ao fechar, vai para o próximo vazio.
  String? _campoDaVezFechamento;

  Widget _daVezFechamento(String campo, Widget filho) =>
      CampoDaVez(ativo: _campoDaVezFechamento == campo, child: filho);

  /// Campo de hora: toque abre o relógio (24 horas); preenchido, o (x) limpa.
  Widget _campoHora(
    String rotulo,
    TimeOfDay? valor,
    void Function(TimeOfDay?) aoMudar,
  ) => CampoValorTopo(
    rotulo: rotulo,
    corRotulo: _corRotulo,
    valor: valor == null ? '' : _formatarHora(valor),
    icone: valor == null
        ? Icon(Icons.access_time, color: _corRotulo, size: 22)
        : GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() => aoMudar(null)),
            child: Icon(Icons.close, color: _corRotulo, size: 20),
          ),
    onTap: () async {
      FocusManager.instance.primaryFocus?.unfocus();
      _fecharMotivos();
      final hora = await _escolherHora(rotulo, valor ?? TimeOfDay.now());
      if (hora != null && mounted) setState(() => aoMudar(hora));
    },
  );

  /// Escolha da hora em roletas (horas 00 a 23 e minutos 00 a 59, girando),
  /// no padrão dos modais do Resumo: fundo cinza, Cancelar e OK.
  Future<TimeOfDay?> _escolherHora(String rotulo, TimeOfDay inicial) {
    var escolhida = inicial;
    return showDialog<TimeOfDay>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.grey[200],
        insetPadding: const EdgeInsets.symmetric(horizontal: 40),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 14, 12, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                rotulo,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 18, color: _azul),
              ),
              const SizedBox(height: 8),
              Container(
                height: 200,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: CupertinoTheme(
                  data: const CupertinoThemeData(
                    textTheme: CupertinoTextThemeData(
                      dateTimePickerTextStyle: TextStyle(
                        fontSize: 24,
                        color: Colors.black87,
                      ),
                    ),
                  ),
                  child: CupertinoDatePicker(
                    mode: CupertinoDatePickerMode.time,
                    use24hFormat: true,
                    initialDateTime: DateTime(
                      2000,
                      1,
                      1,
                      inicial.hour,
                      inicial.minute,
                    ),
                    onDateTimeChanged: (d) =>
                        escolhida = TimeOfDay(hour: d.hour, minute: d.minute),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 46,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFE9ECEF),
                          foregroundColor: const Color(0xFF333333),
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text(
                          'Cancelar',
                          style: TextStyle(fontSize: 15),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: SizedBox(
                      height: 46,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _azulBotao,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                        onPressed: () => Navigator.pop(ctx, escolhida),
                        child: const Text('OK', style: TextStyle(fontSize: 15)),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _formatarHora(TimeOfDay h) =>
      '${h.hour.toString().padLeft(2, '0')}:'
      '${h.minute.toString().padLeft(2, '0')}';

  /// Select "Motivo do Uso" de vários, no mesmo padrão dos outros selects de
  /// vários (Sintomas, Pastos): lista aberta embaixo do campo, um toque marca
  /// ou desmarca, e os marcados aparecem embaixo do campo em azul claro.
  Widget _selectMotivos() {
    final marcados = [
      for (final m in _motivosTrator)
        if (_motivosMarcados.contains(m)) m,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CampoValorTopo(
          rotulo: 'Motivo do Uso',
          corRotulo: _corRotulo,
          valor: marcados.isEmpty ? '' : '${marcados.length} selecionado(s)',
          altura: marcados.isEmpty ? 56 : 66,
          icone: Icon(
            _motivosAberto ? Icons.arrow_drop_up : Icons.arrow_drop_down,
            color: _corRotulo,
          ),
          onTap: () {
            FocusManager.instance.primaryFocus?.unfocus();
            setState(() => _motivosAberto = !_motivosAberto);
          },
        ),
        if (_motivosAberto)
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
                for (final m in _motivosTrator)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: Material(
                      color: _motivosMarcados.contains(m)
                          ? const Color(0xFFD6E8FA)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(6),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(6),
                        onTap: () => setState(() {
                          if (!_motivosMarcados.remove(m)) {
                            _motivosMarcados.add(m);
                          }
                          if (!_motivosMarcados.contains('Outros')) {
                            _outrosMotivosController.clear();
                          }
                        }),
                        child: Container(
                          height: 40,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  m,
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: _motivosMarcados.contains(m)
                                        ? _azul
                                        : Colors.black87,
                                  ),
                                ),
                              ),
                              if (_motivosMarcados.contains(m))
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
        if (marcados.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
            child: Text(
              marcados.join(', '),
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

  /// "Finalizar" (Seção 9): confere os campos do Fechamento. A gravação do
  /// Resumo no servidor vem nas próximas etapas.
  Future<void> _finalizar() async {
    FocusManager.instance.primaryFocus?.unfocus();
    _fecharMotivos();
    String? erro;
    if ((_tratorInicio == null) != (_tratorTermino == null)) {
      erro = 'Informe o Início e o Término do uso do Trator.';
    } else if (_tratorInicio != null && _motivosMarcados.isEmpty) {
      erro = 'Selecione o Motivo do Uso do Trator.';
    } else if (_motivosMarcados.contains('Outros') &&
        _outrosMotivosController.text.trim().isEmpty) {
      erro = 'Descreva outros motivos.';
    } else if ((_bombaInicio == null) != (_bombaTermino == null)) {
      erro = "Informe o Início e o Término da Bomba d'água.";
    } else if (_equipe == null) {
      erro = 'Carregue os funcionários da Equipe do Dia.';
    } else {
      // Equipe do Dia: uma presença para cada funcionário
      for (final f in _equipe!) {
        if (!_presencaMarcada.containsKey(f.id)) {
          erro = 'Marque a presença de ${_doisNomes(f.nome)} na Equipe do Dia.';
          break;
        }
      }
    }
    if (erro != null) {
      await AppAlert.erro(context, erro);
      return;
    }
    await _gravarResumo();
  }

  /// Grava o Resumo no servidor (só online). Gravou: avisa, limpa a tela e
  /// sai do programa, de volta para a tela inicial do aplicativo.
  Future<void> _gravarResumo() async {
    final bd = _bd;
    final fazenda = _fazenda;
    if (bd == null || fazenda == null || _gravandoResumo) return;
    final dia = _data;
    final dados = _dadosDoResumo();
    setState(() => _gravandoResumo = true);
    final nivel = await ConnectivityService.instance.verificarAgora();
    String? erro = _mensagemSemInternet(nivel);
    erro ??= await ResumoDiarioService.instance.gravarResumo(
      bd,
      fazenda,
      _nomeUsuario,
      dia,
      dados,
      // Alterar Resumo: grava por cima do resumo do dia
      alterar: _alterando,
      // "Registrar Resumo" num dia de folga: a Folga vira este Resumo
      substituirFolga: _folgaLiberada != null && _folgaLiberada == dia,
    );
    if (!mounted) return;
    setState(() => _gravandoResumo = false);
    if (erro != null) {
      await AppAlert.erro(context, erro);
      return;
    }
    // texto montado antes de sair (a saída limpa a tela)
    final texto = textoResumoDiario(
      dados: dados,
      data: _formatar(dia),
      fazenda: _nomeFazenda,
      responsavel: _nomeUsuario,
      rotulosCurral: {for (final c in _atividadesCurralDia) c.$1: c.$2},
      alterado: _alterando,
    );
    final enviar = await _perguntarEnviarWhatsApp(
      'Resumo Diário do dia ${_formatar(dia)} '
      '${_alterando ? 'alterado' : 'gravado'} com sucesso!',
    );
    if (!mounted) return;
    if (enviar) await _compartilharResumo(texto);
    if (!mounted) return;
    _sairDoResumo();
  }

  /// Gravou: avisa e pergunta se manda o resumo pelo WhatsApp.
  Future<bool> _perguntarEnviarWhatsApp(String mensagem) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final r = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: const Row(
          children: [
            Icon(Icons.check_circle_outline, color: Colors.green),
            SizedBox(width: 8),
            Text('Sucesso', style: TextStyle(fontWeight: FontWeight.bold)),
          ],
        ),
        content: Text('$mensagem\n\nEnviar o resumo pelo WhatsApp?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text(
              'Agora não',
              style: TextStyle(color: Colors.black54),
            ),
          ),
          TextButton.icon(
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.share, color: Color(0xFF25D366)),
            label: const Text(
              'Enviar',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: Color(0xFF007AFF),
              ),
            ),
          ),
        ],
      ),
    );
    return r ?? false;
  }

  /// Abre o "Compartilhar" do celular (Android e iPhone) com o texto pronto:
  /// o usuário escolhe o WhatsApp e o contato ou grupo.
  Future<void> _compartilharResumo(String texto) async {
    // iPad: o Compartilhar abre como balão preso a um ponto da tela
    final caixa = context.findRenderObject() as RenderBox?;
    final origem = caixa == null || !caixa.hasSize
        ? null
        : caixa.localToGlobal(Offset.zero) & caixa.size;
    try {
      await SharePlus.instance.share(
        ShareParams(
          text: texto,
          subject: 'Resumo Diário da Fazenda',
          sharePositionOrigin: origem,
        ),
      );
    } catch (_) {
      if (!mounted) return;
      await AppAlert.erro(
        context,
        'Não foi possível abrir o Compartilhar. O resumo já está gravado.',
      );
    }
  }

  /// Dados das 9 seções para a gravação (ver rest/resumo-diario/gravar.php).
  /// Seleções simples em S/N ou letra; listas e seleções múltiplas como
  /// listas (o servidor guarda em JSON).
  Map<String, dynamic> _dadosDoResumo() {
    final a = _atividadesDia;
    final nomePasto = {for (final p in _pastosFazenda) p.key: p.value};
    List<Map<String, dynamic>> pastos(Set<int> ids) => [
      for (final id in ids) {'id': id, 'nome': nomePasto[id] ?? ''},
    ];
    String? hora(TimeOfDay? h) => h == null ? null : _formatarHora(h);
    String? sn(bool v) => v ? 'S' : null;
    return {
      // Seção 1 — o que o sistema mostrou (e o usuário confirmou)
      'chuva_mm': a?.chuvaMm,
      'mudou_pasto': a == null ? null : (a.mudouPasto ? 'S' : 'N'),
      'nutricao': a == null ? null : (a.nutricao ? 'S' : 'N'),
      'nascimentos': a?.nascimentos,
      'abortos': a?.abortos,
      'mortes': a?.mortes,
      'pesados': a?.pesados,
      // Seção 2
      'confirmou_nao_registradas': sn(_secao2Confirmada),
      // Seção 3
      'conferiu_gado': switch (_conferiuGado) {
        'todo' => 'T',
        'parte' => 'P',
        'nao' => 'N',
        _ => null,
      },
      'pastos_conferidos': pastos(_pastosConferidos),
      'animais_esperados': _esperados,
      'animais_encontrados': _encontrados,
      'pastos_diferenca': pastos(_pastosDiferenca),
      'vacas_prenhas': _vacasPrenhas,
      'conferiu_prenhas': switch (_conferiuPrenhas) {
        'sim' => 'S',
        'nao' => 'N',
        _ => null,
      },
      'obs_rebanho': _obsRebanhoController.text.trim(),
      // Seção 4
      'curral_atividades': [
        for (final c in _atividadesCurralDia)
          if (_curralMarcadas.contains(c.$1)) c.$1,
      ],
      'remedios': _remedio?['aplicacoes'] ?? const [],
      'curral_outras': _outrasAtividadesController.text.trim(),
      // Seções 5 a 8
      'nenhuma_mistura': sn(_nenhumaMistura),
      'misturas': _misturas,
      'nenhum_servico': sn(_nenhumServico),
      'servicos': _servicos,
      'nenhuma_solicitacao': sn(_nenhumaSolicitacao),
      'pedidos': _pedidos,
      'nenhuma_chegada_saida': sn(_nenhumaChegadaSaida),
      'chegadas_saidas': _movimentos,
      // Seção 9
      'trator_inicio': hora(_tratorInicio),
      'trator_termino': hora(_tratorTermino),
      'trator_motivos': [
        for (final m in _motivosTrator)
          if (_motivosMarcados.contains(m)) m,
      ],
      'trator_outros_motivos': _outrosMotivosController.text.trim(),
      'bomba_inicio': hora(_bombaInicio),
      'bomba_termino': hora(_bombaTermino),
      'equipe': [
        for (final f in _equipe ?? const <({int id, String nome})>[])
          {'id': f.id, 'nome': f.nome, 'presenca': _presencaMarcada[f.id]},
      ],
      'obs_gerais': _obsGeraisController.text.trim(),
    };
  }

  /// Depois de gravar: tudo volta ao começo (o próximo resumo começa do
  /// zero, na tela inicial, com a data de hoje).
  void _limparResumo() {
    _secao = 0;
    _data = _hoje();
    _folgaLiberada = null;
    _alterando = false;
    _resumoSalvo = null;
    _aplicarResumoSalvo = false;
    _limparSecoes();
  }

  /// Todas as seções em branco (a data e a fazenda continuam).
  void _limparSecoes() {
    _atividadesDia = null;
    _chaveAtividades = null;
    _atividadesMarcadas.clear();
    _secao2Confirmada = false;
    _conferiuGado = null;
    _pastosConferidos.clear();
    _encontradosController.clear();
    _pastosDiferenca.clear();
    _conferiuPrenhas = null;
    _obsRebanhoController.clear();
    _obsLiberada = false;
    _curralMarcadas.clear();
    _remedio = null;
    _outrasAtividadesController.clear();
    _nenhumaMistura = false;
    _misturas = [];
    _nenhumServico = false;
    _servicos = [];
    _chavePendentes = null;
    _pendentes = [];
    _pendentesDe = null;
    _pendentesTrazidos = 0;
    _nenhumaSolicitacao = false;
    _pedidos = [];
    _nenhumaChegadaSaida = false;
    _movimentos = [];
    _tratorInicio = null;
    _tratorTermino = null;
    _motivosMarcados.clear();
    _motivosAberto = false;
    _outrosMotivosController.clear();
    _bombaInicio = null;
    _bombaTermino = null;
    _equipe = null;
    _presencaMarcada.clear();
    _obsGeraisController.clear();
  }

  /// Link de uma atividade da Seção 2: Choveu abre o programa da Chuva (com
  /// a fazenda e a data do resumo); as outras, o Mapa de Gado (Tabuleiro)
  /// com a fazenda do resumo. Ao voltar, relê as atividades e fica na
  /// Seção 2 com o texto refeito.
  Future<void> _abrirPrograma(String chave) async {
    FocusManager.instance.primaryFocus?.unfocus();
    // Mapa de Gado aberto pelo Resumo: o que for gravado lá (pastos,
    // nutrição, nascimento, aborto/natimorto, morte) fica com a data do
    // registro no dia do resumo (hoje ou ontem). Ao voltar, limpa: aberto
    // de qualquer outro lugar, grava como sempre.
    final d = _data;
    final sync = MapaGadoSyncService.instance;
    if (chave != 'choveu') {
      sync.dataResumo =
          '${d.year}-${d.month.toString().padLeft(2, '0')}-'
          '${d.day.toString().padLeft(2, '0')}';
    }
    try {
      await _abrirProgramaNaTela(chave);
    } finally {
      sync.dataResumo = null;
    }
    if (mounted) await _abrirSecao1(naSecao2: true);
  }

  Future<void> _abrirProgramaNaTela(String chave) async {
    await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (ctx) => chave == 'choveu'
            ? ChuvaScreen(
                onBack: () => Navigator.pop(ctx, false),
                fazendaInicial: _fazenda,
                dataInicial: _data,
                aoRegistrar: () => Navigator.pop(ctx, true),
              )
            : MapaScreen(
                onBack: () => Navigator.pop(ctx, false),
                fazendaInicial: _fazenda,
              ),
      ),
    );
  }

  /// Sim do "Você Confirma todas as afirmativas acima?": com alguma
  /// atividade da Seção 1 sem marcar (ex.: uma nova, registrada pelos
  /// links), volta para a Seção 1 (o Próximo dela fica desativado até
  /// marcar); com a Seção 1 toda marcada, ativa o Próximo da Seção 2.
  void _confirmarSecao2() {
    setState(() {
      if (_secao1Completa) {
        _secao2Confirmada = true;
      } else {
        _secao = 1;
      }
    });
  }

  /// Card simples no padrão da Seção 1 (só texto e ícone): azul bem claro,
  /// sem borda, do tamanho do conteúdo; marcado, azul mais escuro com o
  /// check verde. Usado nas atividades do curral da Seção 4.
  Widget _cardSecao1(
    String texto,
    IconData icone,
    bool marcada,
    ValueChanged<bool> aoMarcar,
  ) => Container(
    alignment: Alignment.centerLeft,
    child: _linhaMarcar(
      texto,
      icone,
      marcada,
      aoMarcar,
      // vazio: o texto sem negrito, como os cards da Seção 1
      valor: '',
      semCaixa: true,
      fundo: const Color(0xFFF9FCFF),
      fundoMarcado: const Color(0xFFCFE5FA),
      ajustado: true,
      semBorda: true,
      recuo: 6,
      acao: SizedBox(
        width: 28,
        child: marcada
            ? Icon(Icons.check, color: Colors.green[600], size: 28)
            : null,
      ),
    ),
  );

  /// Card de uma atividade da Seção 1: ícone, texto (o valor em negrito, com
  /// texto antes e/ou depois) e, marcado, o check verde à direita.
  Widget _atividade(
    String chave,
    String texto,
    String valor,
    String depois,
    IconData? icone,
    String? imagem,
  ) {
    final marcada = _atividadesMarcadas.contains(chave);
    // Nutrição e troca de pasto: seta à direita que abre/fecha a lista (o
    // que foi distribuído; os pastos com troca)
    final comLista =
        (chave == 'nutricao' && _nutricoesDia.isNotEmpty) ||
        (chave == 'mudei_pasto' && _pastosAlteradosDia.isNotEmpty);
    final aberta = _listasAbertas.contains(chave);
    // card do tamanho da informação (cada um de um tamanho, chamando a
    // atenção para o dado), encostado à esquerda
    return Container(
      alignment: Alignment.centerLeft,
      child: _linhaMarcar(
        texto,
        icone,
        marcada,
        (v) => _marcarAtividade(chave, v),
        imagem: imagem,
        // vazio: só o texto, sem negrito (ex.: Trocamos animais de pasto)
        valor: valor,
        depois: depois,
        semCaixa: true,
        // azul bem claro; o marcado, um azul mais escuro
        fundo: const Color(0xFFF9FCFF),
        fundoMarcado: const Color(0xFFCFE5FA),
        ajustado: true,
        semBorda: true,
        // menos espaço entre a borda do card e o ícone
        recuo: 6,
        // lista aberta pela seta, dentro do próprio card
        abaixo: comLista && aberta
            ? (chave == 'nutricao' ? _listaNutricao() : _listaPastosAlterados())
            : null,
        // o espaço do check fica sempre reservado: o card não muda de
        // tamanho ao marcar
        acao: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (comLista)
              InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () => setState(
                  () => aberta
                      ? _listasAbertas.remove(chave)
                      : _listasAbertas.add(chave),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Icon(
                    aberta
                        ? Icons.keyboard_arrow_up
                        : Icons.keyboard_arrow_down,
                    color: const Color(0xFF228cb9),
                    size: 26,
                  ),
                ),
              ),
            SizedBox(
              width: 28,
              child: marcada
                  ? Icon(Icons.check, color: Colors.green[600], size: 28)
                  : null,
            ),
          ],
        ),
      ),
    );
  }

  /// Card com conteúdo embaixo da linha (a lista aberta pela seta): a linha
  /// continua com a altura mínima de sempre e a lista vem logo abaixo, dentro
  /// do mesmo card.
  static Widget _comAbaixo(Widget? abaixo, Widget linha) => abaixo == null
      ? linha
      : Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 54),
              child: linha,
            ),
            abaixo,
          ],
        );

  /// Lista do card "Trocamos animais de pasto" (aberta pela seta): só os
  /// nomes dos pastos com troca de animais no dia. Dentro do card, alinhada ao
  /// texto (depois do ícone).
  Widget _listaPastosAlterados() => Padding(
    padding: const EdgeInsets.fromLTRB(40, 0, 0, 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final p in _pastosAlteradosDia)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(p, style: _textoMedio(13, _corRotulo)),
          ),
      ],
    ),
  );

  /// Lista do card da Nutrição (aberta pela seta): pasto, produto e
  /// quantidade, sem cabeçalho; o pasto só na primeira linha dos seus
  /// produtos.
  Widget _listaNutricao() {
    final estilo = _textoMedio(13, _corRotulo);
    String? pastoAnterior;
    final linhas = <TableRow>[];
    for (final n in _nutricoesDia) {
      final novoPasto = n.pasto != pastoAnterior;
      pastoAnterior = n.pasto;
      linhas.add(
        TableRow(
          children: [
            Padding(
              padding: EdgeInsets.only(top: novoPasto ? 6 : 2, right: 12),
              child: Text(novoPasto ? n.pasto : '', style: estilo),
            ),
            Padding(
              padding: EdgeInsets.only(top: novoPasto ? 6 : 2, right: 12),
              child: Text(n.produto, style: estilo),
            ),
            Padding(
              padding: EdgeInsets.only(top: novoPasto ? 6 : 2),
              child: Text(
                n.quantidade,
                textAlign: TextAlign.right,
                style: estilo,
              ),
            ),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(40, 0, 0, 10),
      child: Table(
        defaultColumnWidth: const IntrinsicColumnWidth(),
        children: linhas,
      ),
    );
  }

  /// Card do tamanho do conteúdo ([ajustado], Seção 1): o texto fica
  /// sempre numa linha só — se não couber, a fonte encolhe um pouco em vez
  /// de quebrar (ex.: Distribuímos Nutrição nos Cochos).
  static Widget _umaLinha(bool ajustado, Widget texto) => ajustado
      ? FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: texto,
        )
      : texto;

  /// Linha com caixa de marcar, ícone azul e texto (Atividades do Dia,
  /// Sanidade Animal...): marcada fica com fundo azul claro e borda azul.
  Widget _linhaMarcar(
    String texto,
    IconData? icone,
    bool marcada,
    ValueChanged<bool> aoMarcar, {
    String? imagem,
    // botão: sem a caixa de marcar
    bool semCaixa = false,
    // travado: cinza e sem resposta ao toque
    bool habilitado = true,
    // com valor: o texto fica sem negrito e só o valor em negrito
    String? valor,
    // texto normal depois do valor (ex.: "3" + " Bezerros nasceram")
    String depois = '',
    // botão no fim da linha, separado do texto
    Widget? acao,
    // fundo do card desmarcado e do marcado
    Color fundo = Colors.white,
    Color fundoMarcado = const Color(0xFFE3F2FD),
    // card do tamanho do conteúdo (não ocupa a largura toda)
    bool ajustado = false,
    // sem a borda (antes e depois de marcar)
    bool semBorda = false,
    // espaço à esquerda do ícone quando não tem a caixa de marcar
    double recuo = 14,
    // conteúdo dentro do card, embaixo da linha (ex.: lista da Nutrição)
    Widget? abaixo,
  }) {
    const azulIcone = Color(0xFF228cb9);
    return Opacity(
      opacity: habilitado ? 1 : 0.4,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: habilitado ? () => aoMarcar(!marcada) : null,
        child: Container(
          // 54 no mínimo; cresce quando o texto ocupa mais linhas
          constraints: const BoxConstraints(minHeight: 54),
          padding: const EdgeInsets.only(left: 4, right: 12),
          decoration: BoxDecoration(
            color: marcada ? fundoMarcado : fundo,
            borderRadius: BorderRadius.circular(8),
            border: semBorda
                ? null
                : Border.all(
                    color: marcada ? _azulBotao : const Color(0xFFCFD8DC),
                  ),
          ),
          child: _comAbaixo(
            abaixo,
            Row(
              mainAxisSize: ajustado ? MainAxisSize.min : MainAxisSize.max,
              children: [
                if (semCaixa)
                  SizedBox(width: recuo)
                else
                  Checkbox(
                    value: marcada,
                    activeColor: _azulBotao,
                    // quadrado com a borda fina
                    side: const BorderSide(
                      width: 1.2,
                      color: Color(0xFF90A4AE),
                    ),
                    visualDensity: VisualDensity.compact,
                    onChanged: (v) => aoMarcar(v ?? false),
                  ),
                if (imagem != null)
                  Image.asset(
                    'assets/images/$imagem',
                    width: 24,
                    height: 24,
                    color: azulIcone,
                  )
                else
                  Icon(icone, size: 24, color: azulIcone),
                const SizedBox(width: 10),
                Flexible(
                  fit: ajustado ? FlexFit.loose : FlexFit.tight,
                  child: _umaLinha(
                    ajustado,
                    valor == null
                        ? Text(
                            texto,
                            // mesmo peso das opções da Seção 2
                            style: _textoGrosso(
                              _corRotulo,
                            ).copyWith(fontSize: 15),
                          )
                        : Text.rich(
                            TextSpan(
                              style: TextStyle(fontSize: 15, color: _corRotulo),
                              children: [
                                TextSpan(text: texto),
                                TextSpan(
                                  text: valor,
                                  // 14: o negrito (e os números) parecem maiores
                                  // que o texto de 15
                                  style: _textoGrosso(
                                    _corRotulo,
                                  ).copyWith(fontSize: 14),
                                ),
                                TextSpan(text: depois),
                              ],
                            ),
                          ),
                  ),
                ),
                // botão no fim da linha (ex.: Registrar da Seção 2)
                if (acao != null) ...[const SizedBox(width: 8), acao],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

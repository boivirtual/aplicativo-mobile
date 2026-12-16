import 'dart:convert';
import 'package:flutter/material.dart';
import '../utils/calendario_pt_br.dart';
import '../utils/estilo_app.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../repositories/chuva_repository.dart';
import '../services/chuva_sync_service.dart';
import '../utils/app_alert.dart';
import '../widgets/escolha_fazenda_widget.dart';
import 'chuvas_registradas_modal.dart';
import '../widgets/grafico_chuva_widget.dart';
import '../widgets/indicador_conectividade_widget.dart';
import '../widgets/tarja_fazenda_widget.dart';

const _mesesAbrev = [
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
const _mesesCompletos = [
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

/// Tela de Chuva — cadastro de precipitação diária e os mesmos dois
/// gráficos da home do sistema web (mensal e histórico de 5 anos), dentro
/// dos padrões visuais do aplicativo.
///
/// Offline-first: o lançamento grava no cache local na hora (nunca espera
/// rede) e sincroniza sozinho — na abertura do app (ver
/// AtualizandoDadosScreen/ChuvaSyncService.sincronizarInicial, mesmo ponto
/// onde o cadastro de animais é atualizado), toda vez que esta tela é
/// aberta, e no "puxar pra atualizar". Sem isso, uma sincronização inicial
/// que falhou (ex: sem internet naquele instante, ou servidor fora do ar)
/// só seria tentada de novo ao reabrir o app inteiro — aqui não precisa.
/// Os gráficos sempre leem do cache local, então continuam funcionando sem
/// internet depois da primeira sincronização.
///
/// Aberta pelo Resumo Diário ("Registrar" da Chuva): [fazendaInicial] e
/// [dataInicial] já vêm escolhidas e, depois do "Volume registrado com
/// sucesso", [aoRegistrar] fecha a tela e volta para o Resumo. Pelo rodapé
/// ou pela Home, os três ficam vazios e a tela funciona como sempre.
class ChuvaScreen extends StatefulWidget {
  final VoidCallback onBack;
  final String? fazendaInicial;
  final DateTime? dataInicial;
  final VoidCallback? aoRegistrar;
  const ChuvaScreen({
    super.key,
    required this.onBack,
    this.fazendaInicial,
    this.dataInicial,
    this.aoRegistrar,
  });

  @override
  State<ChuvaScreen> createState() => _ChuvaScreenState();
}

class _ChuvaScreenState extends State<ChuvaScreen> {
  String? fazendaSelecionada;
  List<dynamic> fazendasCarregadas = [];
  bool carregando = true;

  String? _bd;
  String? _usuario;

  DateTime _dataSelecionada = DateTime.now();
  final _volumeController = TextEditingController();
  final _volumeFocus = FocusNode();
  bool _salvando = false;

  /// Corrigindo um dia escolhido nas "Chuvas Registradas": o Gravar vira
  /// "Alterar" (sem o aviso de sobrescrever: o usuário já escolheu alterar),
  /// com o Cancelar do lado, e a data fica travada.
  bool _alterando = false;

  /// Cancelar da correção: a tela volta como no início (hoje, sem volume).
  /// Com [voltarAoModal], as "Chuvas Registradas" abrem de novo no mês do
  /// dia que estava sendo corrigido.
  void _cancelarAlteracao({bool voltarAoModal = false}) {
    final mes = _dataSelecionada;
    FocusManager.instance.primaryFocus?.unfocus();
    _volumeController.clear();
    setState(() {
      _alterando = false;
      _dataSelecionada = DateTime.now();
    });
    if (voltarAoModal) _abrirChuvasRegistradas(mes: mes);
  }

  int _anoGrafico = DateTime.now().year;
  List<Map<String, num>>? _mensal;
  List<Map<String, num>>? _anual;
  bool _carregandoGrafico = false;

  @override
  void initState() {
    super.initState();
    _carregarContexto();
  }

  @override
  void dispose() {
    _volumeController.dispose();
    _volumeFocus.dispose();
    super.dispose();
  }

  Future<void> _carregarContexto() async {
    final prefs = await SharedPreferences.getInstance();
    final fazendasJson = prefs.getString('userFazendas');
    setState(() {
      _bd = prefs.getString('userCNPJ');
      _usuario = prefs.getString('userName');
      if (fazendasJson != null) {
        fazendasCarregadas = json.decode(fazendasJson);
        if (fazendasCarregadas.length == 1) {
          fazendaSelecionada = fazendasCarregadas[0]['id'].toString();
        }
        // vinda do Resumo Diário: a fazenda do resumo já escolhida
        final inicial = int.tryParse(widget.fazendaInicial ?? '');
        if (inicial != null) {
          for (final f in fazendasCarregadas) {
            if (int.tryParse((f as Map)['id'].toString()) == inicial) {
              fazendaSelecionada = f['id'].toString();
            }
          }
        }
      }
      if (widget.dataInicial != null) _dataSelecionada = widget.dataInicial!;
      carregando = false;
    });
    await _sincronizarEAtualizar();
  }

  void _selecionarFazenda(String? id) {
    // trocou de fazenda no meio de uma correção: ela é desfeita
    if (_alterando) _cancelarAlteracao();
    setState(() {
      fazendaSelecionada = id;
      _mensal = null;
      _anual = null;
    });
    _recarregarGraficos();
  }

  String get _nomeFazendaSelecionada {
    final f = fazendasCarregadas.firstWhere(
      (f) => (f as Map)['id'].toString() == fazendaSelecionada,
      orElse: () => {'nome': ''},
    );
    return (f as Map)['nome'].toString().toUpperCase();
  }

  /// Modal para escolher outra fazenda; ao escolher, recarrega os gráficos.
  Future<void> _escolherOutraFazenda() async {
    final escolhida = await escolherFazendaModal(
      context,
      fazendas: fazendasCarregadas,
      fazendaSelecionada: fazendaSelecionada,
    );
    if (escolhida != null && escolhida != fazendaSelecionada) {
      _selecionarFazenda(escolhida);
    }
  }

  /// Ícone girando + "Aguarde" (mesmo visual do Mapa de Gado).
  Widget _buildAguarde() {
    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircularProgressIndicator(color: Color(0xFF18385F), strokeWidth: 5),
          SizedBox(height: 25),
          Text(
            'Aguarde',
            style: TextStyle(
              color: Color(0xFF18385F),
              fontSize: 16,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  /// Tenta subir pendências + baixar o cache mais recente do servidor
  /// (melhor esforço — offline ou falha não impedem a leitura do que já
  /// está local) e só então recarrega os gráficos. Chamado ao abrir a tela
  /// e no "puxar pra atualizar".
  Future<void> _sincronizarEAtualizar() async {
    if (_bd != null && _bd!.isNotEmpty && fazendasCarregadas.isNotEmpty) {
      final idsFazendas = fazendasCarregadas
          .map((f) => int.tryParse((f as Map)['id'].toString()) ?? 0)
          .where((id) => id > 0)
          .toList();
      if (idsFazendas.isNotEmpty) {
        await ChuvaSyncService.instance.sincronizarInicial(_bd, idsFazendas);
      }
    }
    await _recarregarGraficos();
  }

  Future<void> _recarregarGraficos() async {
    if (fazendaSelecionada == null || _bd == null) return;
    setState(() => _carregandoGrafico = true);
    final mensal = await ChuvaRepository.instance.graficoMensal(
      bd: _bd!,
      fazendaId: fazendaSelecionada!,
      ano: _anoGrafico,
    );
    final anual = await ChuvaRepository.instance.graficoAnual(
      bd: _bd!,
      fazendaId: fazendaSelecionada!,
      anoFinal: _anoGrafico,
    );
    if (!mounted) return;
    setState(() {
      _mensal = mensal;
      _anual = anual;
      _carregandoGrafico = false;
    });
  }

  void _trocarAno(int delta) {
    setState(() => _anoGrafico += delta);
    _recarregarGraficos();
  }

  Future<void> _escolherData() async {
    final escolhida = await showDatePicker(
      context: context,
      initialDate: _dataSelecionada,
      firstDate: DateTime(DateTime.now().year - 10),
      lastDate: DateTime.now(),
      helpText: 'Data da chuva',
      builder: calendarioPtBr,
      cancelText: 'Cancelar',
      confirmText: 'OK',
    );
    if (escolhida != null) {
      setState(() => _dataSelecionada = escolhida);
    }
  }

  String _formatarDataExibicao(DateTime d) {
    final dia = d.day.toString().padLeft(2, '0');
    final mes = d.month.toString().padLeft(2, '0');
    return '$dia/$mes/${d.year}';
  }

  double? _lerVolumeDigitado() {
    final texto = _volumeController.text.trim().replaceAll(',', '.');
    if (texto.isEmpty) return null;
    return double.tryParse(texto);
  }

  Future<void> _gravar() async {
    if (fazendaSelecionada == null) {
      AppAlert.erro(context, 'Selecione uma fazenda.');
      return;
    }
    final volume = _lerVolumeDigitado();
    if (volume == null || volume < 0) {
      AppAlert.erro(context, 'Informe um volume válido (mm).');
      return;
    }

    final existente = await ChuvaRepository.instance.buscarVolumeExistente(
      bd: _bd ?? '',
      fazendaId: fazendaSelecionada!,
      data: _dataSelecionada,
    );

    // corrigindo (Alterar): já escolheu trocar o volume desse dia
    if (existente != null && !_alterando) {
      if (!mounted) return;
      final sobrescrever = await _confirmarSobrescrita(
        mensagem:
            'Já existe volume cadastrado para essa data (${existente.toStringAsFixed(0)} mm). '
            'Deseja sobrescrever para ${volume.toStringAsFixed(0)} mm?',
      );
      if (sobrescrever != true) {
        // Cancelou: limpa o volume digitado e devolve o foco pro campo,
        // pronto pra um novo lançamento.
        _volumeController.clear();
        _volumeFocus.requestFocus();
        return;
      }
    }

    await _confirmarGravacao(volume);
  }

  /// Mesmo visual do AppAlert.confirmacao, mas devolve explicitamente se o
  /// usuário confirmou ou cancelou — o app_alert.dart genérico só chama um
  /// callback de confirmação e não avisa o cancelamento, e esse fluxo
  /// precisa saber quando foi cancelado pra limpar o campo.
  Future<bool?> _confirmarSobrescrita({required String mensagem}) {
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: const Text(
          'Confirmação',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        content: Text(mensagem),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text(
              'Confirmar',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: Color(0xFF007AFF),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmarGravacao(double volume) async {
    setState(() => _salvando = true);
    try {
      await ChuvaRepository.instance.gravar(
        bd: _bd ?? '',
        fazendaId: fazendaSelecionada!,
        data: _dataSelecionada,
        volume: volume,
        usuario: _usuario,
      );
      if (!mounted) return;
      _volumeController.clear();
      // Volta pro dia de hoje — sem isso, o próximo lançamento (o mais
      // comum é registrar o dia atual, seguido) ficava preso na última
      // data escolhida.
      final alterou = _alterando;
      final diaAlterado = _dataSelecionada;
      setState(() {
        _dataSelecionada = DateTime.now();
        _alterando = false;
      });
      await _recarregarGraficos();
      if (!mounted) return;
      await AppAlert.sucesso(
        context,
        alterou
            ? 'Volume alterado com sucesso.'
            : 'Volume registrado com sucesso.',
      );
      // alteração: volta para as "Chuvas Registradas", no mês do dia alterado
      if (alterou) {
        if (mounted) setState(() => _salvando = false);
        if (mounted) await _abrirChuvasRegistradas(mes: diaAlterado);
        return;
      }
      // vinda do Resumo Diário: volta para ele
      if (mounted) widget.aoRegistrar?.call();
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: const Text(
          'Chuva',
          style: TextStyle(fontSize: 18, color: Colors.white),
        ),
        backgroundColor: const Color(0xFF18385F),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.white),
          onPressed: widget.onBack,
        ),
        actions: const [IndicadorConectividadeWidget(), SizedBox(width: 8)],
      ),
      body: carregando
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                // Antes de escolher: "Olá ...! Selecione uma Fazenda!" e as
                // fazendas em botões (igual ao Resumo Diário). Depois: tarja
                // azul com a fazenda e o ícone de edição para trocar.
                if (fazendaSelecionada != null)
                  TarjaFazendaWidget(
                    nomeFazenda: _nomeFazendaSelecionada,
                    temOutras: fazendasCarregadas.length > 1,
                    onTrocar: _escolherOutraFazenda,
                  ),
                Expanded(
                  child: fazendaSelecionada == null
                      ? EscolhaFazendaWidget(
                          fazendas: fazendasCarregadas,
                          nomeUsuario: _usuario,
                          onEscolher: _selecionarFazenda,
                        )
                      : RefreshIndicator(
                          onRefresh: _sincronizarEAtualizar,
                          child: ListView(
                            padding: const EdgeInsets.fromLTRB(10, 4, 10, 10),
                            children: [
                              _buildCardRegistro(),
                              if (_carregandoGrafico && _mensal == null)
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 30,
                                  ),
                                  child: _buildAguarde(),
                                )
                              else
                                ..._buildGraficos(),
                              const SizedBox(height: 20),
                            ],
                          ),
                        ),
                ),
              ],
            ),
    );
  }

  Widget _buildSeletorAno() {
    return SizedBox(
      height: 24,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          IconButton(
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 26, minHeight: 24),
            iconSize: 20,
            icon: const Icon(Icons.chevron_left, color: Color(0xFF18385F)),
            onPressed: () => _trocarAno(-1),
          ),
          Text(
            '$_anoGrafico',
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: Color(0xFF18385F),
            ),
          ),
          IconButton(
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 26, minHeight: 24),
            iconSize: 20,
            icon: const Icon(Icons.chevron_right, color: Color(0xFF18385F)),
            onPressed: _anoGrafico >= DateTime.now().year
                ? null
                : () => _trocarAno(1),
          ),
        ],
      ),
    );
  }

  static const _decoracaoInputBranco = BoxDecoration(
    color: Colors.white,
    borderRadius: BorderRadius.all(Radius.circular(8)),
  );

  Widget _buildCardRegistro() {
    // Mesmo padrão visual do cartão de digitação da Pesagem
    // (formulario_pesagem_topo_widget.dart): card cinza claro por trás,
    // inputs brancos sem borda com cantos arredondados por cima.
    return Container(
      width: double.infinity,
      // Horizontal mais justo (10, igual em espírito ao resumo/gráfico
      // abaixo, que usam 8/12) — com 16 os inputs ficavam visivelmente mais
      // "encolhidos" nas laterais do que os cards logo abaixo.
      padding: const EdgeInsets.fromLTRB(8, 12, 8, 12),
      decoration: BoxDecoration(
        color: Colors.grey[100],
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Registrar Precipitação',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w900,
              color: Color(0xFF18385F),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Mesma altura/largura/estilo dos campos "Nº do Animal" e
              // "Peso (Kg)" da Pesagem (formulario_pesagem_topo_widget.dart):
              // 80 de altura, metade/metade, valor grande e centralizado.
              Expanded(
                flex: 1,
                child: GestureDetector(
                  // aberta pelo Resumo Diário: a data é a do resumo, sem
                  // trocar (a chuva é sempre do dia em que choveu)
                  onTap: widget.aoRegistrar != null || _alterando
                      ? null
                      : _escolherData,
                  child: Container(
                    height: 80,
                    decoration: _decoracaoInputBranco,
                    child: InputDecorator(
                      decoration: const InputDecoration(
                        labelText: 'Data',
                        labelStyle: TextStyle(fontSize: 14, color: Colors.grey),
                        border: InputBorder.none,
                        contentPadding: EdgeInsets.symmetric(
                          vertical: 15,
                          horizontal: 6,
                        ),
                        suffixIconConstraints: BoxConstraints(
                          minWidth: 24,
                          minHeight: 24,
                        ),
                        suffixIcon: Icon(
                          Icons.calendar_today,
                          size: 14,
                          color: Colors.grey,
                        ),
                      ),
                      child: Text(
                        _formatarDataExibicao(_dataSelecionada),
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.visible,
                        softWrap: false,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 1,
                // corrigindo: borda vermelha por cima do campo (sempre a mesma
                // moldura, só muda a cor — senão o campo é recriado e o cursor
                // some)
                child: DecoratedBox(
                  position: DecorationPosition.foreground,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: _alterando ? Colors.red : Colors.transparent,
                      width: 2,
                    ),
                  ),
                  child: MolduraFoco(
                    child: Container(
                      height: 80,
                      decoration: _decoracaoInputBranco,
                      child: TextField(
                        controller: _volumeController,
                        focusNode: _volumeFocus,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                        ],
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Volume (mm)',
                          labelStyle: TextStyle(
                            fontSize: 14,
                            color: Colors.grey,
                          ),
                          border: InputBorder.none,
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 15,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          // corrigindo um dia (vindo das Chuvas Registradas): Alterar e,
          // do lado, Cancelar (desfaz e volta às Chuvas Registradas)
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 54,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF4CAF50),
                      disabledBackgroundColor: const Color(0xFF4CAF50),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: _salvando ? null : _gravar,
                    child: _salvando
                        ? const SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.5,
                              color: Colors.white,
                            ),
                          )
                        : Text(
                            _alterando ? 'Alterar' : 'Gravar',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                  ),
                ),
              ),
              if (_alterando) ...[
                const SizedBox(width: 10),
                Expanded(
                  child: SizedBox(
                    height: 54,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFE9ECEF),
                        foregroundColor: const Color(0xFF333333),
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      onPressed: _salvando
                          ? null
                          : () => _cancelarAlteracao(voltarAoModal: true),
                      child: const Text(
                        'Cancelar',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          _buildLinhaResumo(),
          // dias e volumes registrados, mês a mês (do aparelho, offline)
          Center(
            child: TextButton.icon(
              onPressed: () => _abrirChuvasRegistradas(),
              icon: const Icon(
                Icons.calendar_month,
                size: 18,
                color: EstiloApp.azulPrimario,
              ),
              label: const Text(
                'Ver chuvas registradas',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: EstiloApp.azulPrimario,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Modal "Chuvas Registradas": abre no mês da data da tela. Tocar num dia
  /// traz a data e o volume para cá, para corrigir no Gravar de sempre
  /// (grava no aparelho e sobe quando tiver internet; o aviso "Já existe
  /// volume cadastrado..." confirma a troca). Vindo do Resumo Diário a data
  /// é fixa: o modal só mostra.
  Future<void> _abrirChuvasRegistradas({DateTime? mes}) async {
    final fazenda = fazendaSelecionada;
    if (fazenda == null || _bd == null) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final escolhido = await showDialog<({DateTime data, double volume})>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ChuvasRegistradasModal(
        bd: _bd!,
        fazendaId: fazenda,
        nomeFazenda: _nomeFazendaSelecionada,
        mesInicial: mes ?? _dataSelecionada,
        podeCorrigir: widget.aoRegistrar == null,
      ),
    );
    if (escolhido == null || !mounted) return;
    final v = escolhido.volume;
    setState(() {
      _dataSelecionada = escolhido.data;
      _alterando = true;
      _volumeController.text = v == v.roundToDouble()
          ? v.toStringAsFixed(0)
          : v.toStringAsFixed(1).replaceAll('.', ',');
    });
    // sem abrir o teclado nem selecionar o valor (ficava com o fundo
    // cinza): a borda vermelha mostra o campo; tocou nele, digita
  }

  /// Resumo do mês/ano — parte do mesmo card cinza de "Registrar
  /// Precipitação" (rodapé do card, separado por um traço), porque os
  /// números pertencem a esse contexto.
  Widget _buildLinhaResumo() {
    final mesAtual = DateTime.now().month;
    final dadosMes = _mensal?.firstWhere(
      (e) => e['mes'] == mesAtual,
      orElse: () => const {'mes': 0, 'mm': 0, 'dias': 0},
    );
    final mmMes = dadosMes?['mm'] ?? 0;
    final diasMes = dadosMes?['dias'] ?? 0;
    final mmAno =
        _mensal?.fold<num>(0, (soma, e) => soma + (e['mm'] ?? 0)) ?? 0;

    Widget item(String rotulo, String valor, {bool destaque = false}) {
      return Expanded(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              valor,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.bold,
                color: destaque ? Colors.blue[300] : const Color(0xFF18385F),
              ),
            ),
            if (rotulo.isNotEmpty) ...[
              const SizedBox(height: 1),
              Text(
                rotulo,
                style: const TextStyle(fontSize: 9, color: Colors.grey),
              ),
            ],
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Row(
        children: [
          // Sem rótulo — o próprio nome do mês já diz o que é.
          item('', _mesesCompletos[mesAtual - 1]),
          item('Dias Chuva', diasMes.toString()),
          item('mm Mês', mmMes.toStringAsFixed(0)),
          item('mm Ano', mmAno.toStringAsFixed(0), destaque: true),
        ],
      ),
    );
  }

  /// Seletor de ano + os dois gráficos, direto sobre o fundo branco da
  /// tela (cada gráfico já é uma caixa branca com sombra própria — não
  /// precisa de card cinza em volta).
  List<Widget> _buildGraficos() {
    return [
      const SizedBox(height: 10),
      _buildSeletorAno(),
      const SizedBox(height: 4),
      if (_mensal != null)
        GraficoChuvaWidget(
          titulo: 'Precipitação x Dias Chuvosos ($_anoGrafico)',
          rotulos: _mesesAbrev,
          mm: _mensal!.map((e) => e['mm']!.toDouble()).toList(),
          dias: _mensal!.map((e) => e['dias']!.toDouble()).toList(),
        ),
      const SizedBox(height: 12),
      if (_anual != null)
        GraficoChuvaWidget(
          titulo: 'Histórico últimos 5 anos',
          rotulos: _anual!.map((e) => e['ano'].toString()).toList(),
          mm: _anual!.map((e) => e['mm']!.toDouble()).toList(),
          dias: _anual!.map((e) => e['dias']!.toDouble()).toList(),
        ),
    ];
  }
}

/// Texto do Resumo Diário para mandar pelo WhatsApp (ou outro app), montado
/// com os mesmos dados que vão para o servidor (_dadosDoResumo da tela do
/// Resumo). Seção sem nada sai com uma linha só.
library;

String textoResumoDiario({
  required Map<String, dynamic> dados,
  required String data,
  required String fazenda,
  required String responsavel,
  required Map<String, String> rotulosCurral,
  bool alterado = false,
}) {
  final t = StringBuffer();
  // conteúdo das seções recuado embaixo do título (linha vazia fica vazia)
  void linha([String s = '']) =>
      t.writeln(s.isEmpty ? '' : s.split('\n').map((l) => '    $l').join('\n'));
  // títulos e cabeçalho: sem recuo
  void titulo(String s) => t.writeln(s);
  String txt(Object? v) => (v ?? '').toString().trim();
  List<dynamic> lista(Object? v) => v is List ? v : const [];
  int? inteiro(Object? v) => v is num ? v.toInt() : int.tryParse(txt(v));
  String nomes(Object? pastos) => lista(pastos)
      .map((p) => p is Map ? txt(p['nome']) : txt(p))
      .where((n) => n.isNotEmpty)
      .join(', ');
  String juntar(Iterable<String> partes) =>
      partes.where((p) => p.trim().isNotEmpty).join(' – ');
  // só o primeiro nome do funcionário
  String primeiroNome(String nome) => nome.split(RegExp(r'\s+')).first;

  titulo('🌱 *RESUMO DIÁRIO DA FAZENDA${alterado ? ' (ALTERADO)' : ''}*');
  titulo('============================');

  // Identificação
  linha();
  titulo('🪪 *IDENTIFICAÇÃO*');
  linha('Data: $data');
  linha(fazenda);
  linha(responsavel);

  // Seção 1 — atividades registradas no Boi Virtual
  linha();
  titulo('📋 *ATIVIDADES REGISTRADAS*');
  final chuva = dados['chuva_mm'];
  final registradas = <String>[
    if (chuva is num && chuva > 0)
      'Chuva: ${chuva == chuva.roundToDouble() ? chuva.toInt() : chuva.toString().replaceAll('.', ',')} mm',
    if (dados['mudou_pasto'] == 'S') 'Mudança de pasto',
    if (dados['nutricao'] == 'S') 'Nutrição',
    if ((inteiro(dados['nascimentos']) ?? 0) > 0)
      'Nascimentos: ${dados['nascimentos']}',
    if ((inteiro(dados['abortos']) ?? 0) > 0)
      'Aborto / Natimorto: ${dados['abortos']}',
    if ((inteiro(dados['mortes']) ?? 0) > 0) 'Mortes: ${dados['mortes']}',
    if ((inteiro(dados['pesados']) ?? 0) > 0)
      'Animais pesados: ${dados['pesados']}',
  ];
  linha(
    registradas.isEmpty
        ? 'Nenhuma atividade registrada hoje.'
        : registradas.map((r) => '• $r').join('\n'),
  );

  // Seção 3 — conferência do rebanho
  linha();
  titulo('🐄 *CONFERÊNCIA DO REBANHO*');
  switch (dados['conferiu_gado']) {
    case 'T':
      linha('• Todo o Gado');
    case 'P':
      final p = nomes(dados['pastos_conferidos']);
      linha('• Parte do Gado${p.isEmpty ? '' : ' ($p)'}');
    case 'N':
      linha('• Não conferiu o gado');
  }
  if (dados['conferiu_gado'] == 'T' || dados['conferiu_gado'] == 'P') {
    if (dados['animais_esperados'] != null) {
      linha('    Total Esperado: ${dados['animais_esperados']}');
    }
    if (dados['animais_encontrados'] != null) {
      linha('    Total Encontrado: ${dados['animais_encontrados']}');
    }
    final dif = nomes(dados['pastos_diferenca']);
    if (dif.isNotEmpty) linha('    Diferença em: $dif');
  }
  switch (dados['conferiu_prenhas']) {
    case 'S':
      linha('• Conferiu Vacas Prenhas');
    case 'N':
      linha('• Não conferiu Vacas Prenhas');
  }
  final obsRebanho = txt(dados['obs_rebanho']);
  if (obsRebanho.isNotEmpty) linha('• Obs: $obsRebanho');

  // Seção 4 — curral e remédios
  linha();
  titulo('🐂 *ATIVIDADES NO CURRAL*');
  // em tópicos: Lotes; Remédio(s) com as aplicações embaixo; "Fizemos" com
  // Tatuagem/Marcação, Desmama e Descorna (na ordem das opções); e as
  // outras atividades digitadas
  final marcadas = lista(dados['curral_atividades']).map(txt).toSet();
  final remedios = lista(dados['remedios']);
  final outras = txt(dados['curral_outras']);
  final fizemos = [
    for (final c in const ['marcacao', 'desmama', 'descorna'])
      if (marcadas.contains(c)) rotulosCurral[c] ?? c,
  ];
  if (!marcadas.contains('lotes') &&
      !marcadas.contains('remedio') &&
      remedios.isEmpty &&
      fizemos.isEmpty &&
      outras.isEmpty) {
    linha('Nenhuma atividade no curral hoje.');
  } else {
    if (marcadas.contains('lotes')) {
      linha('• ${rotulosCurral['lotes'] ?? 'Separamos os Lotes'}');
    }
    if (marcadas.contains('remedio') || remedios.isNotEmpty) {
      linha('• ${rotulosCurral['remedio'] ?? 'Aplicamos Remédio(s)'}');
    }
    for (final r in remedios.whereType<Map>()) {
      final qtde = inteiro(r['qtde']);
      final brinco = txt(r['brinco']);
      final animais = juntar([
        txt(r['categoria']),
        if (qtde != null) '($qtde${brinco.isEmpty ? '' : ' – brinco $brinco'})',
      ]).replaceAll(' – (', ' (');
      final dose = juntar([
        txt(r['dose']),
        txt(r['unidade']),
      ]).replaceAll(' – ', ' ');
      // "Outro" com o texto digitado: entra o sintoma escrito
      final outro = txt(r['sintoma_outro']);
      final sintomas = lista(r['sintomas'])
          .map(txt)
          .map((s) => s == 'Outro' && outro.isNotEmpty ? outro : s)
          .join(', ');
      linha(
        '    ${juntar([animais, txt(r['tipo']), txt(r['produto']), dose, sintomas])}',
      );
    }
    if (fizemos.isNotEmpty) linha('• Fizemos ${fizemos.join(', ')}');
    if (outras.isNotEmpty) linha('• Obs: $outras');
  }

  // Seção 5 — misturas
  linha();
  titulo('🌾 *NUTRIÇÃO E MISTURAS*');
  final misturas = lista(dados['misturas']).whereType<Map>().toList();
  if (misturas.isEmpty) {
    linha('Nenhuma mistura feita hoje.');
  } else {
    // cada mistura tem a lista dos produtos usados ('itens')
    for (var n = 0; n < misturas.length; n++) {
      final itens = lista(misturas[n]['itens'])
          .whereType<Map>()
          .map(
            (i) =>
                '${txt(i['produto'])} - ${txt(i['qtde'])} ${txt(i['unidade'])}'
                    .trim(),
          )
          .join(' + ');
      linha(misturas.length == 1 ? '• $itens' : '• Mistura ${n + 1}: $itens');
    }
  }

  // Seção 6 — serviços
  linha();
  titulo('🔧 *SERVIÇOS*');
  final servicos = lista(dados['servicos']).whereType<Map>().toList();
  if (servicos.isEmpty) {
    linha('Nenhum serviço hoje.');
  } else {
    // agrupados pela situação (só as que tiverem serviço), com a bolinha
    // no título do grupo
    String linhaServico(Map s) {
      final detalhes = [
        ...lista(s['acoes']).map(txt),
        txt(s['tipo_limpeza']),
        txt(s['maquina']),
      ].where((d) => d.isNotEmpty).join(', ');
      final tipo = txt(s['tipo']);
      final descricao = txt(s['descricao']);
      // "Outro" com descrição: só a descrição
      final inicio = tipo == 'Outro' && descricao.isNotEmpty && detalhes.isEmpty
          ? ''
          : tipo + (detalhes.isEmpty ? '' : ' ($detalhes)');
      return '• ${juntar([inicio, nomes(s['pastos']), descricao])}';
    }

    const grupos = [
      ('Feito', '🟢'),
      ('Em andamento', '🟡'),
      ('Será feito', '🔵'),
    ];
    final usados = <Map>{};
    var primeiro = true;
    for (final (nome, _) in grupos) {
      final doGrupo = servicos
          .where((s) => txt(s['andamento']).toLowerCase() == nome.toLowerCase())
          .toList();
      if (doGrupo.isEmpty) continue;
      if (!primeiro) linha();
      primeiro = false;
      linha('*$nome*');
      for (final s in doGrupo) {
        linha('    ${linhaServico(s)}');
        usados.add(s);
      }
    }
    // sem situação (não deveria acontecer): no fim, sem grupo
    for (final s in servicos.where((s) => !usados.contains(s))) {
      linha(linhaServico(s));
    }
  }

  // Seção 7 — pedidos
  linha();
  titulo('🛒 *PEDIDOS*');
  final pedidos = lista(dados['pedidos']).whereType<Map>().toList();
  if (pedidos.isEmpty) {
    linha('Nenhum pedido hoje.');
  } else {
    // agrupados pela urgência (só as que tiverem pedido), com a bolinha da
    // cor do modal do Pedido no título do grupo; no "Outro", a urgência
    // digitada vai no fim da linha
    String linhaPedido(Map p) {
      final tipo = txt(p['tipo']);
      final descricao = txt(p['descricao']);
      final outro = txt(p['urgencia']) == 'Outro'
          ? txt(p['urgencia_descricao'])
          : '';
      return '• ${juntar([tipo == descricao || descricao.isEmpty ? tipo : '$tipo: $descricao', txt(p['quantidade']), outro])}';
    }

    const grupos = [
      ('Até amanhã', '🔴'),
      ('Semana que vem', '🟡'),
      ('Manutenção de estoque', '🟢'),
      ('Outro', '⚪'),
    ];
    final usados = <Map>{};
    var primeiro = true;
    for (final (nome, _) in grupos) {
      final doGrupo = pedidos.where((p) => txt(p['urgencia']) == nome).toList();
      if (doGrupo.isEmpty) continue;
      if (!primeiro) linha();
      primeiro = false;
      linha('*$nome*');
      for (final p in doGrupo) {
        linha('    ${linhaPedido(p)}');
        usados.add(p);
      }
    }
    for (final p in pedidos.where((p) => !usados.contains(p))) {
      linha(linhaPedido(p));
    }
  }

  // Seção 8 — chegada e saída
  linha();
  titulo('🚚 *CHEGADA E SAÍDA*');
  final movimentos = lista(dados['chegadas_saidas']).whereType<Map>().toList();
  if (movimentos.isEmpty) {
    linha('Nenhuma chegada ou saída hoje.');
  } else {
    // agrupados: Chegada e Saída (em negrito), cada uma com o local e os
    // produtos
    var primeiro = true;
    for (final tipo in const ['Chegada', 'Saída']) {
      final doTipo = movimentos.where((m) => txt(m['tipo']) == tipo).toList();
      if (doTipo.isEmpty) continue;
      if (!primeiro) linha();
      primeiro = false;
      linha('*$tipo*');
      for (final m in doTipo) {
        linha('    • ${juntar([txt(m['local']), txt(m['produtos'])])}');
      }
    }
  }

  // Seção 9 — fechamento
  linha();
  titulo('🚜 *FECHAMENTO*');
  final tratorInicio = txt(dados['trator_inicio']);
  if (tratorInicio.isNotEmpty) {
    final motivos = [
      for (final m in lista(dados['trator_motivos']))
        if (m != 'Outros') txt(m),
      if (txt(dados['trator_outros_motivos']).isNotEmpty)
        txt(dados['trator_outros_motivos']),
    ].join(', ');
    linha(
      'Trator: $tratorInicio às ${txt(dados['trator_termino'])}'
      '${motivos.isEmpty ? '' : ' ($motivos)'}',
    );
  } else {
    linha('Trator: não usado');
  }
  final bombaInicio = txt(dados['bomba_inicio']);
  linha(
    bombaInicio.isEmpty
        ? "Bomba d'água: não ligada"
        : "Bomba d'água: $bombaInicio às ${txt(dados['bomba_termino'])}",
  );
  final equipe = lista(dados['equipe']).whereType<Map>().toList();
  if (equipe.isNotEmpty) {
    linha('Equipe do dia:');
    for (final f in equipe) {
      linha('    • ${primeiroNome(txt(f['nome']))} – ${txt(f['presenca'])}');
    }
  }
  final obs = txt(dados['obs_gerais']);
  if (obs.isNotEmpty) {
    linha();
    titulo('📝 *OBS GERAIS*');
    linha(obs);
  }

  linha();
  t.write('Enviado pelo Boi Virtual');
  return t.toString();
}

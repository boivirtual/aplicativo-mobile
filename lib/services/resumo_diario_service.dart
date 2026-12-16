import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../config/api_config.dart';
import 'connectivity_service.dart';

/// Atividades já registradas no sistema para a fazenda no dia (Seção 1 do
/// Resumo): chuvaMm null = não choveu; mudouPasto = teve transferência de
/// animais entre pastos; nutricao = teve nutrição; nascimentos, abortos
/// (Aborto, Absorção e Natimorto) e mortes = quantos registros no dia;
/// pesados = quantos animais foram pesados no dia (Seção 4).
typedef AtividadesDoDia = ({
  double? chuvaMm,
  bool mudouPasto,
  bool nutricao,
  int nascimentos,
  int abortos,
  int mortes,
  int pesados,
  List<NutricaoDoDia> nutricoes,
  List<String> pastosAlterados,
});

/// Uma linha da nutrição do dia (lista do card da Nutrição na Seção 1):
/// pasto, produto e a quantidade já com a unidade ("10 Kg").
typedef NutricaoDoDia = ({String pasto, String produto, String quantidade});

/// Dados do servidor usados pelo Resumo Diário da Fazenda.
class ResumoDiarioService {
  ResumoDiarioService._();
  static final instance = ResumoDiarioService._();

  String _chaveResponsaveis(String bd, String fazenda) =>
      'resumo_responsaveis_${bd}_${int.tryParse(fazenda) ?? fazenda}';

  /// Opções do select "Responsável" do Tratamento: usuários ativos com
  /// acesso à fazenda. Com internet busca no servidor e guarda no aparelho;
  /// sem internet (ou se falhar) usa a última lista guardada.
  Future<List<MapEntry<String, String>>> responsaveis(
    String bd,
    String fazenda,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final chave = _chaveResponsaveis(bd, fazenda);
    if (ConnectivityService.instance.temInternetReal) {
      try {
        final response = await http
            .post(
              Uri.parse(
                "${ApiConfig.baseUrl}/rest/resumo-diario/responsaveis.php",
              ),
              headers: {"Content-Type": "application/json"},
              body: json.encode({'bd': bd, 'fazenda': fazenda}),
            )
            .timeout(const Duration(seconds: 15));
        if (response.statusCode == 200) {
          final dados = json.decode(response.body);
          if (dados is Map && dados['success'] == true) {
            await prefs.setString(
              chave,
              json.encode(dados['responsaveis'] ?? const []),
            );
          }
        }
      } catch (e) {
        debugPrint('[ResumoDiario] responsáveis: falhou -> $e');
      }
    }
    final guardado = prefs.getString(chave);
    if (guardado == null) return [];
    return [
      for (final r in (json.decode(guardado) as List))
        MapEntry((r as Map)['id'].toString(), r['nome'].toString()),
    ];
  }

  /// 10 + "Kg" -> "10 Kg"; 12.5 + "Kg" -> "12,5 Kg".
  static String _quantidade(Object? valor, Object? unidade) {
    final v = valor is num ? valor : num.tryParse('$valor') ?? 0;
    final numero = v == v.roundToDouble()
        ? v.toInt().toString()
        : v.toString().replaceAll('.', ',');
    final u = unidade?.toString().trim() ?? '';
    return u.isEmpty ? numero : '$numero $u';
  }

  static String _diaApi(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  /// "Registrar Folga" do modal do dia sem resumo: grava o [dia] da
  /// [fazenda] como Folga, com o [usuario]. Só online. Devolve null se
  /// gravou (ou já estava gravado) e a mensagem de erro se não conseguiu.
  Future<String?> registrarFolga(
    String bd,
    String fazenda,
    String usuario,
    DateTime dia,
  ) async {
    try {
      final response = await http
          .post(
            Uri.parse("${ApiConfig.baseUrl}/rest/resumo-diario/folga.php"),
            headers: {"Content-Type": "application/json"},
            body: json.encode({
              'bd': bd,
              'fazenda': fazenda,
              'usuario': usuario,
              'data': _diaApi(dia),
            }),
          )
          .timeout(const Duration(seconds: 15));
      if (response.statusCode == 200) {
        final dados = json.decode(response.body);
        if (dados is Map) {
          if (dados['success'] == true) return null;
          final msg = dados['message']?.toString();
          if (msg != null && msg.isNotEmpty) return msg;
        }
      }
    } catch (e) {
      debugPrint('[ResumoDiario] registrar folga: falhou -> $e');
    }
    return 'Não foi possível registrar a folga. Tente novamente.';
  }

  /// Seção 7 (modal Pedido): as modalidades de produto do cadastro, para o
  /// select Tipo (ver rest/resumo-diario/modalidades.php). Só online. null
  /// se não conseguiu buscar.
  Future<
    ({
      List<({int id, String descricao})> modalidades,
      List<({int id, String descricao, int modalidade, String apresentacao})>
      produtos,
    })?
  >
  modalidadesProduto(String bd) async {
    try {
      final response = await http
          .post(
            Uri.parse(
              "${ApiConfig.baseUrl}/rest/resumo-diario/modalidades.php",
            ),
            headers: {"Content-Type": "application/json"},
            body: json.encode({'bd': bd}),
          )
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) return null;
      final dados = json.decode(response.body);
      if (dados is Map && dados['success'] == true) {
        return (
          modalidades: [
            for (final m in (dados['modalidades'] as List? ?? const []))
              if (m is Map)
                (
                  id: (m['id'] as num?)?.toInt() ?? 0,
                  descricao: '${m['descricao'] ?? ''}',
                ),
          ],
          // produtos ativos da tbl_produto, com a modalidade de cada um
          produtos: [
            for (final p in (dados['produtos'] as List? ?? const []))
              if (p is Map)
                (
                  id: (p['id'] as num?)?.toInt() ?? 0,
                  descricao: '${p['descricao'] ?? ''}',
                  modalidade: (p['modalidade'] as num?)?.toInt() ?? 0,
                  // "Saco 25 Kg" (vazio = sem apresentação no cadastro)
                  apresentacao: '${p['apresentacao'] ?? ''}',
                ),
          ],
        );
      }
    } catch (e) {
      debugPrint('[ResumoDiario] modalidades: falhou -> $e');
    }
    return null;
  }

  /// Seção 5 (modal Mistura(s)): produtos da Modalidade 1 - Nutrição, ativos
  /// (ver rest/resumo-diario/produtos_mistura.php): [{ id, descricao,
  /// unidade }]. Só online. null se não conseguiu buscar.
  Future<List<Map<String, dynamic>>?> produtosMistura(String bd) async {
    try {
      final response = await http
          .post(
            Uri.parse(
              "${ApiConfig.baseUrl}/rest/resumo-diario/produtos_mistura.php",
            ),
            headers: {"Content-Type": "application/json"},
            body: json.encode({'bd': bd}),
          )
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) return null;
      final dados = json.decode(response.body);
      if (dados is Map && dados['success'] == true) {
        return [
          for (final p in (dados['produtos'] as List? ?? const []))
            if (p is Map) Map<String, dynamic>.from(p),
        ];
      }
    } catch (e) {
      debugPrint('[ResumoDiario] produtos da mistura: falhou -> $e');
    }
    return null;
  }

  /// Seção 6: serviços "Em andamento" e "Será feito" do último resumo da
  /// [fazenda] antes do [dia] (ver rest/resumo-diario/servicos_pendentes.php)
  /// e o dia desse resumo. Só online. null se não conseguiu buscar.
  Future<({DateTime? de, List<Map<String, dynamic>> servicos})?>
  servicosPendentes(String bd, String fazenda, DateTime dia) async {
    try {
      final response = await http
          .post(
            Uri.parse(
              "${ApiConfig.baseUrl}/rest/resumo-diario/servicos_pendentes.php",
            ),
            headers: {"Content-Type": "application/json"},
            body: json.encode({
              'bd': bd,
              'fazenda': fazenda,
              'data': _diaApi(dia),
            }),
          )
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) return null;
      final dados = json.decode(response.body);
      if (dados is Map && dados['success'] == true) {
        return (
          de: DateTime.tryParse('${dados['data'] ?? ''}'),
          servicos: [
            for (final s in (dados['servicos'] as List? ?? const []))
              if (s is Map) Map<String, dynamic>.from(s),
          ],
        );
      }
    } catch (e) {
      debugPrint('[ResumoDiario] serviços pendentes: falhou -> $e');
    }
    return null;
  }

  /// "Alterar Resumo": o Resumo gravado do [dia] da [fazenda], no mesmo
  /// formato da gravação (ver rest/resumo-diario/resumo.php). Só online.
  /// null se não conseguiu buscar.
  Future<Map<String, dynamic>?> lerResumo(
    String bd,
    String fazenda,
    DateTime dia,
  ) async {
    try {
      final response = await http
          .post(
            Uri.parse("${ApiConfig.baseUrl}/rest/resumo-diario/resumo.php"),
            headers: {"Content-Type": "application/json"},
            body: json.encode({
              'bd': bd,
              'fazenda': fazenda,
              'data': _diaApi(dia),
            }),
          )
          .timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) return null;
      final dados = json.decode(response.body);
      if (dados is Map && dados['success'] == true && dados['resumo'] is Map) {
        return Map<String, dynamic>.from(dados['resumo'] as Map);
      }
    } catch (e) {
      debugPrint('[ResumoDiario] ler resumo: falhou -> $e');
    }
    return null;
  }

  /// "Finalizar" da Seção 9: grava o Resumo do [dia] da [fazenda] com os
  /// dados das seções ([resumo], ver rest/resumo-diario/gravar.php). Só
  /// online. Devolve null se gravou (ou se já estava gravado — reenvio) ou
  /// a mensagem de erro.
  Future<String?> gravarResumo(
    String bd,
    String fazenda,
    String usuario,
    DateTime dia,
    Map<String, dynamic> resumo, {
    bool alterar = false,
    bool substituirFolga = false,
  }) async {
    try {
      final response = await http
          .post(
            Uri.parse("${ApiConfig.baseUrl}/rest/resumo-diario/gravar.php"),
            headers: {"Content-Type": "application/json"},
            body: json.encode({
              'bd': bd,
              'fazenda': fazenda,
              'usuario': usuario,
              'data': _diaApi(dia),
              'resumo': resumo,
              // "Alterar Resumo": grava por cima do resumo do dia
              if (alterar) 'alterar': true,
              // "Registrar Resumo" no aviso de folga: a Folga vira Resumo
              if (substituirFolga) 'substituir_folga': true,
            }),
          )
          .timeout(const Duration(seconds: 30));
      if (response.statusCode == 200) {
        final dados = json.decode(response.body);
        if (dados is Map) {
          if (dados['success'] == true) return null;
          final msg = dados['message']?.toString();
          if (msg != null && msg.isNotEmpty) return msg;
        }
      }
    } catch (e) {
      debugPrint('[ResumoDiario] gravar resumo: falhou -> $e');
    }
    return 'Não foi possível gravar o Resumo Diário. Verifique a internet e '
        'tente novamente.';
  }

  /// Seção 1: atividades já registradas no sistema para a [fazenda] no [dia]
  /// (ver [AtividadesDoDia]). Só online. null se não conseguiu consultar.
  Future<AtividadesDoDia?> atividadesDoDia(
    String bd,
    String fazenda,
    DateTime dia,
  ) async {
    try {
      final response = await http
          .post(
            Uri.parse(
              "${ApiConfig.baseUrl}/rest/resumo-diario/atividades_dia.php",
            ),
            headers: {"Content-Type": "application/json"},
            body: json.encode({
              'bd': bd,
              'fazenda': fazenda,
              'data': _diaApi(dia),
            }),
          )
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) return null;
      final dados = json.decode(response.body);
      if (dados is Map && dados['success'] == true) {
        final mm = dados['chuva_mm'];
        int qtd(String campo) {
          final v = dados[campo];
          return v is num ? v.toInt() : 0;
        }

        return (
          chuvaMm: mm is num ? mm.toDouble() : null,
          mudouPasto: dados['mudou_pasto'] == true,
          nutricao: dados['nutricao'] == true,
          nascimentos: qtd('nascimentos'),
          abortos: qtd('abortos'),
          mortes: qtd('mortes'),
          pesados: qtd('pesados'),
          pastosAlterados: [
            if (dados['pastos_alterados'] is List)
              for (final p in dados['pastos_alterados'] as List) p.toString(),
          ],
          nutricoes: [
            if (dados['nutricoes'] is List)
              for (final n in dados['nutricoes'] as List)
                if (n is Map)
                  (
                    pasto: n['pasto']?.toString() ?? '',
                    produto: n['produto']?.toString() ?? '',
                    quantidade: _quantidade(n['quantidade'], n['unidade']),
                  ),
          ],
        );
      }
    } catch (e) {
      debugPrint('[ResumoDiario] atividades do dia: falhou -> $e');
    }
    return null;
  }

  /// Seção 3: animais ativos da [fazenda], no total e por pasto (id do pasto
  /// -> quantidade; pasto sem animais não vem), e quantas vacas prenhas ela
  /// tem. Só online. null se não conseguiu consultar.
  Future<({int total, int prenhas, Map<int, int> porPasto})?> animaisDaFazenda(
    String bd,
    String fazenda,
  ) async {
    try {
      final response = await http
          .post(
            Uri.parse(
              "${ApiConfig.baseUrl}/rest/resumo-diario/animais_pastos.php",
            ),
            headers: {"Content-Type": "application/json"},
            body: json.encode({'bd': bd, 'fazenda': fazenda}),
          )
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) return null;
      final dados = json.decode(response.body);
      if (dados is Map && dados['success'] == true) {
        final pastos = dados['pastos'];
        return (
          total: (dados['total'] as num?)?.toInt() ?? 0,
          prenhas: (dados['prenhas'] as num?)?.toInt() ?? 0,
          porPasto: <int, int>{
            if (pastos is Map)
              for (final e in pastos.entries)
                int.tryParse(e.key.toString()) ?? 0: (e.value as num).toInt(),
          },
        );
      }
    } catch (e) {
      debugPrint('[ResumoDiario] animais da fazenda: falhou -> $e');
    }
    return null;
  }

  /// Seção 9 ("Equipe do Dia"): funcionários (classe 05) ativos da
  /// [fazenda], em ordem de nome. Só online. null se não conseguiu
  /// consultar (sem resposta ou resposta com erro).
  Future<List<({int id, String nome})>?> funcionariosDaFazenda(
    String bd,
    String fazenda,
  ) async {
    try {
      final response = await http
          .post(
            Uri.parse(
              "${ApiConfig.baseUrl}/rest/resumo-diario/funcionarios.php",
            ),
            headers: {"Content-Type": "application/json"},
            body: json.encode({'bd': bd, 'fazenda': fazenda}),
          )
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) return null;
      final dados = json.decode(response.body);
      if (dados is Map && dados['success'] == true) {
        return [
          for (final f in (dados['funcionarios'] as List? ?? const []))
            if (f is Map)
              (id: (f['id'] as num?)?.toInt() ?? 0, nome: '${f['nome'] ?? ''}'),
        ];
      }
    } catch (e) {
      debugPrint('[ResumoDiario] funcionários da fazenda: falhou -> $e');
    }
    return null;
  }

  /// Tela inicial: o dia anterior a [data] ficou sem resumo da [fazenda]
  /// (um resumo por data e fazenda)? E a própria [data] já tem registro
  /// (tipoNoDia: 'R' = Resumo, 'F' = Folga, null = livre)? Só online
  /// (consulta direto no servidor). null se não conseguiu conferir (sem
  /// resposta ou resposta com erro).
  Future<({bool pendente, String? tipoNoDia})?> diaAnteriorPendente(
    String bd,
    String fazenda,
    DateTime data,
  ) async {
    final dia = _diaApi(data);
    try {
      final response = await http
          .post(
            Uri.parse(
              "${ApiConfig.baseUrl}/rest/resumo-diario/dia_pendente.php",
            ),
            headers: {"Content-Type": "application/json"},
            body: json.encode({'bd': bd, 'fazenda': fazenda, 'data': dia}),
          )
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) return null;
      final dados = json.decode(response.body);
      if (dados is Map && dados['success'] == true) {
        final tipo = dados['tipo_no_dia']?.toString();
        return (
          pendente: dados['pendente'] == true,
          tipoNoDia: tipo == null || tipo.isEmpty ? null : tipo,
        );
      }
    } catch (e) {
      debugPrint('[ResumoDiario] dia pendente: falhou -> $e');
    }
    return null;
  }
}

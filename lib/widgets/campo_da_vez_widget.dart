import 'package:flutter/material.dart';

/// Padrão "campo da vez" (ver a seção "Campo da vez" do CLAUDE.md do app):
/// o primeiro campo obrigatório ainda vazio da tela ganha esta borda azul,
/// por cima do campo, indicando onde tocar. O teclado NÃO abre sozinho.
/// Só nas telas que o George escolher.
///
/// Cada tela calcula qual é o campo da vez (a ordem dos seus campos) e
/// envolve cada campo com [CampoDaVez], passando [ativo] = é ele. Em campo
/// de texto, a tela só troca o campo da vez com o teclado fechado (o
/// destaque não pula enquanto o usuário digita).
class CampoDaVez extends StatelessWidget {
  final bool ativo;
  final Widget child;
  final double raio;

  const CampoDaVez({
    super.key,
    required this.ativo,
    required this.child,
    this.raio = 8,
  });

  /// Azul do campo da vez: mais forte e mais grosso que a borda fina do
  /// campo em edição (EstiloApp.azulBordaFoco).
  static const cor = Color(0xFF29B6F6);

  @override
  Widget build(BuildContext context) => DecoratedBox(
    position: DecorationPosition.foreground,
    decoration: ativo
        ? BoxDecoration(
            borderRadius: BorderRadius.circular(raio),
            border: Border.all(color: cor, width: 2),
          )
        : const BoxDecoration(),
    child: child,
  );
}

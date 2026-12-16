import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

/// Calendário (showDatePicker) em português do Brasil: meses, dias da
/// semana e botões "Cancelar"/"OK", sem mudar o idioma do resto do app.
/// Usar no `builder` do showDatePicker:
///
///   showDatePicker(..., builder: calendarioPtBr)
Widget calendarioPtBr(BuildContext context, Widget? child) =>
    Localizations.override(
      context: context,
      locale: const Locale('pt', 'BR'),
      delegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      child: child ?? const SizedBox.shrink(),
    );

part of '../pages/focus_page.dart';

extension _FocusPageWidgets on _EunoraFocusPageState {
  Widget _focusCanvas(FocusOverview overview, AgendaActivity? suggested) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        // Imagen original de fondo del frame de Figma (la ilustración botánica).
        _at(
          17,
          26,
          22,
          22,

          Image.asset(
            'assets/icons/actions/back.png',
            width: 24,
            height: 24,
            fit: BoxFit.contain,
            colorBlendMode: BlendMode.srcIn,
          ),
        ),
        _at(
          10,
          12,
          46,
          46,
          Semantics(
            label: 'Volver a Inicio',
            button: true,
            child: _tap(widget.onGoHome),
          ),
        ),
        _text('Enfoque', 62, 26, 18, FontWeight.w600),
        _text(
          '¿En qué quieres enfocarte?',
          77,
          73,
          15,
          FontWeight.w600,
          width: 252,
        ),

        // Contenedor principal sugerido para ahora: x19 y106 w320 h170.
        _at(
          19,
          106,
          320,
          170,
          _panel(Colors.white, _EunoraFocusPageState._border, 16),
        ),
        _at(
          28,
          117,
          26,
          25,
          Image.asset(
            'assets/icons/navigation/calendar.png',
            fit: BoxFit.contain,
            color: _EunoraFocusPageState._green,
            colorBlendMode: BlendMode.srcIn,
          ),
        ),
        _text(
          'Sugerido para ahora',
          65,
          124,
          11,
          FontWeight.w500,
          color: _EunoraFocusPageState._green,
        ),
        _text(
          suggested == null
              ? _freeFocusSelected
                    ? 'A tu ritmo, sin una actividad vinculada'
                    : 'Sin actividad disponible'
              : '${suggested.hasFixedTime ? '${HomeFormatters.time(suggested.startsAt)} · ' : ''}${FocusLabels.category(suggested.category)}',
          33,
          156,
          11,
          FontWeight.w400,
          color: _EunoraFocusPageState._secondary,
          width: 290,
        ),
        _text(
          _freeFocusSelected
              ? 'Enfoque libre'
              : suggested?.title ?? 'Elige una actividad de tu agenda',
          33,
          176,
          16,
          FontWeight.w600,
          width: 294,
        ),
        _at(
          33,
          219,
          294,
          38,
          Material(
            color: suggested == null && !_freeFocusSelected
                ? const Color(0xFFBFCFCC)
                : _EunoraFocusPageState._green,
            borderRadius: BorderRadius.circular(16),
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: suggested == null && !_freeFocusSelected
                  ? null
                  : () => _prepare(suggested, overview),
              child: Center(
                child: Text(
                  _freeFocusSelected ? 'Preparar enfoque' : 'Usar esta tarea',
                  style: _style(14, FontWeight.w600, color: Colors.white),
                ),
              ),
            ),
          ),
        ),

        _text('O también puedes...', 109, 297, 14, FontWeight.w600),
        _at(
          19,
          335,
          320,
          152,
          _panel(const Color(0xFFF7FAF9), _EunoraFocusPageState._border, 16),
        ),
        _at(19, 384, 320, 1, const ColoredBox(color: Color(0xFFD7E4E0))),
        _at(19, 435, 320, 1, const ColoredBox(color: Color(0xFFD7E4E0))),
        _at(
          31,
          351,
          20,
          22,
          Image.asset(
            'assets/icons/navigation/calendar.png',
            fit: BoxFit.contain,
            color: _EunoraFocusPageState._green,
            colorBlendMode: BlendMode.srcIn,
          ),
        ),
        _at(
          27,
          396,
          29,
          27,
          Image.asset(
            'assets/icons/features/goal.png',
            fit: BoxFit.contain,
            color: _EunoraFocusPageState._green,
            colorBlendMode: BlendMode.srcIn,
          ),
        ),
        _at(
          32,
          452,
          21,
          20,
          Image.asset(
            'assets/icons/navigation/focus.png',
            fit: BoxFit.contain,
            color: _EunoraFocusPageState._green,
            colorBlendMode: BlendMode.srcIn,
          ),
        ),
        _text(
          'Elegir otro objetivo de mi agenda',
          63,
          353,
          12,
          FontWeight.w500,
          width: 260,
        ),
        _text(
          'Crear un nuevo objetivo',
          63,
          403,
          12,
          FontWeight.w500,
          width: 260,
        ),
        _text(
          'Iniciar un enfoque libre',
          63,
          453,
          12,
          FontWeight.w500,
          width: 260,
        ),
        _at(19, 336, 320, 48, _tap(() => _chooseActivity(overview))),
        _at(19, 385, 320, 50, _tap(() => _openGoals(create: true))),
        _at(19, 436, 320, 51, _tap(() => _prepare(null, overview))),

        // El dato "2 de 3" es demo SOLO en repositorio, nunca fijo en UI.
        _at(
          15,
          506,
          324,
          74,
          _panel(EunoraTokens.teal50, EunoraTokens.teal300, 18),
        ),
        _text('Progreso de hoy', 27, 518, 12, FontWeight.w600),
        _text(
          overview.progressText,
          27,
          542,
          12,
          FontWeight.w400,
          color: _EunoraFocusPageState._secondary,
          width: 218,
        ),
        _text(
          'Ver objetivos ›',
          250,
          542,
          11,
          FontWeight.w500,
          color: _EunoraFocusPageState._green,
          width: 85,
        ),
        _at(240, 533, 103, 36, _tap(_openGoals)),
      ],
    );
  }

  Widget _at(double x, double y, double width, double height, Widget child) =>
      Positioned(left: x, top: y, width: width, height: height, child: child);

  Widget _panel(Color background, Color border, double radius) => DecoratedBox(
    decoration: BoxDecoration(
      color: background,
      border: Border.all(color: border, width: 1),
      borderRadius: BorderRadius.circular(radius),
    ),
  );

  Widget _text(
    String value,
    double x,
    double y,
    double size,
    FontWeight weight, {
    Color color = _EunoraFocusPageState._ink,
    double? width,
  }) => Positioned(
    left: x,
    top: y,
    width: width,
    child: Text(
      value,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: _style(size, weight, color: color),
    ),
  );

  TextStyle _style(
    double size,
    FontWeight weight, {
    Color color = _EunoraFocusPageState._ink,
  }) => EunoraTypography.bodyStyle.copyWith(
    color: color,
    fontSize: size,
    fontWeight: weight,
    height: 1.17,
  );

  Widget _tap(VoidCallback onTap) => Material(
    color: Colors.transparent,
    child: InkWell(onTap: onTap),
  );
}

part of '../pages/focus_page.dart';

extension _FocusPageWidgets on _EunoraFocusPageState {
  Widget _focusCanvas(FocusOverview overview, AgendaActivity? suggested) {
    final freeInCard = suggested == null;
    final choicesHeight = freeInCard ? 100.0 : 152.0;
    final progressTop = freeInCard ? 454.0 : 506.0;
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

        _at(19, 106, 320, 170, _suggestionPanel(overview, suggested)),

        _text('O también puedes...', 109, 297, 14, FontWeight.w600),
        _at(
          19,
          335,
          320,
          choicesHeight,
          _panel(const Color(0xFFF7FAF9), _EunoraFocusPageState._border, 16),
        ),
        _at(19, 384, 320, 1, const ColoredBox(color: Color(0xFFD7E4E0))),
        if (!freeInCard)
          _at(19, 435, 320, 1, const ColoredBox(color: Color(0xFFD7E4E0))),
        _at(
          30,
          351,
          22,
          22,
          Image.asset(
            'assets/icons/navigation/calendar.png',
            fit: BoxFit.contain,
            color: _EunoraFocusPageState._green,
            colorBlendMode: BlendMode.srcIn,
          ),
        ),
        _at(
          30,
          399,
          22,
          22,
          Image.asset(
            'assets/icons/features/goal.png',
            fit: BoxFit.contain,
            color: _EunoraFocusPageState._green,
            colorBlendMode: BlendMode.srcIn,
          ),
        ),
        if (!freeInCard)
          _at(
            30,
            451,
            22,
            22,
            Image.asset(
              'assets/icons/navigation/focus.png',
              fit: BoxFit.contain,
              color: _EunoraFocusPageState._green,
              colorBlendMode: BlendMode.srcIn,
            ),
          ),
        _text(
          'Elegir otro objetivo o actividad',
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
        if (!freeInCard)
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
        if (!freeInCard)
          _at(19, 436, 320, 51, _tap(() => _prepare(null, overview))),

        // El dato "2 de 3" es demo SOLO en repositorio, nunca fijo en UI.
        _at(
          15,
          progressTop,
          324,
          74,
          _panel(EunoraTokens.teal50, EunoraTokens.teal300, 18),
        ),
        _text('Progreso de hoy', 27, progressTop + 12, 12, FontWeight.w600),
        _text(
          _loading || _loadError
              ? 'Progreso no disponible'
              : overview.progressText,
          27,
          progressTop + 36,
          12,
          FontWeight.w400,
          color: _EunoraFocusPageState._secondary,
          width: 218,
        ),
        _text(
          'Ver objetivos ›',
          250,
          progressTop + 36,
          11,
          FontWeight.w500,
          color: _EunoraFocusPageState._green,
          width: 85,
        ),
        _at(240, progressTop + 27, 103, 36, _tap(_openGoals)),
      ],
    );
  }

  Widget _suggestionPanel(FocusOverview overview, AgendaActivity? activity) {
    final loading = _loading;
    final failed = _loadError && !loading;
    final valid = activity != null && !loading && !failed;
    final manuallyChosen = activity != null && _chosenActivityId == activity.id;
    final heading = valid
        ? manuallyChosen
              ? 'Actividad elegida'
              : 'Sugerido para ahora'
        : 'Enfoque libre';
    return Container(
      key: const ValueKey('focus_suggestion_panel'),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: _EunoraFocusPageState._border),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: loading
                ? const Center(
                    child: EunoraLoadingIndicator(
                      label: 'Buscando una sugerencia…',
                    ),
                  )
                : Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Image.asset(
                            valid
                                ? 'assets/icons/navigation/calendar.png'
                                : 'assets/icons/navigation/focus.png',
                            width: 22,
                            height: 22,
                            fit: BoxFit.contain,
                            color: _EunoraFocusPageState._green,
                            colorBlendMode: BlendMode.srcIn,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              heading,
                              style: _style(
                                12,
                                FontWeight.w600,
                                color: _EunoraFocusPageState._green,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      if (activity != null && valid) ...[
                        Text(
                          '${activity.hasFixedTime ? '${HomeFormatters.time(activity.startsAt)} · ' : ''}${FocusLabels.category(activity.category)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _style(
                            11,
                            FontWeight.w400,
                            color: _EunoraFocusPageState._secondary,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          activity.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: _style(16, FontWeight.w600),
                        ),
                      ] else ...[
                        Text(
                          failed ? 'No pudimos cargar las sugerencias.' : 'Puedes tomarte un momento de enfoque libre, sin presiones.',
                          style: _style(
                            13,
                            FontWeight.w400,
                            color: _EunoraFocusPageState._secondary,
                          ),
                        ),
                        if (failed)
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton(
                              key: const ValueKey('focus_retry_suggestions'),
                              style: TextButton.styleFrom(
                                foregroundColor: _EunoraFocusPageState._green,
                                minimumSize: const Size(0, 30),
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                padding: EdgeInsets.zero,
                              ),
                              onPressed: _load,
                              child: const Text('Reintentar'),
                            ),
                          ),
                      ],
                    ],
                  ),
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 38,
            child: FilledButton(
              key: const ValueKey('focus_suggestion_action'),
              style: FilledButton.styleFrom(
                backgroundColor: _EunoraFocusPageState._green,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              onPressed: () => _prepare(valid ? activity : null, overview),
              child: Text(
                valid ? 'Usar actividad' : 'Iniciar un enfoque libre',
                style: _style(14, FontWeight.w600, color: Colors.white),
              ),
            ),
          ),
        ],
      ),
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

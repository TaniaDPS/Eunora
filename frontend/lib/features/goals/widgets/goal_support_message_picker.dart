import 'package:flutter/material.dart';

import '../../../core/theme/eunora_tokens.dart';
import '../../../core/theme/eunora_typography.dart';
import '../../messages_interventions/domain/messages_interventions.dart';

/// A null message explicitly clears the selection; dismissing the sheet returns
/// a null choice instead and leaves the existing selection untouched.
class GoalSupportMessageChoice {
  const GoalSupportMessageChoice(this.message, {this.custom = false});
  final bool custom;
  final EunoraMessage? message;
}

class GoalSupportHeart extends StatelessWidget {
  const GoalSupportHeart({super.key, this.radius = 23});

  final double radius;

  @override
  Widget build(BuildContext context) => CircleAvatar(
    radius: radius,
    backgroundColor: EunoraTokens.pink100,
    child: Image.asset(
      'assets/icons/decorative/heart.png',
      width: radius * 26 / 23,
      height: radius * 26 / 23,
      color: EunoraTokens.pink600,
      colorBlendMode: BlendMode.srcIn,
    ),
  );
}

class GoalSupportMessagePicker extends StatefulWidget {
  const GoalSupportMessagePicker({
    super.key,
    required this.repository,
    this.selectedId,
    this.selectedText,
    this.allowCustom = false,
  });

  final MessagesInterventionsRepository? repository;
  final String? selectedId;
  final String? selectedText;
  final bool allowCustom;

  @override
  State<GoalSupportMessagePicker> createState() =>
      _GoalSupportMessagePickerState();
}

class _GoalSupportMessagePickerState extends State<GoalSupportMessagePicker> {
  late Future<List<EunoraMessage>> _messages;

  @override
  void initState() {
    super.initState();
    _messages = _load();
  }

  Future<List<EunoraMessage>> _load() async {
    final repository = widget.repository;
    if (repository == null) throw StateError('Mensajes no disponibles');
    final messages = [...await repository.loadMessages()];
    messages.sort((a, b) {
      if (a.active != b.active) return a.active ? -1 : 1;
      return a.text.toLowerCase().compareTo(b.text.toLowerCase());
    });
    return messages;
  }

  bool _selected(EunoraMessage message) => widget.selectedId != null
      ? message.id == widget.selectedId
      : message.text == widget.selectedText;

  void _choose(EunoraMessage? message) =>
      Navigator.pop(context, GoalSupportMessageChoice(message));

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: LayoutBuilder(
      builder: (context, constraints) => ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: constraints.maxHeight * .90,
          maxWidth: 440,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Elige un mensaje de apoyo',
                      style: EunoraTypography.pageTitleStyle,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Cerrar',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close, color: EunoraTokens.ink),
                  ),
                ],
              ),
              Text(
                'Selecciona una frase de tus mensajes personales.',
                style: EunoraTypography.secondaryStyle,
              ),
              const SizedBox(height: 8),
              Flexible(
                child: FutureBuilder<List<EunoraMessage>>(
                  future: _messages,
                  builder: (context, snapshot) => ListView(
                    key: const ValueKey('goal_support_message_list'),
                    shrinkWrap: true,
                    primary: false,
                    physics: const ClampingScrollPhysics(),
                    children: [
                      _option(null, selected: widget.selectedText == null),
                      const SizedBox(height: 4),
                      if (widget.allowCustom)
                        TextButton.icon(
                          onPressed: () => Navigator.pop(
                            context,
                            const GoalSupportMessageChoice(null, custom: true),
                          ),
                          icon: const Icon(Icons.edit_outlined),
                          label: const Text(
                            'Escribir un mensaje para esta sesión',
                          ),
                        ),
                      if (snapshot.connectionState != ConnectionState.done)
                        const Padding(
                          padding: EdgeInsets.all(24),
                          child: Center(child: CircularProgressIndicator()),
                        )
                      else if (snapshot.hasError) ...[
                        const Text('No pudimos cargar tus mensajes.'),
                        TextButton(
                          onPressed: () {
                            final messages = _load();
                            setState(() {
                              _messages = messages;
                            });
                          },
                          child: const Text('Reintentar'),
                        ),
                      ] else ...[
                        if (widget.selectedText != null &&
                            !snapshot.data!.any(_selected))
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Text(
                              'El mensaje de apoyo actual ya no está en tu lista. Puedes mantenerlo, elegir otro o quitarlo.',
                              style: EunoraTypography.secondaryStyle,
                            ),
                          ),
                        if (snapshot.data!.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 16),
                            child: Text(
                              'Aún no tienes mensajes personales. Puedes crearlos en Mis mensajes.',
                              style: EunoraTypography.secondaryStyle,
                            ),
                          )
                        else
                          for (final active in [true, false])
                            if (snapshot.data!.any(
                              (m) => m.active == active,
                            )) ...[
                              Padding(
                                padding: const EdgeInsets.fromLTRB(0, 6, 0, 4),
                                child: Text(
                                  active
                                      ? 'Mensajes activos'
                                      : 'Mensajes inactivos',
                                  style: EunoraTypography.sectionTitleStyle,
                                ),
                              ),
                              for (final message in snapshot.data!.where(
                                (m) => m.active == active,
                              )) ...[
                                _option(message, selected: _selected(message)),
                                const SizedBox(height: 4),
                              ],
                            ],
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _option(EunoraMessage? message, {required bool selected}) => Material(
    color: selected ? EunoraTokens.pink100 : EunoraTokens.pink50,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: BorderSide(
        color: selected ? EunoraTokens.pink500 : EunoraTokens.pink200,
      ),
    ),
    clipBehavior: Clip.antiAlias,
    child: Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        key: ValueKey(
          message == null ? 'goal_support_none' : 'goal_support_${message.id}',
        ),
        onTap: () => _choose(message),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            children: [
              if (message == null)
                const CircleAvatar(
                  radius: 18,
                  backgroundColor: EunoraTokens.pink100,
                  child: Icon(Icons.remove, color: EunoraTokens.pink600),
                )
              else
                const GoalSupportHeart(radius: 18),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  message?.text ?? 'Sin mensaje de apoyo',
                  style: EunoraTypography.bodyStyle.copyWith(
                    color: EunoraTokens.ink,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                selected ? Icons.check_circle : Icons.circle_outlined,
                color: EunoraTokens.pink600,
                size: 22,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Tarjeta común de selección de mensajes en Objetivos y Enfoque.
class GoalSupportMessageCard extends StatelessWidget {
  const GoalSupportMessageCard({
    super.key,
    required this.text,
    required this.onTap,
  });
  final String? text;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: EunoraTokens.pink50,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: const BorderSide(color: EunoraTokens.pink200),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        child: Row(
          children: [
            const GoalSupportHeart(radius: 19),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                text ?? 'Seleccionar un mensaje',
                style: EunoraTypography.bodyStyle.copyWith(
                  color: EunoraTokens.ink,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 8),
            const Icon(Icons.chevron_right, color: EunoraTokens.ink),
          ],
        ),
      ),
    ),
  );
}

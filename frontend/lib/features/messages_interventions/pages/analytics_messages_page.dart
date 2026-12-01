import 'package:flutter/material.dart';

import '../../../shared/widgets/eunora_bottom_nav.dart';
import '../../home/domain/home_repository.dart';
import 'analytics_message_editor_page.dart';
import '../../goals/domain/goals_data.dart';
import '../domain/messages_interventions.dart';

/// Figma 03.12 · Estadísticas · Mis mensajes.
class EunoraAnalyticsMessagesPage extends StatefulWidget {
  const EunoraAnalyticsMessagesPage({
    super.key,
    required this.repository,
    required this.homeRepository,
    required this.goalsRepository,
    required this.onTabSelected,
  });
  final MessagesInterventionsRepository repository;
  final HomeRepository homeRepository;
  final GoalsRepository goalsRepository;
  final ValueChanged<int> onTabSelected;
  @override
  State<EunoraAnalyticsMessagesPage> createState() =>
      _EunoraAnalyticsMessagesPageState();
}

class _EunoraAnalyticsMessagesPageState
    extends State<EunoraAnalyticsMessagesPage> {
  static const ink = Color(0xFF102A31),
      muted = Color(0xFF5F708F),
      pink = Color(0xFFB6538F),
      purple = Color(0xFF7165BE);

  TextStyle _text(
    double size, {
    FontWeight weight = FontWeight.w400,
    Color color = ink,
  }) {
    return TextStyle(
      fontFamily: 'Inter',
      fontSize: size,
      fontWeight: weight,
      color: color,
      height: 1.3,
    );
  }

  List<EunoraMessage> items = [];
  bool loading = true, failed = false;
  @override
  void initState() {
    super.initState();
    widget.repository.addListener(_reload);
    _load();
  }

  @override
  void dispose() {
    widget.repository.removeListener(_reload);
    super.dispose();
  }

  void _reload() {
    if (mounted) _load();
  }

  Future<void> _load() async {
    try {
      final value = await widget.repository.loadMessages();
      if (!mounted) return;
      setState(() {
        items = value;
        loading = false;
        failed = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          loading = false;
          failed = true;
        });
      }
    }
  }

  Future<void> _edit([EunoraMessage? message]) async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => EunoraAnalyticsMessageEditorPage(
          repository: widget.repository,
          homeRepository: widget.homeRepository,
          goalsRepository: widget.goalsRepository,
          onTabSelected: widget.onTabSelected,
          message: message,
        ),
      ),
    );
    if (saved == true && mounted) await _load();
  }

  Future<void> _toggle(EunoraMessage m, bool v) async {
    try {
      await widget.repository.setMessageActive(messageId: m.id, active: v);
      await _load();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No pudimos actualizar el mensaje.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    const bg = Color(0xFFF7FAF9);

    return Scaffold(
      backgroundColor: bg,
      body: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: Opacity(
                opacity: 0.20,
                child: Image.asset(
                  'assets/images/backgrounds/02_botanical_background_analytic.png',
                  fit: BoxFit.cover,
                  alignment: Alignment.topCenter,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              ),
            ),
          ),

          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const [0.0, 0.55, 0.85, 1.0],
                    colors: [
                      bg.withValues(alpha: 0.10),
                      bg.withValues(alpha: 0.0),
                      bg.withValues(alpha: 0.85),
                      bg,
                    ],
                  ),
                ),
              ),
            ),
          ),

          SafeArea(
            child: Column(
              children: [
                Expanded(
                  child: Column(
                    children: [
                      _header(),
                      Expanded(
                        child: loading
                            ? const Center(child: CircularProgressIndicator())
                            : failed
                            ? _empty('No pudimos cargar tus mensajes.', _load)
                            : SingleChildScrollView(
                                key: const ValueKey('messages_scroll'),
                                padding: const EdgeInsets.fromLTRB(
                                  18,
                                  0,
                                  18,
                                  18,
                                ),
                                child: Center(
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      maxWidth: 440,
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        _summary(),
                                        const SizedBox(height: 12),
                                        _createButton(),
                                        const SizedBox(height: 18),

                                        if (items.isEmpty)
                                          _empty(
                                            'Todavía no tienes mensajes. '
                                            'Crea uno para elegir qué '
                                            'palabras quieres recibir.',
                                          )
                                        else
                                          for (final message in items) ...[
                                            _card(message),
                                            const SizedBox(height: 10),
                                          ],
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                      ),
                    ],
                  ),
                ),

                SizedBox(
                  height: 56,
                  child: EunoraBottomNav(
                    selectedIndex: 2,
                    onDestinationSelected: widget.onTabSelected,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _header() => Padding(
    padding: const EdgeInsets.fromLTRB(18, 22, 18, 14),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          key: const ValueKey('messages_back'),
          onTap: () => Navigator.maybePop(context),
          borderRadius: BorderRadius.circular(20),
          child: SizedBox(
            width: 28,
            height: 28,
            child: Center(
              child: Image.asset(
                'assets/icons/actions/back.png',
                width: 22,
                height: 22,
                fit: BoxFit.contain,
                color: ink,
                colorBlendMode: BlendMode.srcIn,
                errorBuilder: (_, _, _) =>
                    const Icon(Icons.arrow_back, size: 22, color: ink),
              ),
            ),
          ),
        ),

        const SizedBox(width: 17),

        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Mis mensajes', style: _text(20, weight: FontWeight.w600)),
              const SizedBox(height: 3),
              Text(
                'Palabras que elegiste para acompañarte.',
                style: _text(13, color: muted),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _createButton() => SizedBox(
    height: 46,
    child: FilledButton.icon(
      key: const ValueKey('messages_create'),
      onPressed: () => _edit(),
      icon: const Icon(Icons.add_rounded, size: 18),
      label: const Text('Crear mensaje'),
      style: FilledButton.styleFrom(
        backgroundColor: purple,
        foregroundColor: Colors.white,
        shape: const StadiumBorder(),
        textStyle: _text(14, weight: FontWeight.w600, color: Colors.white),
      ),
    ),
  );

  Widget _summary() {
    final n = items.where((m) => m.active).length;

    return Container(
      constraints: const BoxConstraints(minHeight: 110),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF7FC),
        image: const DecorationImage(
          image: AssetImage('assets/images/banners/message_banner.png'),
          fit: BoxFit.cover,
        ),
        border: Border.all(color: const Color(0xFFF8D5EA)),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: Color(0xFFF8E4F0),
              shape: BoxShape.circle,
            ),
            child: Image.asset(
              'assets/icons/decorative/heart.png',
              width: 26,
              height: 26,
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) =>
                  const Icon(Icons.favorite_border, size: 26, color: pink),
            ),
          ),

          const SizedBox(width: 12),

          Text(
            '$n',
            style: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 28,
              fontWeight: FontWeight.bold,
              color: pink,
            ),
          ),

          const SizedBox(width: 8),

          Expanded(
            child: Text(
              'mensajes activos',
              maxLines: 2,
              style: _text(14, color: muted),
            ),
          ),
        ],
      ),
    );
  }

  Widget _card(EunoraMessage m) => Container(
    constraints: const BoxConstraints(minHeight: 86),
    padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
    decoration: BoxDecoration(
      color: const Color(0xFFFFF7FC),
      border: Border.all(color: const Color(0xFFF8D5EA)),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Row(
      children: [
        Container(
          width: 38,
          height: 38,
          alignment: Alignment.center,
          decoration: const BoxDecoration(
            color: Color(0xFFF8E4F0),
            shape: BoxShape.circle,
          ),
          child: Image.asset(
            'assets/icons/decorative/heart.png',
            width: 22,
            height: 22,
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) =>
                const Icon(Icons.favorite_border, size: 22, color: pink),
          ),
        ),

        const SizedBox(width: 12),
        Expanded(
          child: Text(
            m.text,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: _text(
              14,
              weight: FontWeight.w600,
              color: const Color(0xFF2E446B),
            ),
          ),
        ),
        SizedBox(
          width: 72,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Switch(
                key: ValueKey('message_active_${m.id}'),
                value: m.active,
                activeTrackColor: const Color(0xFF8A78C7),
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                onChanged: (v) => _toggle(m, v),
              ),
              Text(
                m.active ? 'Activo' : 'Inactivo',
                style: _text(12, color: muted),
              ),
            ],
          ),
        ),
        SizedBox(
          width: 36,
          height: 40,
          child: IconButton(
            key: ValueKey('message_edit_${m.id}'),
            tooltip: 'Editar mensaje',
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
            onPressed: () => _edit(m),
            icon: const Icon(Icons.edit_outlined, size: 19, color: purple),
          ),
        ),
      ],
    ),
  );

  Widget _empty(String t, [VoidCallback? action]) => Padding(
    padding: const EdgeInsets.all(22),
    child: Column(
      children: [
        Text(
          t,
          textAlign: TextAlign.center,
          style: _text(14, color: muted),
        ),
        if (action != null)
          TextButton(onPressed: action, child: const Text('Reintentar')),
      ],
    ),
  );
}

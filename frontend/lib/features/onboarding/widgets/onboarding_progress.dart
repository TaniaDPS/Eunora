import 'package:flutter/material.dart';

/// Indicador compartido de las cinco etapas principales del onboarding.
///
/// Al abrir una etapa, la cápsula activa parte en el paso anterior y avanza
/// suavemente al actual. Así el progreso se entiende sin que toda la pantalla
/// tenga que entrar desde fuera.
class EunoraOnboardingProgress extends StatefulWidget {
  const EunoraOnboardingProgress({
    super.key,
    required this.currentStep,
    this.totalSteps = 5,
  }) : assert(currentStep > 0 && currentStep <= totalSteps);

  final int currentStep;
  final int totalSteps;

  @override
  State<EunoraOnboardingProgress> createState() =>
      _EunoraOnboardingProgressState();
}

class _EunoraOnboardingProgressState extends State<EunoraOnboardingProgress> {
  static const _active = Color(0xFF8A78C7);
  static const _inactive = Color(0xFFE3E5E8);

  late int _visibleStep;

  @override
  void initState() {
    super.initState();
    _visibleStep = widget.currentStep == 1 ? 1 : widget.currentStep - 1;
    _animateToCurrentStep();
  }

  @override
  void didUpdateWidget(covariant EunoraOnboardingProgress oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentStep != widget.currentStep) {
      _visibleStep = oldWidget.currentStep;
      _animateToCurrentStep();
    }
  }

  void _animateToCurrentStep() {
    if (_visibleStep == widget.currentStep) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() => _visibleStep = widget.currentStep);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Paso ${widget.currentStep} de ${widget.totalSteps}',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var step = 1; step <= widget.totalSteps; step++) ...[
            AnimatedContainer(
              key: ValueKey('onboarding-progress-step-$step'),
              duration: const Duration(milliseconds: 460),
              curve: Curves.easeInOutCubic,
              width: step == _visibleStep ? 20 : 7,
              height: 7,
              decoration: BoxDecoration(
                color: step == _visibleStep ? _active : _inactive,
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            if (step < widget.totalSteps) const SizedBox(width: 4),
          ],
        ],
      ),
    );
  }
}

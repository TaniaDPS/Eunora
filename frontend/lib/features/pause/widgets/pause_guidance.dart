import 'package:flutter/material.dart';

import '../../../core/theme/eunora_tokens.dart';
import '../models/pause_models.dart';

class PauseHelp extends StatelessWidget {
  const PauseHelp({super.key, required this.spec, required this.close});
  final PauseSpec spec;
  final VoidCallback close;

  String get purpose => switch (spec.kind) {
    PauseKind.breathing => 'Puede ayudarte a bajar la tensión cuando te sientes acelerado o inquieto.',
    PauseKind.meditation => 'Un espacio para dejar de exigirte resolver todo y relacionarte con tus pensamientos con más calma.',
    PauseKind.sensory => 'Puede ayudarte a salir de un bucle de pensamientos y sentirte más conectado con tu entorno.',
    PauseKind.mentalDump => 'Un espacio para soltar por escrito lo que te preocupa o abruma, sin tener que resolverlo ahora.',
    PauseKind.stretch => 'Puede ayudarte a aliviar la sensación de rigidez después de estar mucho tiempo sentado o en la misma postura.',
    PauseKind.walk => 'Puede ayudarte a despejarte cuando te sientes estancado o mentalmente cansado.',
    PauseKind.emotion => 'Reconocer lo que sientes puede ayudarte a comprender qué necesitas y tratarte con más amabilidad.',
    PauseKind.situation => 'Puede ayudarte a ver con más claridad algo que te afectó y encontrar una respuesta que te haga bien.',
    PauseKind.screenBreak => 'Un descanso de los estímulos del teléfono para aliviar la sensación de saturación.',
    PauseKind.environment => 'Cambiar de lugar puede ayudarte a interrumpir una rutina automática y retomar lo que estabas haciendo con otra disposición.',
  };

  List<String> get steps => switch (spec.kind) {
    PauseKind.breathing => [
      'Toca Iniciar y sigue el movimiento del círculo.',
      'Inhala durante 4 segundos, mantén el aire 2 y exhala durante 6. Repite a un ritmo cómodo.',
    ],
    PauseKind.meditation => [
      'Busca una postura cómoda y mantén los ojos abiertos para leer las indicaciones.',
      'Toca Iniciar. Observa tu respiración y sigue cada propuesta sin exigirte hacerlo perfecto.',
      'Puedes silenciar la música sin detener el ejercicio. Pausar detiene también el tiempo.',
      'Al consultar esta ayuda o salir de la app, el ejercicio se detiene. Toca Continuar para retomarla.',
    ],
    PauseKind.sensory => [
      'Encuentra 5 cosas que puedas ver y 4 que puedas tocar.',
      'Después, identifica 3 sonidos, 2 aromas y 1 sabor o sensación.',
      'Toca una opción por cada cosa que encuentres. Cuando completes el grupo, toca Continuar.',
    ],
    PauseKind.mentalDump => [
      'Escribe lo que tienes en mente, sin preocuparte por el orden.',
      'Al terminar, elige borrar el texto o guardarlo en este teléfono para retomarlo después.',
    ],
    PauseKind.stretch => [
      'Toca Iniciar y sigue el movimiento de la imagen sin forzar el cuerpo.',
      'Al terminar cada minuto, avanza al siguiente paso: hombros, cuello y espalda.',
    ],
    PauseKind.walk => [
      'Busca un lugar donde puedas caminar con seguridad e inicia el contador.',
      'Guarda el teléfono y siente cómo apoyas cada pie. Puedes detener el contador si lo necesitas.',
    ],
    PauseKind.emotion => [
      'Observa las sensaciones de tu cuerpo sin intentar cambiarlas.',
      'Lee las preguntas y ejemplos. No necesitas seleccionar ni escribir respuestas.',
      'Piensa qué necesitas ahora y finaliza cuando quieras. Puedes continuar aunque no sepas nombrar lo que sientes.',
    ],
    PauseKind.situation => [
      'Piensa en una situación concreta y describe qué pasó.',
      'Avanza por las preguntas para reconocer cómo te sentiste y qué puedes hacer ahora.',
    ],
    PauseKind.screenBreak => [
      'Lee los pasos y toca Iniciar antes de apartar el teléfono.',
      'Mira a lo lejos, suelta los hombros y deja descansar la vista mientras corre el contador.',
    ],
    PauseKind.environment => [
      'Elige un pequeño cambio: acércate a una ventana o ve a otro rincón.',
      'Toca Iniciar y date unos minutos para observar qué cambia a tu alrededor.',
    ],
  };

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      const ModalBarrier(dismissible: false, color: Colors.black54),
      SafeArea(
        child: Dialog(
          clipBehavior: Clip.antiAlias,
          child: DecoratedBox(
            decoration: BoxDecoration(
              image: DecorationImage(
                image: AssetImage(spec.backgroundAsset),
                fit: BoxFit.cover,
              ),
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: CircleAvatar(
                      radius: 27,
                      backgroundColor: spec.softColor,
                      child: Image.asset(spec.iconAsset, width: 31),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    spec.title,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      color: spec.color,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    purpose,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: EunoraTokens.textSecondary,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 22),
                  for (final (index, step) in steps.indexed)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          CircleAvatar(
                            radius: 13,
                            backgroundColor: spec.softColor,
                            child: Text(
                              '${index + 1}',
                              style: TextStyle(
                                color: spec.color,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(child: Text(step)),
                        ],
                      ),
                    ),
                  FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: spec.color),
                    onPressed: close,
                    child: const Text('Entendido'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ],
  );
}

class PauseCompletion extends StatelessWidget {
  const PauseCompletion({
    super.key,
    required this.choice,
    required this.select,
    required this.save,
    required this.skip,
  });
  final int? choice;
  final ValueChanged<int> select;
  final VoidCallback save, skip;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: DecoratedBox(
      decoration: const BoxDecoration(
        image: DecorationImage(
          image: AssetImage(
            'assets/images/backgrounds/06_botanical_background_onboarding_welcome.png',
          ),
          fit: BoxFit.fill,
        ),
      ),
      child: SizedBox.expand(
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(22),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Center(
                      child: CircleAvatar(
                        radius: 33,
                        backgroundColor: EunoraTokens.teal100,
                        child: Icon(
                          Icons.check_rounded,
                          color: EunoraTokens.teal700,
                          size: 38,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Pausa terminada',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.headlineSmall
                          ?.copyWith(
                            color: EunoraTokens.ink,
                            fontWeight: FontWeight.bold,
                            fontSize: 26,
                          ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Te tomaste un momento para ti.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 28),
                    Card(
                      elevation: 0,
                      margin: EdgeInsets.zero,
                      color: EunoraTokens.teal50,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(24),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 22,
                        ),
                        child: Column(
                          children: [
                            Text(
                              '¿Te resultó útil?',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const SizedBox(height: 10),
                            Wrap(
                              alignment: WrapAlignment.center,
                              spacing: 8,
                              children: [
                                for (final (value, label) in [
                                  (5, 'Sí'),
                                  (3, 'Más o menos'),
                                  (1, 'No'),
                                ])
                                  ChoiceChip(
                                    label: Text(label),
                                    showCheckmark: false,
                                    backgroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 8,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(16),
                                    ),
                                    side: BorderSide(
                                      color: EunoraTokens.teal700.withValues(
                                        alpha: .3,
                                      ),
                                    ),
                                    selectedColor: EunoraTokens.teal100,
                                    selected: choice == value,
                                    onSelected: (_) => select(value),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 22),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: EunoraTokens.brandTeal,
                        minimumSize: const Size.fromHeight(50),
                        textStyle: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      onPressed: choice == null ? null : save,
                      child: const Text('Guardar y salir'),
                    ),
                    TextButton(
                      onPressed: skip,
                      child: const Text('Omitir y salir'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

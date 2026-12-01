import '../../../core/theme/eunora_tokens.dart';
import '../models/pause_models.dart';

const pauseSpecs = <PauseSpec>[
  PauseSpec(
    kind: PauseKind.breathing,
    title: 'Respiración guiada',
    duration: '2 min',
    headline: 'Inhala lentamente',
    description: 'Por la nariz, sin apurarte',
    color: EunoraTokens.purple700,
    softColor: EunoraTokens.purple100,
    iconAsset: 'assets/icons/wellbeing/breathe.png',
    backgroundAsset:
        'assets/images/backgrounds/05_botanical_background_calm_down.png',
  ),
  PauseSpec(
    kind: PauseKind.meditation,
    title: 'Meditación breve',
    duration: '5 min',
    headline: 'Observa tu respiración',
    description: 'Deja pasar los pensamientos sin perseguirlos',
    color: EunoraTokens.purple700,
    softColor: EunoraTokens.purple100,
    iconAsset: 'assets/icons/wellbeing/meditation.png',
    backgroundAsset:
        'assets/images/backgrounds/05_botanical_background_calm_down.png',
  ),
  PauseSpec(
    kind: PauseKind.sensory,
    title: 'Pausa sensorial',
    duration: '3 min',
    headline: 'Vuelve al presente',
    description: 'Observa tu entorno sin apurarte.',
    color: EunoraTokens.teal700,
    softColor: EunoraTokens.teal100,
    iconAsset: 'assets/icons/wellbeing/sensory.png',
    backgroundAsset:
        'assets/images/backgrounds/05_botanical_background_clear.png',
  ),
  PauseSpec(
    kind: PauseKind.mentalDump,
    title: 'Descarga mental',
    duration: '3 min',
    headline: 'Suelta lo que tienes en mente',
    description: 'Escribe sin ordenar. Solo tú verás esto.',
    color: EunoraTokens.teal700,
    softColor: EunoraTokens.teal100,
    iconAsset: 'assets/icons/wellbeing/dump.png',
    backgroundAsset:
        'assets/images/backgrounds/05_botanical_background_clear.png',
  ),
  PauseSpec(
    kind: PauseKind.stretch,
    title: 'Estiramiento suave',
    duration: '3 min',
    headline: 'Suelta los hombros',
    description: 'Inhala, sube los hombros y suéltalos despacio al exhalar.',
    color: EunoraTokens.blue700,
    softColor: EunoraTokens.blue100,
    iconAsset: 'assets/icons/wellbeing/stretch.png',
    backgroundAsset:
        'assets/images/backgrounds/05_botanical_background_move.png',
  ),
  PauseSpec(
    kind: PauseKind.walk,
    title: 'Caminar conscientemente',
    duration: '10 min',
    headline: 'Siente cada paso',
    description: 'Nota el contacto de tus pies con el suelo y mira suavemente a tu alrededor.',
    color: EunoraTokens.blue700,
    softColor: EunoraTokens.blue100,
    iconAsset: 'assets/icons/wellbeing/walk.png',
    backgroundAsset:
        'assets/images/backgrounds/05_botanical_background_move.png',
  ),
  PauseSpec(
    kind: PauseKind.emotion,
    title: 'Identificar mi emoción',
    duration: '1 min',
    headline: '¿Dónde lo notas?',
    description: 'Puedes elegir una o varias zonas.',
    color: EunoraTokens.pink700,
    softColor: EunoraTokens.pink100,
    iconAsset: 'assets/icons/emotions/emotion.png',
    backgroundAsset:
        'assets/images/backgrounds/05_botanical_background_feel.png',
  ),
  PauseSpec(
    kind: PauseKind.situation,
    title: 'Entender la situación',
    duration: '3 min',
    headline: '¿Qué ocurrió?',
    description: 'Cuéntalo como si lo hubiera visto una cámara: solo lo que pasó, sin explicar por qué.',
    color: EunoraTokens.pink700,
    softColor: EunoraTokens.pink100,
    iconAsset: 'assets/icons/wellbeing/situation.png',
    backgroundAsset:
        'assets/images/backgrounds/05_botanical_background_feel.png',
  ),
  PauseSpec(
    kind: PauseKind.screenBreak,
    title: 'Pausa sin pantalla',
    duration: '5 min',
    headline: 'Aleja la mirada de la pantalla',
    description: 'Respira y vuelve cuando te sientas listo.',
    color: EunoraTokens.coral700,
    softColor: EunoraTokens.coral100,
    iconAsset: 'assets/icons/wellbeing/phone_pause.png',
    backgroundAsset:
        'assets/images/backgrounds/05_botanical_background_desconnect.png',
  ),
  PauseSpec(
    kind: PauseKind.environment,
    title: 'Cambiar de ambiente',
    duration: '5 min',
    headline: 'Prueba un cambio pequeño',
    description:
        'Moverte a otro espacio puede ayudar a cortar el piloto automático.',
    color: EunoraTokens.coral700,
    softColor: EunoraTokens.coral100,
    iconAsset: 'assets/icons/wellbeing/ambient.png',
    backgroundAsset:
        'assets/images/backgrounds/05_botanical_background_desconnect.png',
  ),
];

enum EunoraAccountMode { email, google, anonymous }

class EunoraOnboardingAccountResult {
  const EunoraOnboardingAccountResult({
    required this.mode,
    this.displayName,
    this.email,
  });

  final EunoraAccountMode mode;
  final String? displayName;
  final String? email;
}

/// Punto de integración para el futuro servicio OAuth del backend.
/// El servicio puede guardar sus tokens de forma segura y devolver únicamente
/// los datos que el onboarding necesita para continuar.
typedef EunoraGoogleSignInHandler =
    Future<EunoraOnboardingAccountResult?> Function();

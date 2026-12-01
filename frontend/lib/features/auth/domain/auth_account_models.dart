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

/// Integración con el servicio OAuth. Solo devuelve los datos de onboarding;
/// la credencial de Eunora se conserva en el almacén seguro de sesiones.
typedef EunoraGoogleSignInHandler =
    Future<EunoraOnboardingAccountResult?> Function();

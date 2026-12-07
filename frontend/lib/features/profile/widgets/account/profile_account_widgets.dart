part of '../../profile.dart';

class _AccountNameCard extends StatelessWidget {
  const _AccountNameCard({required this.name, required this.onEdit});

  final String name;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) => Container(
    height: 58,
    padding: const EdgeInsets.symmetric(horizontal: 12),
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: EunoraTokens.border),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Row(
      children: [
        CircleAvatar(
          radius: 20,
          backgroundColor: EunoraTokens.purple500,
          child: Text(
            name.isEmpty ? 'A' : name[0].toUpperCase(),
            style: EunoraTypography.bodyStyle.copyWith(
              color: Colors.white,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: EunoraTypography.bodyStyle.copyWith(
              color: EunoraTokens.ink,

              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        TextButton(onPressed: onEdit, child: const Text('Editar')),
      ],
    ),
  );
}

class _AccountContent extends StatelessWidget {
  const _AccountContent({
    required this.displayName,
    required this.hasAccount,
    required this.onEditName,
    required this.onCreateAccount,
    required this.onSignIn,
    required this.onSignOut,
    required this.onShowAccountInfo,
    this.accountEmail,
    this.onVerifyEmail,
    this.emailVerifiedLabel,
    this.emailStatusLoading = false,
    this.onRetryEmailStatus,
  });

  final String displayName;
  final bool hasAccount;
  final VoidCallback onEditName;
  final VoidCallback onCreateAccount;
  final VoidCallback onSignIn;
  final VoidCallback? onSignOut;
  final String? accountEmail;
  final VoidCallback? onVerifyEmail;
  final String? emailVerifiedLabel;
  final bool emailStatusLoading;
  final VoidCallback? onRetryEmailStatus;
  final VoidCallback onShowAccountInfo;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const _SectionTitle('Tu nombre en Eunora'),
      const SizedBox(height: 8),

      // Tarjeta del nombre.
      _AccountNameCard(name: displayName, onEdit: onEditName),

      const SizedBox(height: 18),

      // Tarjeta verde: estado de la cuenta.
      Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
        decoration: BoxDecoration(
          color: const Color(0xFFF0FCF8),
          border: Border.all(color: const Color(0xFF83D9C4)),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: const Color(0xFFC7F0E2),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.circle, size: 9, color: Color(0xFF61BE9E)),
                  const SizedBox(width: 6),
                  Text(
                    'Activo ahora',
                    style: EunoraTypography.captionStyle.copyWith(
                      color: const Color(0xFF19796F),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                CircleAvatar(
                  radius: 23,
                  backgroundColor: const Color(0xFFDDF8F1),
                  child: Image.asset(
                    'assets/icons/navigation/profile.png',
                    width: 28,
                    height: 28,
                    fit: BoxFit.contain,
                  ),
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        hasAccount
                            ? accountEmail == null
                                  ? 'Tu progreso está respaldado'
                                  : 'Tu cuenta está conectada'
                            : 'Estás usando Eunora sin cuenta',
                        style: EunoraTypography.bodyStyle.copyWith(
                          fontWeight: FontWeight.w600,
                          color: EunoraTokens.blue700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        hasAccount
                            ? accountEmail ??
                                  'La sesión está activa en modo demostración.'
                            : 'Tus registros autorizados se guardan en tu perfil.',
                        style: EunoraTypography.captionStyle.copyWith(
                          color: EunoraTokens.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (hasAccount &&
                accountEmail != null &&
                emailVerifiedLabel != null) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  const Icon(
                    Icons.check_circle_outline,
                    size: 18,
                    color: Color(0xFF19796F),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      emailVerifiedLabel!,
                      style: EunoraTypography.captionStyle.copyWith(
                        color: const Color(0xFF19796F),
                      ),
                    ),
                  ),
                ],
              ),
            ] else if (hasAccount &&
                accountEmail != null &&
                emailStatusLoading) ...[
              const SizedBox(height: 8),
              const Text(
                'Comprobando correo…',
                style: EunoraTypography.captionStyle,
              ),
            ] else if (hasAccount &&
                accountEmail != null &&
                onRetryEmailStatus != null) ...[
              TextButton(
                onPressed: onRetryEmailStatus,
                child: const Text('Reintentar comprobación del correo'),
              ),
            ] else if (hasAccount &&
                accountEmail != null &&
                onVerifyEmail != null) ...[
              const SizedBox(height: 8),
              TextButton(
                onPressed: onVerifyEmail,
                child: const Text('Verificar correo'),
              ),
            ],
          ],
        ),
      ),

      const SizedBox(height: 18),

      // Tarjeta morada: crear cuenta o iniciar sesión.
      if (!hasAccount)
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFFF8F5FF),
            border: Border.all(color: const Color(0xFFB9A8FF)),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Column(
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CircleAvatar(
                    radius: 23,
                    backgroundColor: Color(0xFFEEE8FF),
                    child: Image.asset(
                      'assets/icons/status/cloud.png',
                      width: 28,
                      height: 28,
                      color: Color(0xFF8C74D5),
                      fit: BoxFit.contain,
                    ),
                  ),
                  SizedBox(width: 13),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '¿Quieres respaldar tu progreso?',
                          style: EunoraTypography.bodyStyle.copyWith(
                            fontWeight: FontWeight.w600,
                            color: EunoraTokens.blue700,
                          ),
                        ),
                        SizedBox(height: 5),
                        Text(
                          'Crea una cuenta para conservar tus datos y acceder desde otros dispositivos.',
                          style: EunoraTypography.captionStyle.copyWith(
                            color: EunoraTokens.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 36,
                      child: FilledButton(
                        onPressed: onCreateAccount,
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF8C74D5),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18),
                          ),
                        ),
                        child: const Text(
                          'Crear cuenta',
                          style: EunoraTypography.captionStyle,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: SizedBox(
                      height: 36,
                      child: OutlinedButton(
                        onPressed: onSignIn,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF7862C5),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          side: const BorderSide(color: Color(0xFF9D87E7)),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18),
                          ),
                        ),
                        child: const Text(
                          'Iniciar sesión',
                          style: EunoraTypography.captionStyle,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),

      if (hasAccount) ...[
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: onSignOut,
          icon: const Icon(Icons.logout_rounded),
          label: Text(
            accountEmail == null
                ? 'Cerrar sesión de demostración'
                : 'Cerrar sesión',
          ),
        ),
      ],

      const SizedBox(height: 18),

      // Tarjeta azul: privacidad.
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: const Color(0xFFEDF7FC),
          border: Border.all(color: const Color(0xFF75B9DA)),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(
          children: [
            CircleAvatar(
              radius: 23,
              backgroundColor: Color(0xFFCBEAFF),
              child: Image.asset(
                'assets/icons/features/security.png',
                width: 28,
                height: 28,
                color: Color(0xFF449BC7),
                fit: BoxFit.contain,
              ),
            ),
            SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Privacidad primero',
                    style: EunoraTypography.bodyStyle.copyWith(
                      fontWeight: FontWeight.w600,
                      color: EunoraTokens.blue700,
                    ),
                  ),
                  SizedBox(height: 4),
                  Text(
                    hasAccount
                        ? 'Puedes recuperar los datos guardados en tu cuenta '
                              'al iniciar sesión en otro dispositivo. Los títulos '
                              'y notas locales permanecen en este teléfono.'
                        : 'Tu correo no es obligatorio. Puedes seguir usando '
                              'Eunora sin registrarte.',
                    style: EunoraTypography.captionStyle.copyWith(
                      color: EunoraTokens.muted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),

      const SizedBox(height: 14),

      // Enlace inferior sin borde redondeado.
      if (!hasAccount)
        InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onShowAccountInfo,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 8, vertical: 12),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '¿Qué cambia al crear una cuenta?',
                    style: EunoraTypography.captionStyle.copyWith(
                      color: Color(0xFF8C74D5),
                    ),
                  ),
                ),
                Icon(Icons.chevron_right, size: 18, color: Color(0xFF8C74D5)),
              ],
            ),
          ),
        ),
      const Divider(height: 1, color: Color(0xFFDCE6E5)),
    ],
  );
}

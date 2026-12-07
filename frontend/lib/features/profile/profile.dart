import 'dart:convert';

import 'package:flutter/material.dart';

import '../../core/theme/eunora_typography.dart';
import '../../core/theme/eunora_tokens.dart';
import '../../core/api/api_client.dart';
import '../../core/api/api_settings.dart';
import '../analytics/domain/analytics_report.dart';
import '../../core/usage/usage_capture_controller.dart';
import '../../core/reminders/local_reminders.dart';
import '../../core/reminders/reminder_plan.dart';
import '../../core/api/local_content.dart';
import '../../core/privacy/profile_privacy.dart';
import 'pages/profile_data_page.dart';
import '../auth/auth.dart';
import '../../shared/widgets/eunora_bottom_nav.dart';
import '../../core/reminders/notification_settings_return.dart';
import '../intentions/domain/intention_catalog.dart';
import '../../core/api/api_repositories.dart';
import '../intentions/pages/mi_intencion_page.dart';
import '../../shared/widgets/eunora_selection_page.dart';

// Configuración visual y valores temporales.
part 'constants/profile_assets.dart';
part 'data/profile_defaults.dart';

// Páginas.
part 'pages/profile_page.dart';
part 'pages/account_page.dart';
part 'pages/anonymous_session_page.dart';
part 'pages/privacy_page.dart';
part 'pages/data_page.dart';
part 'pages/notifications_page.dart';
part 'pages/focus_reminders_page.dart';
part 'pages/interventions_page.dart';

// Componentes compartidos.
part 'widgets/common/profile_layout.dart';
part 'widgets/common/profile_common_widgets.dart';

// Componentes exclusivos de cada área.
part 'widgets/account/profile_account_widgets.dart';
part 'widgets/overview/profile_overview_widgets.dart';
part 'widgets/privacy/profile_privacy_widgets.dart';
part 'widgets/preferences/profile_preference_widgets.dart';
part 'widgets/data/profile_data_widgets.dart';
part 'widgets/notifications/profile_notification_widgets.dart';
part 'widgets/focus_reminders/profile_focus_reminder_widgets.dart';
part 'widgets/privacy/profile_consent_row.dart';

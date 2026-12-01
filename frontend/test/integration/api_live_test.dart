import 'live_target.dart';

import 'dart:convert';

import 'package:eunora/core/api/api_agenda_store.dart';
import 'package:eunora/core/api/api_client.dart';
import 'package:eunora/core/api/api_repositories.dart';
import 'package:eunora/core/api/local_content.dart';
import 'package:eunora/core/privacy/profile_privacy.dart';
import 'package:eunora/features/agenda/agenda.dart';
import 'package:eunora/features/goals/domain/goals_data.dart';
import 'package:eunora/features/messages_interventions/domain/messages_interventions.dart';
import 'package:eunora/features/habits/domain/habit.dart';
import 'package:eunora/features/intentions/domain/intention_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/api_client_test.dart' show MemoryCredentials;

void main() {
  const enabled = bool.fromEnvironment('EUNORA_LIVE_API');
  test(
    'real account registration and login preserve the same API profile',
    () async {
      SharedPreferences.setMockInitialValues({});
      final credentials = MemoryCredentials();
      final transport = ApiTransport(baseUrl: await verifiedLiveTarget());
      final api = ApiClient(
        transport,
        AnonymousSessions(transport, credentials),
      );
      final privacy = ProfilePrivacy(api, eraseDevice: (_) async {});
      addTearDown(() async {
        try {
          if (privacy.receipt == null && credentials.value != null) {
            if (privacy.pending) {
              await privacy.retryDeletion();
            } else {
              await privacy.deleteProfile();
            }
            expect(
              privacy.receipt,
              isNotNull,
              reason: 'Synthetic profile cleanup must finish',
            );
          }
        } finally {
          transport.client.close();
          privacy.dispose();
        }
      });
      final email = 'eunora-test-${newClientId()}@example.invalid';
      final password = newClientId().replaceAll('-', '').substring(0, 24);
      await api.sessions.registerAccount(email, password);
      final owner = api.sessions.profileId;
      expect(owner, isNotNull);
      expect(api.sessions.accountEmail, email);
      final otherStore = MemoryCredentials();
      final otherTransport = ApiTransport(baseUrl: transport.baseUrl);
      addTearDown(otherTransport.client.close);
      final other = AnonymousSessions(otherTransport, otherStore);
      await other.loginAccount(email, password);
      expect(other.profileId, owner);
      expect(other.accountEmail, email);
      final restored = AnonymousSessions(otherTransport, otherStore);
      expect(await restored.restore(), isTrue);
      expect(restored.profileId, owner);
      await privacy.deleteProfile();
      expect(privacy.pending, isFalse);
      expect(privacy.receipt, isNotNull);
      final saved = jsonDecode(otherStore.value!) as Json;
      await expectLater(
        otherTransport.send('GET', 'auth/me', token: saved['token'] as String),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 401)),
      );
    },
    skip: !enabled,
  );
  test(
    'real Flutter repositories persist and recover data in the local API',
    () async {
      SharedPreferences.setMockInitialValues({});
      final credentials = MemoryCredentials();
      final transport = ApiTransport(baseUrl: await verifiedLiveTarget());
      final api = ApiClient(
        transport,
        AnonymousSessions(transport, credentials),
      );
      await api.sessions.connect();
      addTearDown(() async {
        await api.request('DELETE', 'profiles/me');
        await api.sessions.forgetDeletedProfile();
        transport.client.close();
      });
      final local = LocalContent(api);
      final intentions = ApiIntentionRepository(api, local);
      await intentions.saveSelection(
        const IntentionSelection(
          categoryId: 'enfoque',
          title: 'Un paso a la vez',
        ),
      );
      final intention = await intentions.loadSelection();
      expect(isServerId(intention!.resourceId!), isTrue);

      final goals = ApiGoalsRepository(api, local);
      await goals.saveGoal(
        const EunoraGoal(
          id: 'local-test-goal',
          title: 'Objetivo privado',
          category: GoalCategory.study,
          duration: GoalDuration.noDate,
          steps: [GoalStep(id: 'local-task', title: 'Tarea privada')],
        ),
      );
      final goal = (await goals.loadGoals()).single;
      expect(goal.title, 'Objetivo privado');
      expect(isServerId(goal.id), isTrue);
      await goals.setTaskCompleted(goal.id, goal.steps.single.id, true);
      expect((await goals.loadGoal(goal.id))!.steps.single.completed, isTrue);
      final rawGoal = await api.request('GET', 'goals/${goal.id}') as Json;
      expect(rawGoal.containsKey('title'), isFalse);

      final habits = ApiHabitRepository(api, local);
      await habits.saveHabit(
        Habit(
          id: 'local-test-habit',
          title: 'Hábito privado',
          category: 'Estudio',
          frequency: HabitFrequency.daily,
          targetPerWeek: 7,
          relatedGoalId: goal.id,
        ),
      );
      final habit = (await habits.loadHabits()).single;
      expect(habit.title, 'Hábito privado');
      expect(habit.relatedGoalId, goal.id);
      await habits.setCompleted(
        habitId: habit.id,
        date: DateTime.now(),
        completed: true,
      );
      expect(
        (await habits.loadHabits()).single.isCompletedOn(DateTime.now()),
        isTrue,
      );
      await habits.setCompleted(
        habitId: habit.id,
        date: DateTime.now(),
        completed: false,
      );
      expect(
        (await habits.loadHabits()).single.isCompletedOn(DateTime.now()),
        isFalse,
      );

      final messages = ApiMessagesRepository(api, local);
      await messages.saveMessage(
        EunoraMessage(
          id: 'local-test-message',
          text: 'Un paso a la vez',
          triggers: const {EunoraMessageTrigger.home},
          active: true,
          intentionId: intention.resourceId,
          goalId: goal.id,
        ),
      );
      final message = (await messages.loadMessages()).single;
      expect(message.intentionId, intention.resourceId);
      await messages.setMessageActive(messageId: message.id, active: false);
      expect((await messages.loadMessages()).single.active, isFalse);

      final agenda = ApiAgendaStore(api, local, goals: goals, habits: habits);
      final now = DateTime.now();
      final tomorrow = DateTime(now.year, now.month, now.day + 1);
      await agenda.loadDay(tomorrow);
      await agenda.add(
        AgendaItem(
          id: 'local-test-agenda',
          title: 'Actividad privada',
          subtitle: 'Estudio',
          kind: AgendaActivityKind.study,
          scheduledDate: tomorrow,
          time: const TimeOfDay(hour: 9, minute: 0),
          durationMinutes: 30,
        ),
      );
      final activity = agenda.items.singleWhere(
        (item) => item.source == AgendaSource.activity,
      );
      expect(activity.title, 'Actividad privada');
      final id = activity.id;
      expect(isServerId(id), isTrue);
      final preview = await agenda.preview({
        'date': localDate(tomorrow),
        'time_zone': 'America/Santiago',
        'movable_item_ids': [id],
        'window_start': '10:00:00',
        'window_end': '12:00:00',
      });
      expect(preview['status'], 'ready');
      final proposal = (preview['proposals'] as List).first as Json;
      await agenda.applyProposal(proposal);
      await agenda.load();
      expect(
        agenda.items.singleWhere((item) => item.id == id).time!.hour,
        greaterThanOrEqualTo(10),
      );
      await agenda.toggleCompleted(id);
      expect(
        agenda.items.singleWhere((item) => item.id == id).completed,
        isTrue,
      );
      await agenda.remove(id);
      expect(
        agenda.items.where((item) => item.source == AgendaSource.activity),
        isEmpty,
      );
      await goals.setTaskCompleted(goal.id, goal.steps.single.id, false);
      await agenda.loadDay(tomorrow);
      final task = agenda.items.singleWhere(
        (item) => item.source == AgendaSource.unplannedTask,
      );
      await agenda.update(
        task.copyWith(
          time: const TimeOfDay(hour: 13, minute: 0),
          durationMinutes: 30,
        ),
      );
      final taskPlanning = agenda.items.singleWhere(
        (item) => item.source == AgendaSource.goalTask,
      );
      final rawPlanning =
          await api.request('GET', 'agenda/items/${taskPlanning.id}') as Json;
      expect(rawPlanning['goal_task_id'], goal.steps.single.id);
      await agenda.toggleCompleted(taskPlanning.id);
      expect((await goals.loadGoal(goal.id))!.steps.single.completed, isTrue);
      expect((await goals.loadGoal(goal.id))!.isCompleted, isFalse);
      await agenda.toggleCompleted(taskPlanning.id);
      await agenda.remove(taskPlanning.id);
      expect(
        agenda.items.any(
          (item) =>
              item.source == AgendaSource.unplannedTask &&
              item.taskId == goal.steps.single.id,
        ),
        isTrue,
      );
      final backlogAgain = agenda.items.singleWhere(
        (item) => item.source == AgendaSource.unplannedTask,
      );
      await agenda.update(
        backlogAgain.copyWith(
          time: const TimeOfDay(hour: 14, minute: 0),
          durationMinutes: 30,
        ),
      );
      final plannedAgain = agenda.items.singleWhere(
        (item) => item.source == AgendaSource.goalTask,
      );
      expect(plannedAgain.id, isNot(taskPlanning.id));
      expect(plannedAgain.taskId, taskPlanning.taskId);
      await agenda.remove(plannedAgain.id);
      await agenda.loadDay(now);
      final habitProjection = agenda.items.singleWhere(
        (item) => item.habitId == habit.id,
      );
      await agenda.toggleCompleted(habitProjection.id);
      expect((await habits.loadHabits()).single.isCompletedOn(now), isTrue);

      final restored = AnonymousSessions(transport, credentials);
      await restored.connect();
      expect(restored.profileId, api.sessions.profileId);
      expect(
        (await ApiHomeRepository(
          api,
          local,
          intentions,
          agendaStore: agenda,
        ).loadToday()).currentIntention!.id,
        intention.resourceId,
      );
      await goals.deleteGoal(goal.id);
      expect(await goals.loadGoals(), isEmpty);
    },
    skip: !enabled
        ? 'Run explicitly with --dart-define=EUNORA_LIVE_API=true against development Docker.'
        : false,
  );
}

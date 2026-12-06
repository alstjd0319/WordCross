import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app/app.dart';
import 'core/app_config.dart';
import 'features/auth/auth_providers.dart';
import 'features/auth/auth_repository.dart';
import 'features/auth/fake_auth_repository.dart';
import 'features/auth/supabase_auth_repository.dart';
import 'features/play/attempt_repository.dart';
import 'features/play/fake_attempt_repository.dart';
import 'features/play/fake_puzzle_repository.dart';
import 'features/play/play_providers.dart';
import 'features/play/puzzle_repository.dart';
import 'features/play/supabase_attempt_repository.dart';
import 'features/play/supabase_puzzle_repository.dart';
import 'features/review/local_reminder_scheduler.dart';
import 'features/review/review_reminder.dart';
import 'features/review/study_providers.dart';
import 'features/review/study_repository.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final config = AppConfig.fromEnvironment();
  final AuthRepository auth;
  final PuzzleRepository puzzles;
  final AttemptRepository attempts;
  StudyRepository? study;
  if (config.hasSupabase) {
    await Supabase.initialize(url: config.supabaseUrl, publishableKey: config.supabasePublishableKey);
    final client = Supabase.instance.client;
    auth = SupabaseAuthRepository(client.auth, deleteAccountRpc: () => client.rpc<void>('delete_my_account'));
    puzzles = SupabasePuzzleRepository(client);
    attempts = SupabaseAttemptRepository(
      (function, params) => client.rpc<Object?>(function, params: params),
      rows: () => client.from('attempts').select('puzzle_id, status, started_at, finished_at, score, total_count'),
      deleteWrong: (wordId) => client.from('wrong_words').delete().eq('word_id', wordId),
    );
    // 복습 카드·통계 RPC와 복습 알림 설정(profiles 본인 행, RLS로 본인만 읽고 고침)
    String uid() => client.auth.currentUser?.id ?? '';
    study = SupabaseStudyRepository(
      (function, params) => client.rpc<Object?>(function, params: params),
      readProfile: () => client.from('profiles').select('notify_enabled, notify_time').eq('id', uid()).maybeSingle(),
      updateProfile: (values) => client.from('profiles').update(values).eq('id', uid()),
    );
  } else {
    auth = FakeAuthRepository();
    puzzles = FakePuzzleRepository();
    attempts = FakeAttemptRepository(puzzles);
  }

  // 복습 알림 (기기 알림). 알림을 눌러 앱이 켜졌는지도 여기서 알아낸다.
  final reminders = LocalReminderScheduler();
  unawaited(reminders.start());

  runApp(
    ProviderScope(
      overrides: [
        authRepositoryProvider.overrideWithValue(auth),
        puzzleRepositoryProvider.overrideWithValue(puzzles),
        attemptRepositoryProvider.overrideWithValue(attempts),
        localModeProvider.overrideWithValue(!config.hasSupabase),
        // 로컬 모드는 studyRepositoryProvider 가 로컬 풀이 저장소로 알아서 만든다.
        if (study != null) studyRepositoryProvider.overrideWithValue(study),
        reminderSchedulerProvider.overrideWithValue(reminders),
      ],
      child: const WordCrossApp(),
    ),
  );
}

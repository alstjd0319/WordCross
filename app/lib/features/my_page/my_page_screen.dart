import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/tab_entry.dart';
import '../../app/theme.dart';
import '../../shared/widgets.dart';
import '../auth/auth_providers.dart';
import '../auth/auth_repository.dart';
import '../auth/last_email.dart';
import '../auth/login_expired.dart';
import '../play/attempt_repository.dart';
import '../review/reminder_permission.dart';
import '../review/review_reminder.dart';
import '../review/study.dart';
import '../review/study_providers.dart';
import 'stats_section.dart';

/// Figma v3 5-1 마이페이지: 계정 정보, 학습 통계, 난이도별 현황(5주차), 복습 알림 설정(5주차),
/// 출처 및 라이선스, 로그아웃, 계정 삭제.
/// 시안의 고양이 도감·뽑기(5-2~5-4)는 기획서 범위 밖이라 넣지 않았다.
class MyPageScreen extends ConsumerStatefulWidget {
  const MyPageScreen({super.key});

  @override
  ConsumerState<MyPageScreen> createState() => _MyPageScreenState();
}

class _MyPageScreenState extends ConsumerState<MyPageScreen> {
  bool _deleting = false;
  String? _error;

  /// 다른 탭에 갔다가 마이페이지 탭을 다시 누르면 맨 위부터 보이게 한다(교수님 피드백).
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _deleteAccount() async {
    if (_deleting) return;
    setState(() => _error = null);
    final ok = await showV3Dialog<bool>(
      context,
      title: '계정을 삭제할까요?',
      message: '풀이 기록과 오답 노트가 모두 지워지고\n되돌릴 수 없어요.',
      cancelLabel: '취소',
      confirmLabel: '삭제',
      confirmValue: true,
      destructive: true,
    );
    if (ok != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _deleting = true);
    try {
      final lastEmail = ref.read(lastEmailStoreProvider);
      await ref.read(authRepositoryProvider).deleteAccount();
      unawaited(lastEmail.clear()); // 지운 계정의 이메일은 로그인 화면에 남기지 않는다 (기다리지 않음)
      // 세션이 지워지면 라우터가 로그인 화면으로 보낸다.
      messenger.showSnackBar(const SnackBar(content: Text('계정을 삭제했어요.')));
    } on AuthFailure catch (e) {
      if (!mounted) return;
      if (e.loginExpired) {
        await expireLogin(context, ref);
      } else {
        setState(() => _error = e.message);
      }
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final user = ref.watch(currentUserProvider).value;
    final name = user?.displayName ?? user?.email ?? '';
    ref.listen(tabEntriesProvider, (_, entry) {
      if (entry.$1 == MainTab.myPage && _scroll.hasClients) _scroll.jumpTo(0);
    });
    return Scaffold(
      body: SafeArea(
        child: ListView(
          controller: _scroll,
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          children: [
            Text('마이페이지', style: text.titleLarge),
            const SizedBox(height: 14),
            V3Card(
              child: Row(
                children: [
                  // 닉네임 첫 글자를 넣은 라벤더 상자
                  Container(
                    width: 48,
                    height: 48,
                    alignment: Alignment.center,
                    decoration: v3Box(color: V3Colors.lavender, radius: 12, shadow: false),
                    child: Text(name.isEmpty ? '?' : name.characters.first.toUpperCase(), style: text.titleLarge),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // 닉네임을 크게, 이메일을 작게. 닉네임이 없으면 이메일만.
                        Text(name, style: text.titleMedium, overflow: TextOverflow.ellipsis),
                        if (user?.displayName != null)
                          Text(
                            user!.email,
                            style: text.bodySmall!.copyWith(color: context.wcColors.textMuted),
                            overflow: TextOverflow.ellipsis,
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            const StatsSection(),
            const SizedBox(height: 18),
            Padding(
              padding: const EdgeInsets.only(left: 2, bottom: 8),
              child: Text('알림', style: V3Text.button.copyWith(fontSize: 17)),
            ),
            const _NotifyCard(),
            const SizedBox(height: 16),
            V3Card(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              child: Column(
                children: [
                  _MenuRow(label: '출처 및 라이선스', onTap: () => _showCredits(context)),
                  const Padding(padding: EdgeInsets.symmetric(horizontal: 12), child: DashedDivider()),
                  _MenuRow(
                    label: '로그아웃',
                    onTap: _deleting ? null : () => ref.read(authRepositoryProvider).signOut(),
                  ),
                  const Padding(padding: EdgeInsets.symmetric(horizontal: 12), child: DashedDivider()),
                  _MenuRow(
                    label: _deleting ? '삭제하는 중' : '계정 삭제',
                    color: AppColors.error,
                    onTap: _deleting ? null : _deleteAccount,
                  ),
                ],
              ),
            ),
            if (_error != null) ...[const SizedBox(height: 12), ErrorBox(_error!)],
            const SizedBox(height: 20),
            const Center(child: CatImage('loaf_cream', height: 44)),
          ],
        ),
      ),
    );
  }
}

/// 카드 안의 한 줄 메뉴: 이름과 오른쪽 화살표 (Figma v3 5-1 "출처 및 라이선스", "로그아웃").
class _MenuRow extends StatelessWidget {
  const _MenuRow({required this.label, required this.onTap, this.color = V3Colors.cocoa});

  final String label;
  final VoidCallback? onTap;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
          child: Row(
            children: [
              Expanded(child: Text(label, style: Theme.of(context).textTheme.labelLarge!.copyWith(color: color))),
              Icon(Icons.chevron_right, color: color),
            ],
          ),
        ),
      ),
    );
  }
}

/// 복습 알림 켜기·시간 (Figma v3 5-1 "알림", 기획서 4장: 하루 1회 이하, 기본 저녁 8시). 바꾸면 바로 저장한다.
class _NotifyCard extends ConsumerWidget {
  const _NotifyCard();

  Future<void> _save(BuildContext context, WidgetRef ref, NotifySettings next) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(notifySettingsProvider.notifier).save(next);
      // 알림을 켜거나 시간을 바꾸면 그때 기기 알림 권한을 묻는다 (앱을 켤 때는 묻지 않는다).
      if (next.enabled && context.mounted) await ensureReminderPermission(context, ref);
    } on AttemptFailure catch (e) {
      if (!context.mounted) return;
      if (e.error == AttemptError.notAuthenticated) return expireLogin(context, ref);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('알림 설정을 저장하지 못했어요. ${e.message}')));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(notifySettingsProvider);
    final s = settings.value ?? const NotifySettings();
    final ready = settings.hasValue;
    // 알림은 켰는데 기기 알림이 막혀 있으면 알림이 오지 않는다. 눌러서 허용하게 한다.
    final blocked = s.enabled && ref.watch(notificationsAllowedProvider).value == false;
    return V3Card(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 6, 4),
            child: Row(
              children: [
                Expanded(child: Text('복습 알림', style: Theme.of(context).textTheme.labelLarge)),
                Switch(
                  key: const ValueKey('notify-switch'),
                  value: s.enabled,
                  activeTrackColor: V3Colors.mint,
                  onChanged: ready ? (v) => _save(context, ref, s.copyWith(enabled: v)) : null,
                ),
              ],
            ),
          ),
          const Padding(padding: EdgeInsets.symmetric(horizontal: 12), child: DashedDivider()),
          Material(
            type: MaterialType.transparency,
            child: InkWell(
              key: const ValueKey('notify-time'),
              borderRadius: BorderRadius.circular(14),
              onTap: !ready || !s.enabled
                  ? null
                  : () async {
                      final picked = await showTimePicker(
                        context: context,
                        initialTime: TimeOfDay(hour: s.hour, minute: s.minute),
                        helpText: '복습 알림 시간',
                      );
                      if (picked == null || !context.mounted) return;
                      await _save(context, ref, s.copyWith(hour: picked.hour, minute: picked.minute));
                    },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                child: Row(
                  children: [
                    Expanded(child: Text('알림 시간', style: Theme.of(context).textTheme.labelLarge)),
                    Text(
                      s.timeLabel,
                      style: V3Text.button.copyWith(fontSize: 15, color: s.enabled ? V3Colors.cocoa : V3Colors.faint),
                    ),
                    Icon(Icons.chevron_right, color: s.enabled ? V3Colors.cocoa : V3Colors.faint),
                  ],
                ),
              ),
            ),
          ),
          if (blocked)
            Material(
              type: MaterialType.transparency,
              child: InkWell(
                key: const ValueKey('notify-blocked'),
                borderRadius: BorderRadius.circular(14),
                onTap: () => ensureReminderPermission(context, ref),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  child: Row(
                    children: [
                      const Icon(Icons.notifications_off_outlined, size: 18, color: AppColors.error),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          '기기 알림이 꺼져 있어 알림이 오지 않아요. 눌러서 허용하기',
                          style: V3Text.caption.copyWith(color: AppColors.error),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 출처 표기 (기획서 10장 "출처 표기", 앱 정보 화면). 앱이 쓰는 오픈소스 라이선스도 여기서 연다.
void _showCredits(BuildContext context) {
  const items = [
    ('단어 목록', 'TOEIC Service List, Business Service List, NGSL (Browne & Culligan, CC BY-SA 4.0)'),
    ('사전 데이터', 'Wiktionary (CC BY-SA)'),
    ('예문', 'Tatoeba (CC BY 2.0 FR), 일부는 팀이 직접 작성'),
    ('추가 학습 단어 선정 참고', 'ETS 토익 기출 보카 (단어 선정에만 사용, 내용은 싣지 않음)'),
    ('글꼴', 'Jua, Fredoka, Gowun Dodum (SIL Open Font License 1.1)'),
  ];
  showModalBottomSheet<void>(
    context: context,
    backgroundColor: V3Colors.cream,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheet) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          key: const ValueKey('credits'),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('출처 및 라이선스', style: V3Text.title.copyWith(fontSize: 20)),
            const SizedBox(height: 12),
            for (final (title, body) in items) ...[
              Text(title, style: V3Text.button.copyWith(fontSize: 14)),
              const SizedBox(height: 2),
              Text(body, style: V3Text.body.copyWith(fontSize: 14)),
              const SizedBox(height: 10),
            ],
            TextButton(
              onPressed: () => showLicensePage(context: sheet, applicationName: 'WordCross'),
              child: const Text('앱이 쓰는 오픈소스 라이선스 보기'),
            ),
          ],
        ),
      ),
    ),
  );
}

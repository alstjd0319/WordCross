import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme.dart';
import '../../core/validators.dart';
import '../../shared/widgets.dart';
import 'auth_providers.dart';
import 'auth_repository.dart';
import 'last_email.dart';
import 'wordcross_logo.dart';

/// Figma 1-1 로그인.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    // 로그아웃 뒤에는 마지막으로 로그인한 이메일을 미리 채운다.
    ref.read(lastEmailStoreProvider).read().then((email) {
      if (mounted && email != null && _email.text.isEmpty) _email.text = email;
    });
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting) return;
    setState(() => _error = null);
    if (!_formKey.currentState!.validate()) return;
    setState(() => _submitting = true);
    try {
      // 로그인하면 라우터가 이 화면을 바로 닫을 수 있어 저장소를 먼저 잡아 둔다.
      final lastEmail = ref.read(lastEmailStoreProvider);
      final email = _email.text;
      await ref.read(authRepositoryProvider).signIn(email: email, password: _password.text);
      unawaited(lastEmail.save(email)); // 기기 저장은 기다리지 않는다
      // 성공하면 라우터가 인증 상태 변화를 받아 홈으로 보낸다.
    } on AuthFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = context.wcColors.textMuted;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Form(
                key: _formKey,
                child: AutofillGroup(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Center(child: WordCrossLogo()),
                      const SizedBox(height: 14),
                      Text('WordCross', style: text.displaySmall, textAlign: TextAlign.center),
                      const SizedBox(height: 2),
                      Text('십자말풀이로 익히는 토익 단어', style: text.bodyLarge!.copyWith(color: muted), textAlign: TextAlign.center),
                      const SizedBox(height: 28),
                      LabeledField(
                        label: '이메일',
                        hint: 'example@email.com',
                        controller: _email,
                        validator: Validators.email,
                        keyboardType: TextInputType.emailAddress,
                        textInputAction: TextInputAction.next,
                        autofillHints: const [AutofillHints.email],
                      ),
                      const SizedBox(height: 14),
                      LabeledField(
                        label: '비밀번호',
                        controller: _password,
                        validator: Validators.loginPassword,
                        obscure: true,
                        textInputAction: TextInputAction.done,
                        autofillHints: const [AutofillHints.password],
                        onSubmitted: (_) => _submit(),
                      ),
                      if (_error != null) ...[const SizedBox(height: 14), ErrorBox(_error!)],
                      const SizedBox(height: 22),
                      PrimaryButton(
                        onPressed: _submitting ? null : _submit,
                        child: _submitting ? const ButtonSpinner() : const Text('로그인'),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text('계정이 없나요?', style: text.bodyLarge!.copyWith(color: muted)),
                          TextButton(
                            onPressed: _submitting ? null : () => context.push(Routes.signup),
                            child: const Text('회원가입'),
                          ),
                        ],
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
}

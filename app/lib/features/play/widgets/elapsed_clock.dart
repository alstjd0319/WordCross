import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../app/theme.dart';
import '../attempt.dart';

/// 풀이 화면 위쪽, 제출 버튼 옆의 지난 시간 (예: 4:12).
///
/// 서버 기록의 시작 시각([since])부터 센다. 그래서 나갔다가 이어 풀어도 이어지고,
/// 결과 화면의 소요 시간(중간에 멈춘 시간 포함)과 같은 기준이다.
class ElapsedClock extends StatefulWidget {
  const ElapsedClock({super.key, this.since, this.clock = DateTime.now});

  static const valueKey = ValueKey('play-clock');

  /// 풀이를 시작한 시각. 모르면 화면을 연 때부터 센다.
  final DateTime? since;

  /// 테스트에서 지금 시각을 고정한다.
  final DateTime Function() clock;

  @override
  State<ElapsedClock> createState() => _ElapsedClockState();
}

class _ElapsedClockState extends State<ElapsedClock> {
  late final DateTime _opened = widget.clock();
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final seconds = widget
        .clock()
        .difference(widget.since ?? _opened)
        .inSeconds;
    // 기기 시계가 서버보다 늦으면 음수가 나올 수 있다.
    final label = clockLabel(seconds < 0 ? 0 : seconds);
    // 큰 글자 설정에서도 제목 자리를 다 차지하지 않게 1.2배까지만 키운다.
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.2,
      child: Semantics(
        label: '지난 시간 $label',
        excludeSemantics: true,
        child: Container(
          key: ElapsedClock.valueKey,
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          alignment: Alignment.center,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.timer_outlined, size: 18, color: V3Colors.cocoa),
              const SizedBox(width: 3),
              Text(
                label,
                key: const ValueKey('play-clock-text'),
                style: V3Text.word(
                  16,
                ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

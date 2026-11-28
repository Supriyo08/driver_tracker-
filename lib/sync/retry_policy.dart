import 'dart:math';

/// Exponential backoff with an upper bound and optional jitter.
///
/// attempt 1 -> base, 2 -> 2x base, 3 -> 4x base ... capped at [maxDelay].
/// Jitter spreads retries out so a fleet of drivers coming back online at the
/// same time (e.g. leaving a tunnel, a cell outage ending) does not hit the
/// backend in lockstep.
class RetryPolicy {
  RetryPolicy({
    this.baseDelay = const Duration(seconds: 2),
    this.maxDelay = const Duration(minutes: 5),
    this.jitterFraction = 0.2,
    Random? random,
  }) : _random = random ?? Random();

  final Duration baseDelay;
  final Duration maxDelay;

  /// 0.2 means the delay varies by up to +/-20%.
  final double jitterFraction;
  final Random _random;

  Duration delayFor(int attempt) {
    assert(attempt >= 1, 'attempt is 1-based');
    final exponential =
        baseDelay.inMilliseconds * pow(2, min(attempt - 1, 20)).toDouble();
    final capped = min(exponential, maxDelay.inMilliseconds.toDouble());
    final jitter = capped * jitterFraction * (_random.nextDouble() * 2 - 1);
    final ms = (capped + jitter).round().clamp(0, maxDelay.inMilliseconds);
    return Duration(milliseconds: ms);
  }
}

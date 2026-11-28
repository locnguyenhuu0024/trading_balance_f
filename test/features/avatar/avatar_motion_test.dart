import 'package:flutter_test/flutter_test.dart';
import 'package:trading_balance_f/features/avatar/domain/avatar_motion.dart';

void main() {
  test('RED-162 absent and unknown motion levels default to moderate', () {
    for (final value in [null, '', 'unknown']) {
      expect(AvatarMotionLevel.fromWire(value), AvatarMotionLevel.moderate);
    }
  });

  test('GREEN-162 motion levels round trip with the approved wire names', () {
    expect(AvatarMotionLevel.values.map((level) => level.wireName), [
      'still',
      'moderate',
      'lively',
    ]);
    for (final level in AvatarMotionLevel.values) {
      expect(AvatarMotionLevel.fromWire(level.wireName), level);
    }
  });
}

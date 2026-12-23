import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:trading_balance_f/features/avatar/domain/avatar_body.dart';

void main() {
  test('body codec filters models, types and defaults and clamps numbers', () {
    final bodies = decodeAvatarBodies(
      '{"donut-chan":{"build":1,"legs":900,"arms":"91","head":114.6},'
      '"pixiv-sample":{"arms":100},"unknown":{"arms":92}}',
    );
    expect(bodies.keys, ['donut-chan']);
    expect(bodies['donut-chan']!.toJson(), {
      'build': 85,
      'legs': 112,
      'arms': 100,
      'shoulders': 100,
      'head': 115,
    });
    expect(decodeAvatarBodies(encodeAvatarBodies(bodies)), bodies);
    expect(
      jsonDecode(
        encodeAvatarBodies({
          ...bodies,
          'unknown': bodies.values.single,
          'pixiv-sample': AvatarBody.defaults,
        }),
      ),
      {'donut-chan': bodies.values.single.toJson()},
    );
    for (final malformed in [null, 'bad', 'null', '[]', '{"donut-chan":1}']) {
      expect(decodeAvatarBodies(malformed), isEmpty);
    }
  });

  test('presets have five in-range values and value equality', () {
    expect(avatarBodyPresets.length, 5);
    for (final body in avatarBodyPresets.values) {
      for (final part in AvatarBodyPart.values) {
        expect(body[part], inInclusiveRange(part.min, part.max));
      }
      final rebuilt = AvatarBodyPart.values.fold(
        AvatarBody.defaults,
        (value, part) => value.withPart(part, body[part]),
      );
      expect(rebuilt, body);
      expect(rebuilt.hashCode, body.hashCode);
    }
  });
}

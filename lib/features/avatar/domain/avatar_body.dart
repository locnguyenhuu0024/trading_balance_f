import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'avatar_model.dart';

enum AvatarBodyPart {
  build('Vóc dáng', 85, 120),
  legs('Chân', 88, 112),
  arms('Tay', 90, 112),
  shoulders('Vai', 90, 115),
  head('Đầu', 85, 115);

  const AvatarBodyPart(this.label, this.min, this.max);

  final String label;
  final int min;
  final int max;
}

class AvatarBody {
  const AvatarBody._(this._parts);

  static const defaults = AvatarBody._({});

  final Map<AvatarBodyPart, int> _parts;

  int operator [](AvatarBodyPart part) => _parts[part] ?? 100;

  AvatarBody withPart(AvatarBodyPart part, int percent) {
    final value = percent.clamp(part.min, part.max).toInt();
    if (value == this[part]) return this;
    final parts = {..._parts};
    if (value == 100) {
      parts.remove(part);
    } else {
      parts[part] = value;
    }
    return AvatarBody._(Map.unmodifiable(parts));
  }

  Map<String, int> toJson() => {
    for (final part in AvatarBodyPart.values) part.name: this[part],
  };

  @override
  bool operator ==(Object other) =>
      other is AvatarBody &&
      AvatarBodyPart.values.every((part) => this[part] == other[part]);

  @override
  int get hashCode =>
      Object.hashAll(AvatarBodyPart.values.map((part) => this[part]));
}

const avatarBodyPresets = {
  'Mặc định': AvatarBody.defaults,
  'Thon': AvatarBody._({AvatarBodyPart.build: 90, AvatarBodyPart.legs: 104}),
  'Đầy đặn': AvatarBody._({AvatarBodyPart.build: 115}),
  'Chân dài': AvatarBody._({AvatarBodyPart.legs: 110, AvatarBodyPart.head: 95}),
  'Chibi': AvatarBody._({
    AvatarBodyPart.legs: 88,
    AvatarBodyPart.arms: 92,
    AvatarBodyPart.shoulders: 92,
    AvatarBodyPart.head: 115,
  }),
};

Map<String, AvatarBody> decodeAvatarBodies(String? json) {
  if (json == null) return const {};
  final Object? decoded;
  try {
    decoded = jsonDecode(json);
  } on FormatException {
    return const {};
  }
  if (decoded is! Map<String, dynamic>) return const {};

  final bodies = <String, AvatarBody>{};
  for (final model in avatarModels) {
    final values = decoded[model.id];
    if (values is! Map<String, dynamic>) continue;
    var body = AvatarBody.defaults;
    for (final part in AvatarBodyPart.values) {
      final value = values[part.name];
      if (value is num) {
        body = body.withPart(part, value.clamp(part.min, part.max).round());
      }
    }
    if (body != AvatarBody.defaults) bodies[model.id] = body;
  }
  return Map.unmodifiable(bodies);
}

String encodeAvatarBodies(Map<String, AvatarBody> bodies) => jsonEncode({
  for (final model in avatarModels)
    if (bodies[model.id] case final AvatarBody body
        when body != AvatarBody.defaults)
      model.id: body.toJson(),
});

final avatarBodiesProvider = StateProvider<Map<String, AvatarBody>>(
  (ref) => const {},
);

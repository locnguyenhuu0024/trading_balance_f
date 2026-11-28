import 'package:flutter_riverpod/flutter_riverpod.dart';

enum AvatarMotionLevel {
  still('still', 'Tĩnh'),
  moderate('moderate', 'Vừa phải'),
  lively('lively', 'Sôi động');

  const AvatarMotionLevel(this.wireName, this.label);

  final String wireName;
  final String label;

  static AvatarMotionLevel fromWire(String? value) => values.firstWhere(
    (level) => level.wireName == value,
    orElse: () => moderate,
  );
}

const avatarTryClips = [
  ('dance', 'Nhảy'),
  ('cheer', 'Cổ vũ'),
  ('wave', 'Vẫy tay'),
  ('clap', 'Vỗ tay'),
];

final avatarMotionLevelProvider = StateProvider<AvatarMotionLevel>(
  (ref) => AvatarMotionLevel.moderate,
);

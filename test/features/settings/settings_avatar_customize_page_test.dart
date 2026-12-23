import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_colorpicker/flutter_colorpicker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trading_balance_f/core/security/secure_storage_helper.dart';
import 'package:trading_balance_f/features/avatar/domain/avatar_body.dart';
import 'package:trading_balance_f/features/avatar/domain/avatar_colors.dart';
import 'package:trading_balance_f/features/avatar/domain/avatar_display.dart';
import 'package:trading_balance_f/features/avatar/domain/avatar_mood.dart';
import 'package:trading_balance_f/features/avatar/domain/avatar_motion.dart';
import 'package:trading_balance_f/features/avatar/domain/avatar_outfit.dart';
import 'package:trading_balance_f/features/avatar/presentation/avatar_renderer.dart';
import 'package:trading_balance_f/features/settings/presentation/settings_avatar_customize_page.dart';

import '../avatar/floating_avatar_test.dart'
    show FakeAvatarRenderer, avatarFakeKey;

const _red = Color(0xffad1020);
const _green = Color(0xff228833);
const _blue = Color(0xff224499);
const _pixiv = 'pixiv-sample';
const _donut = 'donut-chan';
const _dress = 'donut-chan:outfit';
const _shoes = 'donut-chan:shoes';
final _savedHair = AvatarColors.empty.withPart(AvatarPart.hair, _blue);
final _otherModel = AvatarColors.empty.withPart(AvatarPart.accessory, _green);

final _tryMotion = find.byKey(const Key('customize-try-motion'));

void main() {
  testWidgets('GREEN-162 tries each clip in order without a dirty change', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final fixture = await _open(tester, motionLevel: AvatarMotionLevel.still);
    final renderer = fixture.renderer;
    renderer.emit(const AvatarModelLoaded());
    await tester.pumpAndSettle();
    expect(renderer.motionLevels, [AvatarMotionLevel.still]);
    expect(tester.getSize(_tryMotion).height, greaterThanOrEqualTo(48));
    expect(
      tester.getBottomLeft(find.byKey(avatarFakeKey)).dy,
      lessThanOrEqualTo(tester.getTopLeft(_tryMotion).dy),
    );
    expect(
      tester.getBottomLeft(_tryMotion).dy,
      lessThanOrEqualTo(tester.getTopLeft(find.byType(TabBar)).dy),
    );

    for (final (label, id) in [
      ('Nhảy', 'dance'),
      ('Cổ vũ', 'cheer'),
      ('Vẫy tay', 'wave'),
      ('Vỗ tay', 'clap'),
      ('Nhảy', 'dance'),
    ]) {
      expect(find.bySemanticsLabel('Thử điệu nhảy: $label'), findsOneWidget);
      await tester.tap(_tryMotion);
      await tester.pumpAndSettle();
      expect(renderer.playedMotions.last, id);
    }
    expect(renderer.playedMotions, ['dance', 'cheer', 'wave', 'clap', 'dance']);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Open'), findsOneWidget);
    expect(fixture.storage.writes, isEmpty);
    semantics.dispose();
  });

  testWidgets('GREEN-162 disables try under reduced motion on Donut-Chan', (
    tester,
  ) async {
    final fixture = await _open(tester, modelId: _donut, reducedMotion: true);
    expect(find.byType(TabBar), findsOneWidget);
    expect(find.widgetWithText(Tab, 'Màu sắc'), findsOneWidget);
    expect(find.widgetWithText(Tab, 'Cơ thể'), findsOneWidget);
    expect(find.widgetWithText(Tab, 'Phối đồ'), findsNothing);
    expect(tester.widget<FilledButton>(_tryMotion).onPressed, isNull);
    expect(
      tester.getBottomLeft(_tryMotion).dy,
      lessThanOrEqualTo(tester.getTopLeft(find.byType(HueRingPicker)).dy),
    );
    expect(fixture.renderer.playedMotions, isEmpty);
  });

  testWidgets('GREEN-158 preview follows framing and ignores home scale', (
    tester,
  ) async {
    final fixture = await _open(tester);
    final preview = find.byKey(avatarFakeKey);
    expect(tester.getSize(preview), const Size(150, 300));
    expect(fixture.renderer.framings, [AvatarFraming.full]);

    fixture.container.read(avatarScalePercentProvider.notifier).state = 160;
    await tester.pump();
    expect(tester.getSize(preview), const Size(150, 300));

    fixture.container.read(avatarFramingProvider.notifier).state =
        AvatarFraming.half;
    await tester.pump();
    final half = tester.getSize(preview);
    expect(half.height, 240);
    expect(half.aspectRatio, closeTo(160 / 220, 0.001));
    expect(fixture.renderer.framings, [AvatarFraming.full, AvatarFraming.half]);
  });

  testWidgets('GREEN-169 Donut-Chan has only colour and body tabs', (
    tester,
  ) async {
    await _open(tester, modelId: _donut);
    expect(find.byType(TabBar), findsOneWidget);
    expect(find.widgetWithText(Tab, 'Màu sắc'), findsOneWidget);
    expect(find.widgetWithText(Tab, 'Cơ thể'), findsOneWidget);
    expect(find.widgetWithText(Tab, 'Phối đồ'), findsNothing);
    expect(find.byType(HueRingPicker), findsOneWidget);
  });

  testWidgets(
    'GREEN-156 equipping a dress changes the preview and colour parts',
    (tester) async {
      final fixture = await _open(tester);
      final semantics = tester.ensureSemantics();
      expect(find.text('Áo'), findsOneWidget);
      expect(find.text('Quần/Váy'), findsOneWidget);
      await _tapText(tester, 'Áo');

      await _tapText(tester, 'Phối đồ');
      expect(find.byType(TabBarView), findsNothing);
      expect(find.bySemanticsLabel('Trang phục: Đồ gốc'), findsOneWidget);
      expect(
        find.bySemanticsLabel('Trang phục: Váy Donut-Chan'),
        findsOneWidget,
      );
      await _tapText(tester, 'Váy Donut-Chan');
      expect(fixture.renderer.outfits, [
        <String>[],
        [_dress],
      ]);
      await _tapText(tester, 'Màu sắc');

      expect(find.text('Áo'), findsNothing);
      expect(find.text('Quần/Váy'), findsNothing);
      expect(find.text('Váy'), findsOneWidget);
      expect(find.text('Nơ & huy hiệu'), findsOneWidget);
      final hairChip = tester.widget<ChoiceChip>(
        find.widgetWithText(ChoiceChip, 'Tóc'),
      );
      expect(hairChip.selected, isTrue);
      await _tapText(tester, 'Váy');
      expect(
        tester.widget<HueRingPicker>(find.byType(HueRingPicker)).pickerColor,
        const Color(0xfff7bdc0),
      );
      semantics.dispose();
    },
  );

  testWidgets('GREEN-156 one save persists the outfit and borrowed colour', (
    tester,
  ) async {
    final fixture = await _open(
      tester,
      pixivColors: _savedHair.withPart(AvatarPart.top, _green),
    );
    await _tapText(tester, 'Phối đồ');
    await _tapText(tester, 'Váy Donut-Chan');
    await _tapText(tester, 'Màu sắc');
    await _tapText(tester, 'Váy');
    await _changeColor(tester, _red);
    await tester.tap(find.text('Lưu'));
    await tester.pump();

    expect(fixture.storage.writes, ['outfits', 'colors']);
    final outfits = decodeAvatarOutfits(fixture.storage.outfitJson);
    expect(outfits, {
      _pixiv: [_dress],
    });
    final expected = _savedHair.withPart(AvatarPart.dress, _red);
    expect(
      decodeAvatarColorsWithOutfits(
        fixture.storage.writtenJson,
        outfits,
      )[_pixiv],
      expected,
    );
    expect(fixture.container.read(avatarColorsProvider)[_pixiv], expected);
    expect(fixture.container.read(avatarOutfitsProvider), outfits);

    fixture.storage.pending.complete();
    await tester.pumpAndSettle();
    expect(find.byType(SettingsAvatarCustomizePage), findsNothing);
  });

  for (final failOutfits in [true, false]) {
    testWidgets(
      'RED-156 ${failOutfits ? 'outfit' : 'colour'} write failure rolls back both providers',
      (tester) async {
        final fixture = await _open(
          tester,
          outfits: const {
            _pixiv: [_shoes],
          },
          failOutfits: failOutfits,
        );
        await _tapText(tester, 'Phối đồ');
        await _tapText(tester, 'Váy Donut-Chan');
        await _tapText(tester, 'Màu sắc');
        await _changeColor(tester, _red);
        await tester.tap(find.text('Lưu'));
        await tester.pump();
        if (!failOutfits) {
          expect(fixture.container.read(avatarOutfitsProvider)[_pixiv], [
            _shoes,
            _dress,
          ]);
          expect(
            fixture.container.read(
              avatarColorsProvider,
            )[_pixiv]?[AvatarPart.hair],
            _red,
          );
          fixture.storage.pending.completeError(StateError('write failed'));
        }
        await tester.pumpAndSettle();

        expect(fixture.container.read(avatarOutfitsProvider), {
          _pixiv: [_shoes],
        });
        expect(fixture.container.read(avatarColorsProvider), {
          _pixiv: _savedHair,
          _donut: _otherModel,
        });
        expect(
          fixture.storage.writes,
          failOutfits ? ['outfits'] : ['outfits', 'colors', 'outfits'],
        );
        if (!failOutfits) {
          expect(decodeAvatarOutfits(fixture.storage.outfitJson), {
            _pixiv: [_shoes],
          });
        }
        expect(find.text('Không lưu được cài đặt'), findsOneWidget);
        expect(find.byType(SettingsAvatarCustomizePage), findsOneWidget);
      },
    );
  }

  testWidgets('RED-156 an outfit-only draft triggers the discard dialog', (
    tester,
  ) async {
    final fixture = await _open(tester);
    await _tapText(tester, 'Phối đồ');
    await _tapText(tester, 'Váy Donut-Chan');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Bỏ thay đổi?'), findsOneWidget);
    await _tapText(tester, 'Bỏ thay đổi');
    expect(find.byType(SettingsAvatarCustomizePage), findsNothing);
    expect(fixture.storage.writes, isEmpty);
  });

  testWidgets(
    'GREEN-156 resetting colours preserves outfit until confirmed clear',
    (tester) async {
      final fixture = await _open(
        tester,
        outfits: const {
          _pixiv: [_dress],
        },
      );
      await _tapText(tester, 'Khôi phục mặc định');
      await _tapText(tester, 'Khôi phục');
      expect(fixture.renderer.colors.last, AvatarColors.empty);
      expect(fixture.renderer.outfits, [
        [_dress],
      ]);
      expect(find.text('Váy'), findsOneWidget);

      await _tapText(tester, 'Phối đồ');
      await _tapText(tester, 'Bỏ phối đồ');
      expect(find.text('Bỏ phối đồ?'), findsOneWidget);
      await _tapText(tester, 'Hủy');
      expect(fixture.renderer.outfits, [
        [_dress],
      ]);
      await _tapText(tester, 'Bỏ phối đồ');
      await tester.tap(find.widgetWithText(TextButton, 'Bỏ phối đồ'));
      await tester.pumpAndSettle();
      expect(fixture.renderer.outfits, [
        [_dress],
        <String>[],
      ]);
      expect(fixture.renderer.colors.last, AvatarColors.empty);
    },
  );

  testWidgets('RED-154 the unset Donut-Chan picker starts at original hair', (
    tester,
  ) async {
    await _open(tester, modelId: _donut);
    expect(
      tester.widget<HueRingPicker>(find.byType(HueRingPicker)).pickerColor,
      const Color(0xffc4b68b),
    );
  });

  testWidgets(
    'GREEN-154 Donut-Chan shows ordered parts and original swatches',
    (tester) async {
      final semantics = tester.ensureSemantics();
      await _open(tester, modelId: _donut, donutColors: AvatarColors.empty);

      final chips = tester.widgetList<ChoiceChip>(find.byType(ChoiceChip));
      expect(
        chips.map(
          (chip) => ((chip.label as ExcludeSemantics).child! as Text).data,
        ),
        [
          'Tóc',
          'Mắt',
          'Váy',
          'Nơ & huy hiệu',
          'Tất',
          'Giày',
          'Miếng dán',
          'Phụ kiện',
        ],
      );
      expect(
        chips.map((chip) {
          final swatch = chip.avatar! as DecoratedBox;
          return (swatch.decoration as BoxDecoration).color;
        }),
        const [
          Color(0xffc4b68b),
          Color(0xff415130),
          Color(0xfff7bdc0),
          Color(0xfff8a5b0),
          Color(0xfff5b4bd),
          Color(0xfff0bec4),
          Color(0xffd6cac6),
          Color(0xffe5d9b6),
        ],
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('Màu Váy')).value,
        'Mặc định',
      );

      await _tapText(tester, 'Váy');
      expect(
        tester.widget<HueRingPicker>(find.byType(HueRingPicker)).pickerColor,
        const Color(0xfff7bdc0),
      );
      semantics.dispose();
    },
  );

  testWidgets('RED-152 Pixiv part chips exclude accessories', (tester) async {
    await _open(tester);
    expect(find.text('Tùy chỉnh Pixiv Sample'), findsOneWidget);
    expect(find.byType(ChoiceChip), findsNWidgets(5));
    expect(find.text('Phụ kiện'), findsNothing);
  });

  testWidgets('RED-152 save failure rolls back and keeps the draft', (
    tester,
  ) async {
    final fixture = await _open(tester);
    await _changeColor(tester, _red);
    await tester.tap(find.text('Lưu'));
    await tester.pump();

    expect(
      fixture.container.read(avatarColorsProvider)[_pixiv]![AvatarPart.hair],
      _red,
    );

    fixture.storage.pending.completeError(StateError('write failed'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(fixture.container.read(avatarColorsProvider), {
      _pixiv: _savedHair,
      _donut: _otherModel,
    });
    expect(find.text('Không lưu được cài đặt'), findsOneWidget);
    expect(
      tester.widget<HueRingPicker>(find.byType(HueRingPicker)).pickerColor,
      _red,
    );
    expect(find.byType(SettingsAvatarCustomizePage), findsOneWidget);
  });

  testWidgets('RED-152 unsaved back confirms before discarding', (
    tester,
  ) async {
    final fixture = await _open(tester);
    await _changeColor(tester, _red);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Bỏ thay đổi?'), findsOneWidget);

    await tester.tap(find.text('Hủy'));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsAvatarCustomizePage), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bỏ thay đổi'));
    await tester.pumpAndSettle();

    expect(find.byType(SettingsAvatarCustomizePage), findsNothing);
    expect(fixture.storage.writtenJson, isNull);
    expect(fixture.container.read(avatarColorsProvider)[_pixiv], _savedHair);
  });

  testWidgets('GREEN-152 preview sends one trailing update per 100 ms window', (
    tester,
  ) async {
    final fixture = await _open(tester);
    final renderer = fixture.renderer;
    expect(renderer.moods, [AvatarMood.neutral]);
    expect(renderer.colors, [_savedHair]);

    await _changeColor(tester, _red);
    await tester.pump(const Duration(milliseconds: 75));
    await _changeColor(tester, _green);
    await tester.pump(const Duration(milliseconds: 24));
    expect(renderer.colors, [_savedHair]);

    await tester.pump(const Duration(milliseconds: 1));
    expect(renderer.colors.map((entry) => entry[AvatarPart.hair]), [
      _blue,
      _green,
    ]);
    await tester.pump(const Duration(milliseconds: 100));
    expect(renderer.colors, hasLength(2));
  });

  testWidgets('GREEN-152 save updates and persists only the edited model', (
    tester,
  ) async {
    final fixture = await _open(tester);
    await _changeColor(tester, _red);
    await tester.tap(find.text('Lưu'));
    await tester.pump();

    final expected = {
      _pixiv: _savedHair.withPart(AvatarPart.hair, _red),
      _donut: _otherModel,
    };
    expect(fixture.container.read(avatarColorsProvider), expected);
    expect(decodeAvatarColorsMap(fixture.storage.writtenJson), expected);

    fixture.storage.pending.complete();
    await tester.pumpAndSettle();
    expect(find.byType(SettingsAvatarCustomizePage), findsNothing);
    expect(fixture.container.read(avatarColorsProvider), expected);
  });

  testWidgets(
    'GREEN-169 body preview is throttled and reset affects only body',
    (tester) async {
      final fixture = await _open(
        tester,
        outfits: const {
          _pixiv: [_dress],
        },
      );
      fixture.container.read(avatarFramingProvider.notifier).state =
          AvatarFraming.half;
      await tester.pump();
      await _tapText(tester, 'Cơ thể');
      expect(fixture.renderer.framings.last, AvatarFraming.full);

      final bodySlider = find.byKey(const ValueKey(AvatarBodyPart.build));
      void buildAt(double percent) =>
          tester.widget<Slider>(bodySlider).onChanged!(percent);

      expect(
        tester.widget<Slider>(bodySlider).allowedInteraction,
        SliderInteraction.slideOnly,
      );
      buildAt(101);
      await tester.pump(const Duration(milliseconds: 50));
      buildAt(110);
      await tester.pump(const Duration(milliseconds: 49));
      expect(fixture.renderer.bodies, [AvatarBody.defaults]);
      await tester.pump(const Duration(milliseconds: 1));
      expect(fixture.renderer.bodies, [
        AvatarBody.defaults,
        AvatarBody.defaults.withPart(AvatarBodyPart.build, 110),
      ]);

      await _tapText(tester, 'Khôi phục dáng gốc');
      await tester.tap(find.widgetWithText(TextButton, 'Khôi phục dáng gốc'));
      await tester.pumpAndSettle();
      expect(fixture.renderer.bodies.last.toJson(), {
        for (final part in AvatarBodyPart.values) part.name: 100,
      });
      expect(fixture.renderer.colors, [_savedHair]);
      expect(fixture.renderer.outfits, [
        [_dress],
      ]);
      await _tapText(tester, 'Màu sắc');
      expect(fixture.renderer.framings.last, AvatarFraming.half);
    },
  );

  testWidgets('GREEN-169 body-only edits trigger the discard dialog', (
    tester,
  ) async {
    await _open(tester);
    await _tapText(tester, 'Cơ thể');
    await _tapText(tester, 'Thon');
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Thon'))
          .selected,
      isTrue,
    );
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Bỏ thay đổi?'), findsOneWidget);
  });

  testWidgets('169-R01 colour scroll reveals the full hue ring', (
    tester,
  ) async {
    _setViewport(tester, const Size(390, 800));
    await _open(tester);
    final preview = find.byKey(avatarFakeKey);
    final before = tester.getTopLeft(preview);
    final picker = find.byType(HueRingPicker);
    final viewport = find.ancestor(
      of: picker,
      matching: find.byType(Scrollable),
    );

    await tester.ensureVisible(picker);
    await tester.pumpAndSettle();

    final pickerRect = tester.getRect(picker);
    final viewportRect = tester.getRect(viewport);
    expect(pickerRect.top, greaterThanOrEqualTo(viewportRect.top));
    expect(pickerRect.bottom, lessThanOrEqualTo(viewportRect.bottom));
    expect(tester.getTopLeft(preview).dy, lessThan(before.dy));
  });

  for (final scrollColoursFirst in [false, true]) {
    testWidgets('169-R01 body scroll pins the preview (colour scrolled: '
        '$scrollColoursFirst)', (tester) async {
      _setViewport(tester, const Size(390, 800));
      await _open(tester);
      final preview = find.byKey(avatarFakeKey);
      final initialPosition = tester.getTopLeft(preview);

      if (scrollColoursFirst) {
        await tester.drag(_tryMotion, const Offset(0, -150));
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(preview).dy, lessThan(initialPosition.dy));
      }

      await tester.tap(find.widgetWithText(Tab, 'Cơ thể'));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(preview), initialPosition);

      final reset = find.text('Khôi phục dáng gốc');
      final resetTop = tester.getTopLeft(reset).dy;
      await tester.ensureVisible(reset);
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(reset).dy, lessThan(resetTop));
      expect(tester.getTopLeft(preview), initialPosition);
    });
  }

  testWidgets('169-R01 tab switches keep one mounted renderer', (tester) async {
    _setViewport(tester, const Size(390, 800));
    var creations = 0;
    final fixture = await _open(tester, onCreateRenderer: () => creations++);
    final preview = find.byKey(avatarFakeKey);
    final initialElement = tester.element(preview);

    for (final tab in ['Phối đồ', 'Cơ thể', 'Màu sắc']) {
      await _tapText(tester, tab);
      expect(tester.element(preview), same(initialElement));
      expect(creations, 1);
      expect(fixture.renderer.disposed, isFalse);
    }
  });

  testWidgets('GREEN-169 body controls fit at 320 dp and 2x text', (
    tester,
  ) async {
    _setViewport(tester, const Size(320, 640));
    await _open(tester, modelId: _donut, textScale: 2);
    await _tapText(tester, 'Cơ thể');
    final preview = find.byKey(avatarFakeKey);
    final before = tester.getTopLeft(preview);
    await tester.ensureVisible(find.byKey(const ValueKey(AvatarBodyPart.head)));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(preview), before);
    expect(tester.takeException(), isNull);
  });

  for (final failure in [null, 'outfits', 'colors', 'body']) {
    testWidgets('GREEN-169 saves all stores and handles failure at $failure', (
      tester,
    ) async {
      final fixture = await _open(
        tester,
        failOutfits: failure == 'outfits',
        failBody: failure == 'body',
      );
      await _changeColor(tester, _red);
      await _tapText(tester, 'Phối đồ');
      await _tapText(tester, 'Váy Donut-Chan');
      await _tapText(tester, 'Cơ thể');
      await _tapText(tester, 'Thon');
      final body = avatarBodyPresets['Thon']!;
      final expectedColor = _savedHair.withPart(AvatarPart.hair, _red);

      await tester.tap(find.text('Lưu'));
      await tester.pump();
      if (failure != 'outfits') {
        expect(fixture.container.read(avatarBodiesProvider)[_pixiv], body);
        expect(
          tester
              .widget<Slider>(find.byKey(const ValueKey(AvatarBodyPart.build)))
              .onChanged,
          isNull,
        );
        if (failure == 'colors') {
          fixture.storage.pending.completeError(StateError('write failed'));
        } else {
          fixture.storage.pending.complete();
        }
      }
      await tester.pumpAndSettle();

      expect(fixture.storage.writes, switch (failure) {
        'outfits' => ['outfits'],
        'colors' => ['outfits', 'colors', 'outfits'],
        'body' => ['outfits', 'colors', 'body', 'colors', 'outfits'],
        _ => ['outfits', 'colors', 'body'],
      });
      expect(
        fixture.container.read(avatarBodiesProvider)[_pixiv],
        failure == null ? body : null,
      );
      expect(
        fixture.container.read(avatarColorsProvider)[_pixiv],
        failure == null ? expectedColor : _savedHair,
      );
      expect(
        fixture.container.read(avatarOutfitsProvider)[_pixiv],
        failure == null ? [_dress] : null,
      );
      expect(fixture.container.read(avatarColorsProvider)[_donut], _otherModel);
      if (failure == null) {
        expect(decodeAvatarBodies(fixture.storage.bodyJson), {_pixiv: body});
        expect(find.text('Open'), findsOneWidget);
      } else {
        expect(find.byType(SnackBar), findsOneWidget);
        expect(find.byType(SettingsAvatarCustomizePage), findsOneWidget);
      }
    });
  }

  testWidgets('GREEN-152 confirmed reset clears preview and saves defaults', (
    tester,
  ) async {
    final fixture = await _open(tester);
    final reset = find.text('Khôi phục mặc định');
    await tester.ensureVisible(reset);
    await tester.tap(reset);
    await tester.pumpAndSettle();
    expect(find.text('Khôi phục mặc định?'), findsOneWidget);
    await tester.tap(find.text('Khôi phục'));
    await tester.pumpAndSettle();
    expect(fixture.renderer.colors, [_savedHair, AvatarColors.empty]);
    expect(fixture.container.read(avatarColorsProvider)[_pixiv], _savedHair);

    await tester.tap(find.text('Lưu'));
    await tester.pump();
    expect(decodeAvatarColorsMap(fixture.storage.writtenJson), {
      _donut: _otherModel,
    });
    fixture.storage.pending.complete();
    await tester.pumpAndSettle();
    expect(fixture.container.read(avatarColorsProvider), {_donut: _otherModel});
  });
}

void _setViewport(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _tapText(WidgetTester tester, String text) async {
  final target = find.text(text);
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _changeColor(WidgetTester tester, Color color) async {
  tester
      .widget<HueRingPicker>(find.byType(HueRingPicker))
      .onColorChanged(color);
  await tester.pump();
}

Future<
  ({ProviderContainer container, FakeAvatarRenderer renderer, _Storage storage})
>
_open(
  WidgetTester tester, {
  String modelId = _pixiv,
  AvatarColors? pixivColors,
  AvatarColors? donutColors,
  Map<String, List<String>> outfits = const {},
  bool failOutfits = false,
  bool reducedMotion = false,
  bool failBody = false,
  double textScale = 1,
  AvatarMotionLevel motionLevel = AvatarMotionLevel.moderate,
  VoidCallback? onCreateRenderer,
}) async {
  final storage = _Storage(failOutfits: failOutfits, failBody: failBody);
  final renderer = FakeAvatarRenderer();
  addTearDown(storage.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        secureStorageProvider.overrideWithValue(storage),
        avatarMotionLevelProvider.overrideWith((ref) => motionLevel),
        avatarOutfitsProvider.overrideWith((ref) => outfits),
        avatarColorsProvider.overrideWith(
          (ref) => {
            _pixiv: pixivColors ?? _savedHair,
            _donut: donutColors ?? _otherModel,
          },
        ),
        avatarRendererFactoryProvider.overrideWithValue((_) {
          onCreateRenderer?.call();
          return renderer;
        }),
      ],
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: reducedMotion,
            textScaler: TextScaler.linear(textScale),
          ),
          child: child!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute<void>(
                  builder: (_) => SettingsAvatarCustomizePage(modelId: modelId),
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    ),
  );
  final container = ProviderScope.containerOf(
    tester.element(find.text('Open')),
  );
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
  return (container: container, renderer: renderer, storage: storage);
}

class _Storage extends SecureStorageHelper {
  _Storage({required this.failOutfits, required this.failBody})
    : super(const FlutterSecureStorage());

  final bool failOutfits;
  final bool failBody;
  final pending = Completer<void>();
  final writes = <String>[];
  String? writtenJson;
  String? outfitJson;
  String? bodyJson;

  @override
  Future<void> saveAvatarBodiesJson(String json) async {
    writes.add('body');
    if (failBody) throw StateError('write failed');
    bodyJson = json;
  }

  @override
  Future<void> saveAvatarOutfitsJson(String json) async {
    writes.add('outfits');
    if (failOutfits) throw StateError('write failed');
    outfitJson = json;
  }

  @override
  Future<void> saveAvatarColorsJson(String json) {
    writes.add('colors');
    writtenJson = json;
    return pending.future;
  }
}

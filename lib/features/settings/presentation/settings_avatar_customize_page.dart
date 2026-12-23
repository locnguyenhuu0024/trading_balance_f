import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_colorpicker/flutter_colorpicker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/navigation/navigation_content_frame.dart';
import '../../../core/security/secure_storage_helper.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/responsive_form_content.dart';
import '../../avatar/domain/avatar_body.dart';
import '../../avatar/domain/avatar_colors.dart';
import '../../avatar/domain/avatar_display.dart';
import '../../avatar/domain/avatar_model.dart';
import '../../avatar/domain/avatar_mood.dart';
import '../../avatar/domain/avatar_motion.dart';
import '../../avatar/domain/avatar_outfit.dart';
import '../../avatar/presentation/avatar_view.dart';

enum _CustomizeTab {
  colors('Màu sắc'),
  outfit('Phối đồ'),
  body('Cơ thể');

  const _CustomizeTab(this.label);

  final String label;
}

class SettingsAvatarCustomizePage extends ConsumerStatefulWidget {
  const SettingsAvatarCustomizePage({super.key, required this.modelId});

  final String modelId;

  @override
  ConsumerState<SettingsAvatarCustomizePage> createState() =>
      _SettingsAvatarCustomizePageState();
}

class _SettingsAvatarCustomizePageState
    extends ConsumerState<SettingsAvatarCustomizePage>
    with SingleTickerProviderStateMixin {
  late final AvatarModel _model;
  late final List<AvatarItem> _items;
  late final List<_CustomizeTab> _availableTabs;
  late final TabController _tabs;
  final _pageScroll = ScrollController();
  late final AvatarBody _initialBody;
  late AvatarBody _draftBody;
  late AvatarBody _previewBody;
  late final AvatarColors _initialColors;
  late final List<String> _initialOutfit;
  late List<String> _outfit;
  late List<AvatarPart> _parts;
  var _tab = _CustomizeTab.colors;
  ({String id, int serial})? _motionRequest;
  late AvatarColors _draft;
  late AvatarColors _previewColors;
  late AvatarPart _selectedPart;
  Timer? _previewTimer;
  bool _saving = false;
  bool _confirmingDiscard = false;

  bool get _dirty =>
      _draft != _initialColors ||
      !listEquals(_outfit, _initialOutfit) ||
      _draftBody != _initialBody;

  @override
  void initState() {
    super.initState();
    _model = avatarModelById(widget.modelId);
    _items = itemsForModel(_model.id);
    _availableTabs = [
      _CustomizeTab.colors,
      if (_items.isNotEmpty) _CustomizeTab.outfit,
      _CustomizeTab.body,
    ];
    _tabs = TabController(length: _availableTabs.length, vsync: this);
    _initialBody =
        ref.read(avatarBodiesProvider)[_model.id] ?? AvatarBody.defaults;
    _draftBody = _previewBody = _initialBody;
    _initialOutfit = equippedItems(
      _model.id,
      ref.read(avatarOutfitsProvider)[_model.id] ?? const [],
    ).map((item) => item.id).toList();
    _outfit = _initialOutfit;
    _parts = effectiveParts(_model, _outfit);
    _initialColors =
        (ref.read(avatarColorsProvider)[_model.id] ?? AvatarColors.empty)
            .restrictTo(_parts);
    _draft = _previewColors = _initialColors;
    _selectedPart = _parts.first;
  }

  void _edit(AvatarColors colors) {
    if (_saving || colors == _draft) return;
    setState(() => _draft = colors);
    _schedulePreview();
  }

  void _editBody(AvatarBody body) {
    if (_saving || body == _draftBody) return;
    setState(() => _draftBody = body);
    _schedulePreview();
  }

  void _schedulePreview() {
    _previewTimer ??= Timer(const Duration(milliseconds: 100), () {
      _previewTimer = null;
      if (_previewColors == _draft && _previewBody == _draftBody) return;
      setState(() {
        _previewColors = _draft;
        _previewBody = _draftBody;
      });
    });
  }

  void _editOutfit(List<String> outfit) {
    if (_saving || listEquals(outfit, _outfit)) return;
    setState(() {
      _outfit = outfit;
      _parts = effectiveParts(_model, _outfit);
      if (!_parts.contains(_selectedPart)) _selectedPart = _parts.first;
    });
  }

  void _selectItem(AvatarItem item, bool borrowed) {
    final current = _outfit.contains(item.id);
    if (current == borrowed) return;
    _editOutfit([
      for (final id in _outfit)
        if (id != item.id) id,
      if (borrowed) item.id,
    ]);
  }

  Future<void> _clearOutfit() async {
    if (await _confirm('Bỏ phối đồ?', 'Bỏ phối đồ') && mounted) {
      _editOutfit(const []);
    }
  }

  Future<bool> _confirm(String title, String action) async {
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(title),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Hủy'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(action),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> _reset() async {
    if (await _confirm('Khôi phục mặc định?', 'Khôi phục') && mounted) {
      _edit(AvatarColors.empty);
    }
  }

  Future<void> _resetBody() async {
    const action = 'Khôi phục dáng gốc';
    if (await _confirm('$action?', action) && mounted) {
      _editBody(AvatarBody.defaults);
    }
  }

  Future<void> _confirmDiscard() async {
    if (_saving || _confirmingDiscard || !_dirty) return;
    _confirmingDiscard = true;
    final discard = await _confirm('Bỏ thay đổi?', 'Bỏ thay đổi');
    _confirmingDiscard = false;
    if (discard && mounted) Navigator.of(context).pop();
  }

  Map<String, T> _withModelValue<T>(Map<String, T> values, T? value) {
    final updated = {...values};
    if (value == null) {
      updated.remove(_model.id);
    } else {
      updated[_model.id] = value;
    }
    return Map.unmodifiable(updated);
  }

  Future<void> _save() async {
    if (_saving) return;
    final colors = ref.read(avatarColorsProvider.notifier);
    final outfits = ref.read(avatarOutfitsProvider.notifier);
    final bodies = ref.read(avatarBodiesProvider.notifier);
    final previousBody = bodies.state[_model.id];
    final bodyChanged = _draftBody != (previousBody ?? AvatarBody.defaults);
    final nextBodies = _withModelValue(
      bodies.state,
      _draftBody == AvatarBody.defaults ? null : _draftBody,
    );
    final previousColors = colors.state[_model.id];
    final previousOutfit = outfits.state[_model.id];
    final draftColors = _draft.restrictTo(_parts);
    final nextColors = _withModelValue(
      colors.state,
      draftColors == AvatarColors.empty ? null : draftColors,
    );
    final nextOutfits = _withModelValue(
      outfits.state,
      _outfit.isEmpty ? null : List<String>.unmodifiable(_outfit),
    );

    final storage = ref.read(secureStorageProvider);
    setState(() => _saving = true);
    outfits.state = nextOutfits;
    colors.state = nextColors;
    if (bodyChanged) bodies.state = nextBodies;
    var outfitsSaved = false;
    var colorsSaved = false;
    try {
      await storage.saveAvatarOutfitsJson(encodeAvatarOutfits(nextOutfits));
      outfitsSaved = true;
      await storage.saveAvatarColorsJson(encodeAvatarColorsMap(nextColors));
      colorsSaved = true;
      if (bodyChanged) {
        await storage.saveAvatarBodiesJson(encodeAvatarBodies(nextBodies));
      }
    } catch (_) {
      final restoredOutfits = _withModelValue(
        outfits.mounted ? outfits.state : nextOutfits,
        previousOutfit,
      );
      if (outfits.mounted) outfits.state = restoredOutfits;
      final restoredColors = _withModelValue(
        colors.mounted ? colors.state : nextColors,
        previousColors,
      );
      if (colors.mounted) colors.state = restoredColors;
      if (bodies.mounted) {
        bodies.state = _withModelValue(bodies.state, previousBody);
      }
      if (colorsSaved &&
          (previousColors ?? AvatarColors.empty) != draftColors) {
        try {
          await storage.saveAvatarColorsJson(
            encodeAvatarColorsMap(restoredColors),
          );
        } catch (_) {
          // Continue rolling back the outfit if restoring colours fails.
        }
      }
      if (outfitsSaved && !listEquals(previousOutfit ?? const [], _outfit)) {
        try {
          await storage.saveAvatarOutfitsJson(
            encodeAvatarOutfits(restoredOutfits),
          );
        } catch (_) {
          // Report the save failure even if storage also rejects the rollback.
        }
      }
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Không lưu được cài đặt')));
      return;
    }

    if (mounted) Navigator.of(context).pop();
  }

  @override
  void dispose() {
    _previewTimer?.cancel();
    _tabs.dispose();
    _pageScroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final preferredFraming = ref.watch(avatarFramingProvider);
    final isBodyTab = _tab == _CustomizeTab.body;
    final framing = isBodyTab ? AvatarFraming.full : preferredFraming;
    final motionLevel = ref.watch(avatarMotionLevelProvider);
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final motionSerial = _motionRequest?.serial ?? 0;
    final (nextClipId, nextClipLabel) =
        avatarTryClips[motionSerial % avatarTryClips.length];
    final screenHeight = MediaQuery.sizeOf(context).height;
    final previewHeight = switch (framing) {
      AvatarFraming.full => (screenHeight * 0.45).clamp(300.0, 420.0),
      AvatarFraming.half => (screenHeight * 0.4).clamp(240.0, 360.0),
    }.toDouble();

    return PopScope<void>(
      canPop: !_saving && !_dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_confirmDiscard());
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            'Tùy chỉnh ${_model.name}',
            overflow: TextOverflow.ellipsis,
          ),
          actions: [
            TextButton(
              onPressed: _saving ? null : _save,
              child: const Text('Lưu'),
            ),
          ],
        ),
        body: NavigationContentFrame(
          child: SafeArea(
            top: false,
            child: ResponsiveFormContent(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final controls = Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: switch (_tab) {
                      _CustomizeTab.colors => _colorControls(),
                      _CustomizeTab.outfit => _outfitControls(),
                      _CustomizeTab.body => _bodyControls(),
                    },
                  );
                  return SingleChildScrollView(
                    controller: _pageScroll,
                    physics: isBodyTab
                        ? const NeverScrollableScrollPhysics()
                        : null,
                    child: SizedBox(
                      height: isBodyTab ? constraints.maxHeight : null,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(
                            // Reserve space for the tabs and the scrolling controls.
                            height: isBodyTab
                                ? (constraints.maxHeight - 180)
                                      .clamp(0.0, previewHeight)
                                      .toDouble()
                                : previewHeight,
                            child: Center(
                              child: AspectRatio(
                                aspectRatio: framing.baseSize.aspectRatio,
                                child: AvatarView(
                                  model: _model,
                                  mood: AvatarMood.neutral,
                                  colors: _previewColors.restrictTo(_parts),
                                  outfit: _outfit,
                                  body: _previewBody,
                                  framing: framing,
                                  motionLevel: motionLevel,
                                  motionRequest: _motionRequest,
                                  semanticsLabel: 'Xem trước nhân vật 3D',
                                ),
                              ),
                            ),
                          ),
                          FilledButton.tonalIcon(
                            key: const Key('customize-try-motion'),
                            style: FilledButton.styleFrom(
                              minimumSize: const Size(0, 48),
                              visualDensity: VisualDensity.standard,
                            ),
                            onPressed: reducedMotion || _saving
                                ? null
                                : () => setState(() {
                                    _motionRequest = (
                                      id: nextClipId,
                                      serial: motionSerial + 1,
                                    );
                                  }),
                            icon: const Icon(Icons.music_note),
                            label: Semantics(
                              label: 'Thử điệu nhảy: $nextClipLabel',
                              excludeSemantics: true,
                              child: const Text('Thử điệu nhảy'),
                            ),
                          ),
                          ExcludeFocus(
                            excluding: _saving,
                            child: AbsorbPointer(
                              absorbing: _saving,
                              child: TabBar(
                                controller: _tabs,
                                isScrollable: true,
                                tabAlignment: TabAlignment.start,
                                onTap: (index) {
                                  final nextTab = _availableTabs[index];
                                  if (nextTab == _tab) return;
                                  _pageScroll.jumpTo(0);
                                  setState(() => _tab = nextTab);
                                },
                                tabs: [
                                  for (final tab in _availableTabs)
                                    Tab(text: tab.label, height: 48),
                                ],
                              ),
                            ),
                          ),
                          if (isBodyTab)
                            Expanded(
                              child: SingleChildScrollView(
                                primary: false,
                                child: controls,
                              ),
                            )
                          else
                            controls,
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _bodyControls() => [
    Wrap(
      spacing: 8,
      children: [
        for (final preset in avatarBodyPresets.entries)
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
            child: ChoiceChip(
              materialTapTargetSize: MaterialTapTargetSize.padded,
              label: Text(preset.key),
              selected: preset.value == _draftBody,
              onSelected: _saving ? null : (_) => _editBody(preset.value),
            ),
          ),
      ],
    ),
    for (final part in AvatarBodyPart.values) ...[
      ExcludeSemantics(
        child: Row(
          children: [
            Expanded(child: Text(part.label)),
            Text('${_draftBody[part]}%'),
          ],
        ),
      ),
      Semantics(
        label: part.label,
        child: SizedBox(
          height: AppTokens.minimumTouchTarget,
          child: Slider(
            key: ValueKey(part),
            min: part.min.toDouble(),
            max: part.max.toDouble(),
            divisions: part.max - part.min,
            value: _draftBody[part].toDouble(),
            label: '${_draftBody[part]}%',
            semanticFormatterCallback: (value) => '${value.round()}%',
            allowedInteraction: SliderInteraction.slideOnly,
            onChanged: _saving
                ? null
                : (value) =>
                      _editBody(_draftBody.withPart(part, value.round())),
          ),
        ),
      ),
    ],
    OutlinedButton(
      style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
      onPressed: _saving || _draftBody == AvatarBody.defaults
          ? null
          : _resetBody,
      child: const Text('Khôi phục dáng gốc'),
    ),
  ];

  List<Widget> _colorControls() => [
    Wrap(spacing: 8, children: [for (final part in _parts) _partChip(part)]),
    const SizedBox(height: 16),
    AbsorbPointer(
      absorbing: _saving,
      child: Semantics(
        label: 'Chọn màu ${_selectedPart.label}',
        child: HueRingPicker(
          pickerColor:
              _draft[_selectedPart] ??
              originalColorFor(_model, _outfit, _selectedPart)!,
          onColorChanged: (color) =>
              _edit(_draft.withPart(_selectedPart, color)),
          enableAlpha: false,
          displayThumbColor: true,
          portraitOnly: true,
        ),
      ),
    ),
    const SizedBox(height: 16),
    OutlinedButton(
      onPressed: _saving || _draft == AvatarColors.empty ? null : _reset,
      child: const Text('Khôi phục mặc định'),
    ),
  ];

  List<Widget> _outfitControls() => [
    for (final item in _items) ...[
      const SizedBox(height: 16),
      Text(item.slot.label, style: Theme.of(context).textTheme.titleSmall),
      Wrap(
        spacing: 8,
        children: [
          _outfitChoice(item, borrowed: false),
          _outfitChoice(item, borrowed: true),
        ],
      ),
    ],
    const SizedBox(height: 16),
    OutlinedButton(
      style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
      onPressed: _saving || _outfit.isEmpty ? null : _clearOutfit,
      child: const Text('Bỏ phối đồ'),
    ),
  ];

  Widget _outfitChoice(AvatarItem item, {required bool borrowed}) {
    final label = borrowed ? item.label : 'Đồ gốc';
    return Semantics(
      label: '${item.slot.label}: $label',
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
        child: ChoiceChip(
          materialTapTargetSize: MaterialTapTargetSize.padded,
          label: ExcludeSemantics(child: Text(label)),
          selected: _outfit.contains(item.id) == borrowed,
          onSelected: _saving ? null : (_) => _selectItem(item, borrowed),
        ),
      ),
    );
  }

  Widget _partChip(AvatarPart part) {
    final color = _draft[part] ?? originalColorFor(_model, _outfit, part);
    final description = _draft.toJson()[part.wireName] ?? 'Mặc định';
    return Semantics(
      label: 'Màu ${part.label}',
      value: description,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
        child: ChoiceChip(
          materialTapTargetSize: MaterialTapTargetSize.padded,
          showCheckmark: false,
          avatar: DecoratedBox(
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              border: Border.all(color: Theme.of(context).colorScheme.outline),
            ),
            child: const SizedBox.square(dimension: 18),
          ),
          label: ExcludeSemantics(child: Text(part.label)),
          selected: _selectedPart == part,
          onSelected: _saving
              ? null
              : (_) => setState(() => _selectedPart = part),
        ),
      ),
    );
  }
}
